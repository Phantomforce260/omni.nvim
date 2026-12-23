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
        end
    }
})

T["mutagen e2e"] = new_set()

T["mutagen e2e"]["read/edit/write roundtrip on mp3"] = function()
    if not helpers.has_python() or not helpers.has_ffmpeg() or not helpers.has_python_mutagen() then
        MiniTest.skip("requires python3, vendored mutagen, ffmpeg")
    end

    local dir = helpers.tmpdir()
    local ok, path_or_err = pcall(function()
        local path, err = helpers.make_audio_mp3(dir, "sample.mp3", { title = "Before", artist = "Artist" })
        if not path then
            MiniTest.skip("ffmpeg could not create mp3 fixture: " .. tostring(err))
        end

        local buf = vim.api.nvim_create_buf(false, true)
        vim.api.nvim_set_current_buf(buf)
        omni.open(path, buf)

        eq("json", vim.bo[buf].filetype)
        eq("mutagen", vim.b[buf].omni_backend)

        local decoded = vim.json.decode(table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), "\n"))
        eq({ "Before" }, decoded.tags.title)

        -- edit tag and write
        decoded.tags.title = { "After" }
        decoded.tags.album = { "Album" }
        local edited = vim.json.encode(decoded)
        vim.api.nvim_buf_set_lines(buf, 0, -1, false, vim.split(edited, "\n", { plain = true }))
        omni.write(path, buf)

        local reread = helpers.read_media_json(path)
        eq({ "After" }, reread.tags.title)
        eq({ "Album" }, reread.tags.album)
        eq(false, vim.bo[buf].modified)

        vim.api.nvim_buf_delete(buf, { force = true })
    end)

    helpers.rm(dir)
    if not ok then error(path_or_err) end
end

T["mutagen e2e"]["guard blocks read-only field change"] = function()
    if not helpers.has_python() or not helpers.has_ffmpeg() or not helpers.has_python_mutagen() then
        MiniTest.skip("requires python3, vendored mutagen, ffmpeg")
    end

    local dir = helpers.tmpdir()
    local ok, errp = pcall(function()
        local path, err = helpers.make_audio_mp3(dir, "sample.mp3", { title = "Before" })
        if not path then
            MiniTest.skip("ffmpeg could not create mp3 fixture: " .. tostring(err))
        end

        local buf = vim.api.nvim_create_buf(false, true)
        omni.open(path, buf)

        local decoded = vim.json.decode(table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), "\n"))
        decoded._format = "HACKED"
        vim.api.nvim_buf_set_lines(buf, 0, -1, false, vim.split(vim.json.encode(decoded), "\n", { plain = true }))

        local notifications = {}
        local restore = helpers.stub(vim, "notify", function(msg, level)
            table.insert(notifications, { msg = msg, level = level })
        end)
        omni.write(path, buf)
        restore()

        local reread = helpers.read_media_json(path)
        eq(false, reread._format == "HACKED")
        eq(true, notifications[#notifications].msg:find("read-only field", 1, true) ~= nil)

        vim.api.nvim_buf_delete(buf, { force = true })
    end)

    helpers.rm(dir)
    if not ok then error(errp) end
end

T["ffmpeg e2e"] = new_set()

T["ffmpeg e2e"]["read/edit/write roundtrip on mkv"] = function()
    if not helpers.has_ffmpeg() then
        MiniTest.skip("requires ffmpeg/ffprobe")
    end

    local dir = helpers.tmpdir()
    local ok, errp = pcall(function()
        local path, err = helpers.make_video_mkv(dir, "sample.mkv", { title = "Before" })
        if not path then
            MiniTest.skip("ffmpeg could not create mkv fixture: " .. tostring(err))
        end

        local buf = vim.api.nvim_create_buf(false, true)
        vim.api.nvim_set_current_buf(buf)
        omni.open(path, buf)

        eq("json", vim.bo[buf].filetype)
        eq("ffmpeg", vim.b[buf].omni_backend)

        local decoded = vim.json.decode(table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), "\n"))
        eq("Before", decoded.format.tags.title)

        decoded.format.tags.title = "After"
        decoded.format.tags.artist = "Me"
        vim.api.nvim_buf_set_lines(buf, 0, -1, false, vim.split(vim.json.encode(decoded), "\n", { plain = true }))
        omni.write(path, buf)

        -- read back via ffprobe directly
        local res = vim.system({ "ffprobe", "-v", "quiet", "-print_format", "json", "-show_format", path }, { text = true }):wait()
        eq(0, res.code)
        local after = vim.json.decode(res.stdout)
        local tags = after.format.tags or {}
        local artist = tags.artist or tags.ARTIST
        eq("After", tags.title or tags.TITLE)
        eq("Me", artist)

        vim.api.nvim_buf_delete(buf, { force = true })
    end)

    helpers.rm(dir)
    if not ok then error(errp) end
end

return T
