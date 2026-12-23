local new_set = MiniTest.new_set
local eq = MiniTest.expect.equality

local omni = require("omni")
local helpers = require("tests.helpers")

local T = new_set({
    hooks = {
        pre_case = function()
            omni.setup({
                extensions = { "mp3", "flac", "ogg", "m4a", "opus", "wav", "mp4", "webm", "mov", "avi", "m4v", "mkv" },
                python = "python3",
                ffmpeg = "ffmpeg",
                ffprobe = "ffprobe",
                guard = true,
            })
        end,
    },
})

local function stub_system(fn)
    return helpers.stub(vim, "system", function(cmd, opts)
        local res = fn(cmd, opts or {})
        return {
            wait = function(_)
                return res
            end
        }
    end)
end

local function stub_notify()
    local calls = {}
    local restore = helpers.stub(vim, "notify", function(msg, level)
        table.insert(calls, { msg = msg, level = level })
    end)
    return calls, restore
end

T["read/write dispatch"] = new_set()

T["read/write dispatch"]["M.read uses mutagen command for mutagen files"] = function()
    local seen
    local restore = stub_system(function(cmd, _)
        seen = cmd
        return { code = 0, stdout = '{"tags":{}}\n', stderr = "" }
    end)
    local lines, err = omni.read("/tmp/song.mp3")
    restore()
    eq(nil, err)
    eq({ '{"tags":{}}' }, lines)
    eq({ "python3", vim.fn.getcwd() .. "/python/omni_media.py", "read", "/tmp/song.mp3" }, seen)
end

