local new_set = MiniTest.new_set
local eq = MiniTest.expect.equality

local omni = require("omni")

local T = new_set()

T["get_ext"] = new_set()

T["get_ext"]["returns lowercase extension"] = function()
    eq("mp3", omni._get_ext("song.MP3"))
    eq("flac", omni._get_ext("/tmp/a.b.flac"))
end

T["get_ext"]["returns empty string when no extension"] = function()
    eq("", omni._get_ext("README"))
    eq("", omni._get_ext("/tmp/noext"))
end

T["backend_for"] = new_set()

T["backend_for"]["routes mutagen extensions"] = function()
    for _, ext in ipairs({ "mp3", "flac", "ogg", "opus", "m4a", "wav", "aiff", "mp4", "m4v" }) do
        eq("mutagen", omni._backend_for("/tmp/file." .. ext))
        eq("mutagen", omni._backend_for("/tmp/file." .. ext:upper()))
    end
end

T["backend_for"]["routes ffmpeg extensions"] = function()
    for _, ext in ipairs({ "webm", "avi", "mov", "mkv" }) do
        eq("ffmpeg", omni._backend_for("/tmp/file." .. ext))
    end
end

T["backend_for"]["defaults unknown extensions to mutagen"] = function()
    eq("mutagen", omni._backend_for("/tmp/file.xyz"))
end

T["extension_patterns"] = new_set()

T["extension_patterns"]["returns lower and upper patterns"] = function()
    eq({ "*.mp3", "*.MP3", "*.mkv", "*.MKV" }, omni._extension_patterns({ "mp3", "mkv" }))
end

return T
