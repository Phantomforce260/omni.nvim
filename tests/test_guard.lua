local new_set = MiniTest.new_set
local eq = MiniTest.expect.equality

local omni = require("omni")

local T = new_set()

T["deep_equal"] = new_set()

T["deep_equal"]["compares primitives and nested tables"] = function()
    eq(true, omni._deep_equal(1, 1))
    eq(false, omni._deep_equal(1, 2))
    eq(true, omni._deep_equal("a", "a"))
    eq(false, omni._deep_equal("a", "b"))
    eq(true, omni._deep_equal({ a = 1, b = { c = 2 } }, { a = 1, b = { c = 2 } }))
    eq(false, omni._deep_equal({ a = 1, b = { c = 2 } }, { a = 1, b = { c = 3 } }))
end

T["deep_equal"]["detects missing or extra keys"] = function()
    eq(false, omni._deep_equal({ a = 1 }, { a = 1, b = 2 }))
    eq(false, omni._deep_equal({ a = 1, b = 2 }, { a = 1 }))
    eq(true, omni._deep_equal({ a = 1, b = 2 }, { b = 2, a = 1 }))
end

T["deep_equal"]["treats type differences as not equal"] = function()
    eq(false, omni._deep_equal({ 1, 2 }, "not a table"))
    eq(false, omni._deep_equal(nil, {}))
end

T["deep_equal"]["tolerates float roundtrip drift"] = function()
    local a = vim.json.decode('{"length": 1.0448979591836736}')
    local b = vim.json.decode(vim.json.encode(a))
    eq(true, omni._deep_equal(a, b))
end

T["guard_violations (mutagen)"] = new_set()

T["guard_violations (mutagen)"]["allows tag-only changes"] = function()
    local orig = { _source = "/a.mp3", _format = "MP3", info = { length = 1 }, tags = { title = { "A" } } }
    local cur = vim.deepcopy(orig)
    cur.tags.title = { "B" }
    cur.tags.artist = { "X" }
    eq({}, omni._guard_violations(orig, cur, "mutagen"))
end

T["guard_violations (mutagen)"]["reports changed read-only top-level fields"] = function()
    local orig = { _source = "/a.mp3", _format = "MP3", info = { length = 1 }, tags = {} }
    local cur = vim.deepcopy(orig)
    cur._format = "FLAC"
    cur.info.length = 99
    local v = omni._guard_violations(orig, cur, "mutagen")
    table.sort(v)
    eq({ "_format", "info" }, v)
end

T["guard_violations (mutagen)"]["reports added/removed read-only fields"] = function()
    local orig = { _source = "/a.mp3", tags = {}, info = { x = 1 } }
    local cur = { _source = "/a.mp3", tags = { t = { "1" } }, extra = true }
    local v = omni._guard_violations(orig, cur, "mutagen")
    table.sort(v)
    eq({ "extra", "info" }, v)
end

T["guard_violations (mutagen)"]["rejects non-table roots"] = function()
    eq({ "<root>" }, omni._guard_violations("x", {}, "mutagen"))
    eq({ "<root>" }, omni._guard_violations({}, "x", "mutagen"))
end

T["guard_violations (ffmpeg)"] = new_set()

T["guard_violations (ffmpeg)"]["allows format.tags-only changes"] = function()
    local orig = { format = { filename = "a.mkv", duration = "1.0", tags = { title = "A" } }, streams = { { index = 0 } } }
    local cur = vim.deepcopy(orig)
    cur.format.tags.title = "B"
    cur.format.tags.artist = "X"
    eq({}, omni._guard_violations(orig, cur, "ffmpeg"))
end

T["guard_violations (ffmpeg)"]["reports non-tag format changes and top-level changes"] = function()
    local orig = { format = { filename = "a.mkv", duration = "1.0", tags = { title = "A" } }, streams = { 1 } }
    local cur = vim.deepcopy(orig)
    cur.format.duration = "2.0"
    cur.streams = { 2 }
    cur.format.tags.title = "B"
    local v = omni._guard_violations(orig, cur, "ffmpeg")
    table.sort(v)
    eq({ "format.duration", "streams" }, v)
end

T["guard_violations (ffmpeg)"]["reports added/removed non-tag format keys"] = function()
    local orig = { format = { filename = "a.mkv", tags = {}, bit_rate = "10" } }
    local cur = { format = { filename = "a.mkv", tags = { x = "1" }, new_fmt = "x" } }
    local v = omni._guard_violations(orig, cur, "ffmpeg")
    table.sort(v)
    eq({ "format.bit_rate", "format.new_fmt" }, v)
end

T["guard_violations (ffmpeg)"]["reports format type change"] = function()
    local orig = { format = { tags = { a = "1" } } }
    local cur = { format = "oops" }
    local v = omni._guard_violations(orig, cur, "ffmpeg")
    -- format is non-table so inner loop may not report keys; but explicit check should
    local has_format = false
    for _, x in ipairs(v) do if x == "format" then has_format = true end end
    eq(true, has_format)
end

return T
