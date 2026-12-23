local new_set = MiniTest.new_set
local eq = MiniTest.expect.equality

local omni = require("omni")
local helpers = require("tests.helpers")

local T = new_set({
    hooks = {
        pre_case = function()
            omni.setup({ guard = true, ffmpeg = "ffmpeg", ffprobe = "ffprobe" })
        end
    }
})

local function stub_system_capture(capture)
    return helpers.stub(vim, "system", function(cmd, opts)
        capture.cmd = cmd
        capture.opts = opts
        return {
            wait = function(_)
                return { code = 0, stdout = "", stderr = "" }
            end
        }
    end)
end

T["ffmpeg_write"] = new_set()

T["ffmpeg_write"]["builds metadata args and clears removed tags"] = function()
    local capture = {}
    local restore_sys = stub_system_capture(capture)
    local restore_tmp = helpers.stub(vim.fn, "tempname", function() return "/tmp/omni-test-tmp" end)
    local renamed = {}
    local old_rename = os.rename
    os.rename = function(from, to)
        renamed.from, renamed.to = from, to
        return true
    end

    local original = vim.json.encode({
        format = { tags = { title = "Old", artist = "Someone", album = "Keep" } },
    })
    local edited = vim.json.encode({
        format = { tags = { title = "New", album = "Keep", genre = "Rock" } },
    })

    local ok, err = omni.write_metadata("/music/song.mkv", edited, original)

    os.rename = old_rename
    restore_tmp()
    restore_sys()

    eq(true, ok)
    eq(nil, err)

    local cmd = capture.cmd
    eq("ffmpeg", cmd[1])
    eq(true, vim.tbl_contains(cmd, "/music/song.mkv"))
    eq(true, vim.tbl_contains(cmd, "-c"))
    eq(true, vim.tbl_contains(cmd, "copy"))
    eq("/tmp/omni-test-tmp.mkv", cmd[#cmd])

    -- removed tag "artist" should be cleared
    local cleared = false
    local saw_title = false
    local saw_genre = false
    for i = 1, #cmd - 1 do
        if cmd[i] == "-metadata" and cmd[i + 1] == "artist=" then cleared = true end
        if cmd[i] == "-metadata" and cmd[i + 1] == "title=New" then saw_title = true end
        if cmd[i] == "-metadata" and cmd[i + 1] == "genre=Rock" then saw_genre = true end
    end
    eq(true, cleared)
    eq(true, saw_title)
    eq(true, saw_genre)

    eq("/tmp/omni-test-tmp.mkv", renamed.from)
    eq("/music/song.mkv", renamed.to)
end

T["ffmpeg_write"]["rejects invalid JSON or missing format.tags"] = function()
    local called = false
    local restore = helpers.stub(vim, "system", function()
        called = true
        return { wait = function() return { code = 0, stdout = "", stderr = "" } end }
    end)

    local ok1, err1 = omni.write_metadata("/x.mkv", "{", "{}")
    local ok2, err2 = omni.write_metadata("/x.mkv", '{"format":{}}', "{}")

    restore()
    eq(false, called)
    eq(nil, ok1)
    eq(true, tostring(err1):find("invalid JSON", 1, true) ~= nil)
    eq(nil, ok2)
    eq(true, tostring(err2):find("format.tags", 1, true) ~= nil)
end

T["ffmpeg_write"]["returns error and cleans temp on ffmpeg failure"] = function()
    local deleted = {}
    local restore_sys = helpers.stub(vim, "system", function()
        return { wait = function() return { code = 1, stdout = "", stderr = "ffmpeg broke" } end }
    end)
    local restore_tmp = helpers.stub(vim.fn, "tempname", function() return "/tmp/omni-fail" end)
    local restore_delete = helpers.stub(vim.fn, "delete", function(path)
        table.insert(deleted, path)
        return 0
    end)

    local ok, err = omni.write_metadata("/x.mkv", '{"format":{"tags":{"title":"x"}}}', '{"format":{"tags":{}}}')

    restore_delete()
    restore_tmp()
    restore_sys()

    eq(nil, ok)
    eq("ffmpeg broke", err)
    eq(true, vim.tbl_contains(deleted, "/tmp/omni-fail.mkv"))
end

return T
