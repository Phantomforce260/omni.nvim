local new_set = MiniTest.new_set
local eq = MiniTest.expect.equality

local omni = require("omni")

local T = new_set({
    hooks = {
        pre_case = function()
            -- reset to defaults before each case
            omni.options = vim.deepcopy({
                extensions = {
                    "mp3", "flac", "ogg", "m4a", "opus", "wav",
                    "mp4", "webm", "mov", "avi", "m4v"
                },
                python = "python3",
                ffmpeg = "ffmpeg",
                ffprobe = "ffprobe",
                guard = true,
            })
            pcall(vim.api.nvim_clear_autocmds, { group = "Omni" })
        end,
    },
})

T["setup()"] = new_set()

T["setup()"]["uses defaults"] = function()
    omni.setup()
    eq("python3", omni.options.python)
    eq("ffmpeg", omni.options.ffmpeg)
    eq("ffprobe", omni.options.ffprobe)
    eq(true, omni.options.guard)
    eq(true, vim.tbl_contains(omni.options.extensions, "mp3"))
    eq(true, vim.tbl_contains(omni.options.extensions, "mkv") == false)
end

T["setup()"]["merges overrides"] = function()
    omni.setup({
        python = "/usr/bin/python3",
        guard = false,
        extensions = { "mp3", "mkv" },
    })
    eq("/usr/bin/python3", omni.options.python)
    eq(false, omni.options.guard)
    eq({ "mp3", "mkv" }, omni.options.extensions)
    -- unspecified defaults remain
    eq("ffmpeg", omni.options.ffmpeg)
    eq("ffprobe", omni.options.ffprobe)
end

T["setup()"]["registers BufReadCmd/BufWriteCmd autocmds for extensions"] = function()
    omni.setup({ extensions = { "mp3", "mkv" } })

    local read = vim.api.nvim_get_autocmds({ group = "Omni", event = "BufReadCmd" })
    local write = vim.api.nvim_get_autocmds({ group = "Omni", event = "BufWriteCmd" })

    local function patterns(aucs)
        local out = {}
        for _, a in ipairs(aucs) do
            out[a.pattern] = true
        end
        return out
    end

    local rp = patterns(read)
    local wp = patterns(write)

    eq(true, rp["*.mp3"] and rp["*.MP3"] and rp["*.mkv"] and rp["*.MKV"] or false)
    eq(true, wp["*.mp3"] and wp["*.MP3"] and wp["*.mkv"] and wp["*.MKV"] or false)
end

T["setup()"]["clears previous Omni autocmds on re-setup"] = function()
    omni.setup({ extensions = { "mp3" } })
    omni.setup({ extensions = { "flac" } })

    local read = vim.api.nvim_get_autocmds({ group = "Omni", event = "BufReadCmd" })
    local pats = {}
    for _, a in ipairs(read) do
        pats[#pats + 1] = a.pattern
    end
    table.sort(pats)

    eq({ "*.FLAC", "*.flac" }, pats)
end

return T