T["read/write dispatch"]["M.read uses ffprobe command for ffmpeg files"] = function()
    local seen
    local restore = stub_system(function(cmd, _)
        seen = cmd
        return { code = 0, stdout = '{\n    "format": {"tags": {}}\n}\n', stderr = "" }
    end)
    local lines, err = omni.read("/tmp/video.mkv")
    restore()
    eq(nil, err)
    eq("ffprobe", seen[1])
    eq(true, vim.tbl_contains(seen, "-show_format"))
    eq(true, vim.tbl_contains(seen, "-show_streams"))
    eq("/tmp/video.mkv", seen[#seen])
end

T["read/write dispatch"]["M.read returns error lines on failure"] = function()
    local restore = stub_system(function(_, _)
        return { code = 1, stdout = "", stderr = "boom\n" }
    end)
    local lines, err = omni.read("/tmp/song.mp3")
    restore()
    eq(nil, lines)
    eq({ "boom" }, err)
end

T["read/write dispatch"]["M.write_metadata routes mutagen and ffmpeg"] = function()
    local cmds = {}
    local restore = stub_system(function(cmd, opts)
        table.insert(cmds, { cmd = cmd, opts = opts })
        return { code = 0, stdout = "ok\n", stderr = "" }
    end)
    local restore_tmp = helpers.stub(vim.fn, "tempname", function() return "/tmp/omni-test" end)
    local old_rename = os.rename
    os.rename = function() return true end

    local ok1, err1 = omni.write_metadata("/tmp/song.mp3", '{"tags":{}}', nil)
    local ok2, err2 = omni.write_metadata("/tmp/video.mkv", '{"format":{"tags":{"title":"x"}}}', '{"format":{"tags":{}}}')

    os.rename = old_rename
    restore_tmp()
    restore()
    eq(true, ok1)
    eq(nil, err1)
    eq(true, ok2)
    eq(nil, err2)
    eq("python3", cmds[1].cmd[1])
    eq("write", cmds[1].cmd[3])
    eq("ffmpeg", cmds[2].cmd[1])
end

T["open/write buffer behavior"] = new_set()

T["open/write buffer behavior"]["M.open populates buffer and metadata on success"] = function()
    local json = '{\n    "tags": {\n        "title": ["Hi"]\n    }\n}'
    local restore = stub_system(function(_, _)
        return { code = 0, stdout = json, stderr = "" }
    end)

    local buf = vim.api.nvim_create_buf(false, true)
    vim.api.nvim_set_current_buf(buf)
    omni.open("/tmp/song.mp3", buf)
    restore()

    eq(vim.fn.fnamemodify("/tmp/song.mp3", ":p"), vim.b[buf].omni_source)
    eq("mutagen", vim.b[buf].omni_backend)
    eq(json, vim.b[buf].omni_original)
    eq("json", vim.bo[buf].filetype)
    eq("acwrite", vim.bo[buf].buftype)
    eq(false, vim.bo[buf].swapfile)
    eq(false, vim.bo[buf].modified)
    eq(true, vim.api.nvim_buf_get_lines(buf, 0, -1, false)[1]:find("{", 1, true) ~= nil)

    vim.api.nvim_buf_delete(buf, { force = true })
end

T["open/write buffer behavior"]["M.open handles read error"] = function()
    local restore = stub_system(function(_, _)
        return { code = 1, stdout = "", stderr = "bad file" }
    end)
    local buf = vim.api.nvim_create_buf(false, true)
    omni.open("/tmp/song.mp3", buf)
    restore()

    eq("text", vim.bo[buf].filetype)
    eq(nil, vim.b[buf].omni_original)
    eq({ "bad file" }, vim.api.nvim_buf_get_lines(buf, 0, -1, false))
    eq(false, vim.bo[buf].modified)

    vim.api.nvim_buf_delete(buf, { force = true })
end

T["open/write buffer behavior"]["M.write rejects invalid JSON"] = function()
    local notifications, restore_notify = stub_notify()
    local called = false
    local restore_sys = stub_system(function(_, _)
        called = true
        return { code = 0, stdout = "ok", stderr = "" }
    end)

    local buf = vim.api.nvim_create_buf(false, true)
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "{" })
    vim.b[buf].omni_source = "/tmp/song.mp3"
    vim.b[buf].omni_backend = "mutagen"
    vim.b[buf].omni_original = '{"tags":{}}'
    vim.bo[buf].buftype = "acwrite"
    vim.bo[buf].modified = true

    omni.write("/tmp/song.mp3", buf)

    restore_sys()
    restore_notify()

    eq(false, called)
    eq(true, #notifications >= 1)
    eq(true, notifications[1].msg:find("invalid JSON", 1, true) ~= nil)
    eq(true, vim.bo[buf].modified) -- unchanged

    vim.api.nvim_buf_delete(buf, { force = true })
end

T["open/write buffer behavior"]["M.write enforces guard for read-only changes"] = function()
    local notifications, restore_notify = stub_notify()
    local called = false
    local restore_sys = stub_system(function(_, _)
        called = true
        return { code = 0, stdout = "ok", stderr = "" }
    end)

    local buf = vim.api.nvim_create_buf(false, true)
    local original = vim.json.encode({ _source = "/tmp/song.mp3", _format = "MP3", tags = { title = { "A" } } })
    local edited = vim.json.encode({ _source = "/tmp/song.mp3", _format = "NOPE", tags = { title = { "A" } } })
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, vim.split(edited, "\n", { plain = true }))
    vim.b[buf].omni_source = "/tmp/song.mp3"
    vim.b[buf].omni_backend = "mutagen"
    vim.b[buf].omni_original = original
    vim.bo[buf].modified = true

    omni.write("/tmp/song.mp3", buf)

    restore_sys()
    restore_notify()

    eq(false, called)
    eq(true, notifications[#notifications].msg:find("read-only field", 1, true) ~= nil)
    eq(true, notifications[#notifications].msg:find("_format", 1, true) ~= nil)

    vim.api.nvim_buf_delete(buf, { force = true })
end

T["open/write buffer behavior"]["M.write allows read-only changes when guard is disabled"] = function()
    omni.setup({ guard = false })
    local notifications, restore_notify = stub_notify()
    local commands = {}
    local restore_sys = stub_system(function(cmd, _)
        table.insert(commands, cmd)
        -- first call: mutagen write, second call: mutagen read (from M.open)
        if cmd[3] == "read" then
            return { code = 0, stdout = '{"_format":"NOPE","tags":{}}', stderr = "" }
        end
        return { code = 0, stdout = "ok", stderr = "" }
    end)

    local buf = vim.api.nvim_create_buf(false, true)
    local original = vim.json.encode({ _source = "/tmp/song.mp3", _format = "MP3", tags = {} })
    local edited = vim.json.encode({ _source = "/tmp/song.mp3", _format = "NOPE", tags = {} })
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, vim.split(edited, "\n", { plain = true }))
    vim.b[buf].omni_source = "/tmp/song.mp3"
    vim.b[buf].omni_backend = "mutagen"
    vim.b[buf].omni_original = original
    vim.bo[buf].modified = true

    omni.write("/tmp/song.mp3", buf)

    restore_sys()
    restore_notify()

    eq("write", commands[1][3])
    eq("read", commands[2][3])
    eq(false, vim.bo[buf].modified)

    vim.api.nvim_buf_delete(buf, { force = true })
end

T["open/write buffer behavior"]["M.write reports backend write failure"] = function()
    local notifications, restore_notify = stub_notify()
    local restore_sys = stub_system(function(cmd, _)
        if cmd[3] == "write" then
            return { code = 1, stdout = "", stderr = "write failed" }
        end
        return { code = 0, stdout = '{"tags":{}}', stderr = "" }
    end)

    local buf = vim.api.nvim_create_buf(false, true)
    local original = vim.json.encode({ tags = { title = { "A" } } })
    local edited = vim.json.encode({ tags = { title = { "B" } } })
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, vim.split(edited, "\n", { plain = true }))
    vim.b[buf].omni_source = "/tmp/song.mp3"
    vim.b[buf].omni_backend = "mutagen"
    vim.b[buf].omni_original = original
    vim.bo[buf].buftype = "acwrite"
    vim.bo[buf].modified = true

    omni.write("/tmp/song.mp3", buf)

    restore_sys()
    restore_notify()

    eq(true, notifications[#notifications].msg:find("write failed", 1, true) ~= nil)
    eq(true, vim.bo[buf].modified)

    vim.api.nvim_buf_delete(buf, { force = true })
end

T["open/write buffer behavior"]["M.write success clears modified and reloads"] = function()
    local notifications, restore_notify = stub_notify()
    local restore_sys = stub_system(function(cmd, _)
        if cmd[3] == "write" then
            return { code = 0, stdout = "ok", stderr = "" }
        end
        -- read after write
        return { code = 0, stdout = '{"tags":{"title":["B"]}}', stderr = "" }
    end)

    local buf = vim.api.nvim_create_buf(false, true)
    local original = vim.json.encode({ tags = { title = { "A" } } })
    local edited = vim.json.encode({ tags = { title = { "B" } } })
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, vim.split(edited, "\n", { plain = true }))
    vim.b[buf].omni_source = "/tmp/song.mp3"
    vim.b[buf].omni_backend = "mutagen"
    vim.b[buf].omni_original = original
    vim.bo[buf].buftype = "acwrite"
    vim.bo[buf].modified = true

    omni.write("/tmp/song.mp3", buf)

    restore_sys()
    restore_notify()

    eq(false, vim.bo[buf].modified)
    eq(true, notifications[#notifications].msg:find("metadata saved", 1, true) ~= nil)
    eq('{"tags":{"title":["B"]}}', vim.b[buf].omni_original)

    vim.api.nvim_buf_delete(buf, { force = true })
end

return T
