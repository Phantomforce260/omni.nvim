local M = {}

M.root = vim.fn.getcwd()

function M.join(...)
    return (table.concat({ ... }, "/"):gsub("//+", "/"))
end

function M.tmpdir()
    local dir = vim.fn.tempname()
    vim.fn.mkdir(dir, "p")
    return dir
end

function M.rm(path)
    if path and path ~= "" then
        vim.fn.delete(path, "rf")
    end
end

function M.write_file(path, content)
    local dir = vim.fn.fnamemodify(path, ":h")
    vim.fn.mkdir(dir, "p")
    vim.fn.writefile(vim.split(content, "\n", { plain = true }), path)
end

function M.read_file(path)
    return table.concat(vim.fn.readfile(path), "\n")
end

function M.executable(bin)
    return vim.fn.executable(bin) == 1
end

function M.has_python_mutagen()
    if not M.executable("python3") then
        return false
    end
    local py = M.join(M.root, "python", "omni_media.py")
    local cmd = { "python3", "-c", "import sys,os; sys.path.insert(0, os.path.join('python','vendor')); import mutagen; print('ok')" }
    local res = vim.system(cmd, { text = true, cwd = M.root }):wait()
    return res.code == 0
end

function M.has_ffmpeg()
    return M.executable("ffmpeg") and M.executable("ffprobe")
end

function M.has_python()
    return M.executable("python3")
end

function M.system(cmd, opts)
    local res = vim.system(cmd, opts or { text = true }):wait()
    return res
end

-- Create a tiny audio file with optional metadata tags using ffmpeg.
-- Returns path on success, or nil,err.
function M.make_audio_mp3(dir, name, tags)
    local path = M.join(dir, name or "sample.mp3")
    local cmd = {
        "ffmpeg", "-y", "-v", "error",
        "-f", "lavfi", "-i", "anullsrc=r=44100:cl=mono",
        "-t", "1",
    }
    for k, v in pairs(tags or {}) do
        table.insert(cmd, "-metadata")
        table.insert(cmd, tostring(k) .. "=" .. tostring(v))
    end
    table.insert(cmd, path)
    local res = M.system(cmd, { text = true })
    if res.code ~= 0 then
        return nil, (res.stderr ~= "" and res.stderr or res.stdout)
    end
    return path
end

-- Create a tiny mkv (ffmpeg-backed in this plugin) with tags.
function M.make_video_mkv(dir, name, tags)
    local path = M.join(dir, name or "sample.mkv")
    local cmd = {
        "ffmpeg", "-y", "-v", "error",
        "-f", "lavfi", "-i", "testsrc=size=64x64:rate=10",
        "-f", "lavfi", "-i", "anullsrc=r=44100:cl=mono",
        "-t", "1",
        "-c:v", "mpeg4", "-c:a", "aac",
    }
    for k, v in pairs(tags or {}) do
        table.insert(cmd, "-metadata")
        table.insert(cmd, tostring(k) .. "=" .. tostring(v))
    end
    table.insert(cmd, path)
    local res = M.system(cmd, { text = true })
    if res.code ~= 0 then
        return nil, (res.stderr ~= "" and res.stderr or res.stdout)
    end
    return path
end

function M.read_media_json(path)
    local script = M.join(M.root, "python", "omni_media.py")
    local res = M.system({ "python3", script, "read", path }, { text = true, cwd = M.root })
    if res.code ~= 0 then
        return nil, (res.stderr ~= "" and res.stderr or res.stdout)
    end
    return vim.json.decode(res.stdout)
end

function M.stub(tbl, key, new_value)
    local old = tbl[key]
    tbl[key] = new_value
    return function()
        tbl[key] = old
    end
end

function M.with_stubs(stubs, fn)
    local restores = {}
    for _, s in ipairs(stubs) do
        table.insert(restores, M.stub(s[1], s[2], s[3]))
    end
    local ok, err = xpcall(fn, debug.traceback)
    for i = #restores, 1, -1 do
        restores[i]()
    end
    if not ok then
        error(err)
    end
end

return M
