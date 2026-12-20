local M = {}

local defaults = {
    extensions = {
        "mp3", "flac", "ogg", "m4a", "opus", "wav",
        "mp4", "webm", "mov", "avi", "m4v"
    },
    python = "python3",
    ffmpeg = "ffmpeg",
    ffprobe = "ffprobe",
}

M.options = vim.deepcopy(defaults)

local group = vim.api.nvim_create_augroup("Omni", { clear = true })

-- Resolve plugin root from this file: .../lua/omni/init.lua -> plugin root
local _src = debug.getinfo(1, "S").source
if _src:sub(1, 1) == "@" then
    _src = _src:sub(2)
end
local PLUGIN_ROOT = vim.fn.fnamemodify(_src, ":h:h:h")
local MEDIA_PY = PLUGIN_ROOT .. "/python/omni_media.py"

local MUTAGEN_EXTS = {
    mp3 = true,
    flac = true,
    ogg = true,
    opus = true,
    m4a = true,
    wav = true,
    aiff = true,
    mp4 = true,
    m4v = true,
}

local FFMPEG_EXTS = {
    webm = true,
    avi = true,
    mov = true,
    mkv = true,
}

local function extension_patterns(exts)
    local patterns = {}
    for _, ext in ipairs(exts) do
        table.insert(patterns, "*." .. ext)
        table.insert(patterns, "*." .. ext:upper())
    end
    return patterns
end

local function get_ext(path)
    local ext = path:match("%.([^%.]+)$")
    return ext and ext:lower() or ""
end

local function notify_err(msg)
    vim.notify("omni.nvim: " .. msg, vim.log.levels.ERROR)
end

local function notify_info(msg)
    vim.notify("omni.nvim: " .. msg, vim.log.levels.INFO)
end

local function backend_for(path)
    local ext = get_ext(path)
    if MUTAGEN_EXTS[ext] then
        return "mutagen"
    end
    if FFMPEG_EXTS[ext] then
        return "ffmpeg"
    end
    -- Default to mutagen (it may support more formats); ffprobe as last resort.
    return "mutagen"
end

---------------------------------------------------------------------
-- Python3 Mutagen
---------------------------------------------------------------------

local function mutagen_read(path)
    local cmd = { M.options.python, MEDIA_PY, "read", path }
    local res = vim.system(cmd, { text = true }):wait()
    if res.code ~= 0 then
        local err = vim.trim((res.stderr and res.stderr ~= "") and res.stderr or (res.stdout or "mutagen read failed"))
        return nil, vim.split(err, "\n", { plain = true })
    end
    local out = vim.trim(res.stdout or "")
    if out == "" then
        return { "{}" }, nil
    end
    return vim.split(out, "\n", { plain = true }), nil
end

local function mutagen_write(path, content)
    local cmd = { M.options.python, MEDIA_PY, "write", path }
    local res = vim.system(cmd, { text = true, stdin = content }):wait()
    if res.code ~= 0 then
        local err = vim.trim((res.stderr and res.stderr ~= "") and res.stderr or (res.stdout or "mutagen write failed"))
        return nil, err
    end
    return true, nil
end

---------------------------------------------------------------------
-- FFmpeg/ffprobe
---------------------------------------------------------------------

local function ffprobe_read(path)
    local cmd = {
        M.options.ffprobe,
        "-v", "quiet",
        "-print_format", "json",
        "-show_format",
        "-show_streams",
        path,
    }
    local res = vim.system(cmd, { text = true }):wait()
    if res.code ~= 0 then
        local err = vim.trim((res.stderr and res.stderr ~= "") and res.stderr or (res.stdout or "ffprobe failed"))
        return nil, vim.split(err, "\n", { plain = true })
    end
    local out = vim.trim(res.stdout or "")
    if out == "" then
        return { "{}" }, nil
    end
    -- ffprobe JSON is already formatted-ish; keep as-is
    return vim.split(out, "\n", { plain = true }), nil
end

local function ffmpeg_write(path, content)
    local ok_decode, data = pcall(vim.json.decode, content)
    if not ok_decode or type(data) ~= "table" then
        return nil, "invalid JSON: " .. tostring(data)
    end

    local fmt = data.format
    if type(fmt) ~= "table" or type(fmt.tags) ~= "table" then
        return nil, "ffmpeg backend expects JSON with format.tags (edit format.tags to change common metadata)"
    end

    local ffmpeg = M.options.ffmpeg
    local ext = path:match("%.([^%.]+)$") or "tmp"
    local tmp = vim.fn.tempname() .. "." .. ext

    local cmd = { ffmpeg, "-y", "-v", "error", "-i", path }
    -- Keep existing stream/container metadata mapping, then apply edited tags.
    -- (Removing tags is not fully supported in this fallback; common-tag edits are.)
    table.insert(cmd, "-map_metadata")
    table.insert(cmd, "0")
    for k, v in pairs(fmt.tags) do
        if type(v) == "string" or type(v) == "number" or type(v) == "boolean" then
            table.insert(cmd, "-metadata")
            table.insert(cmd, tostring(k) .. "=" .. tostring(v))
        end
    end
    table.insert(cmd, "-c")
    table.insert(cmd, "copy")
    table.insert(cmd, tmp)

    local res = vim.system(cmd, { text = true }):wait()
    if res.code ~= 0 then
        pcall(vim.fn.delete, tmp)
        local err = vim.trim((res.stderr and res.stderr ~= "") and res.stderr or (res.stdout or "ffmpeg write failed"))
        return nil, err
    end

    -- Replace original (prefer rename; fall back to copy for cross-filesystem temp dirs)
    local renamed = os.rename(tmp, path)
    if not renamed then
        local ok_copy, copy_err = pcall(function()
            local blob = vim.fn.readblob(tmp)
            vim.fn.writefile(blob, path, "b")
        end)
        pcall(vim.fn.delete, tmp)
        if not ok_copy then
            return nil, "failed to replace original file: " .. tostring(copy_err)
        end
    end

    return true, nil
end

---------------------------------------------------------------------
-- Public API
---------------------------------------------------------------------

function M.read(path)
    local backend = backend_for(path)
    if backend == "ffmpeg" then
        return ffprobe_read(path)
    end
    return mutagen_read(path)
end

function M.write_metadata(path, content)
    local backend = backend_for(path)
    if backend == "ffmpeg" then
        return ffmpeg_write(path, content)
    end
    return mutagen_write(path, content)
end

function M.open(path, buf)
    path = vim.fn.fnamemodify(path, ":p")
    buf = buf or vim.api.nvim_get_current_buf()

    local lines, err = M.read(path)

    vim.bo[buf].modifiable = true
    vim.bo[buf].readonly = false
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, err or lines)

    vim.bo[buf].buftype = "acwrite"
    vim.bo[buf].swapfile = false
    vim.bo[buf].filetype = err and "text" or "json"
    vim.bo[buf].modified = false

    vim.b[buf].omni_source = path
    vim.b[buf].omni_backend = backend_for(path)
end

function M.write(path, buf)
    buf = buf or vim.api.nvim_get_current_buf()
    path = vim.b[buf].omni_source or vim.fn.fnamemodify(path, ":p")

    local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
    local content = table.concat(lines, "\n")

    -- Basic JSON validation before touching the file
    local ok_json, json_err = pcall(vim.json.decode, content)
    if not ok_json then
        notify_err("invalid JSON: " .. tostring(json_err))
        return
    end

    local ok, err = M.write_metadata(path, content)
    if not ok then
        notify_err(err)
        return
    end

    vim.bo[buf].modified = false
    notify_info("metadata saved to " .. vim.fn.fnamemodify(path, ":~:."))
    M.open(path, buf)
end

function M.setup(opts)
    M.options = vim.tbl_deep_extend("force", defaults, opts or {})

    vim.api.nvim_clear_autocmds({ group = group })

    local patterns = extension_patterns(M.options.extensions)

    vim.api.nvim_create_autocmd("BufReadCmd", {
        group = group,
        pattern = patterns,
        desc = "Load media metadata",
        callback = function(ev)
            M.open(ev.match, ev.buf)
        end,
    })

    vim.api.nvim_create_autocmd("BufWriteCmd", {
        group = group,
        pattern = patterns,
        desc = "Apply edited media metadata",
        callback = function(ev)
            M.write(ev.match, ev.buf)
        end,
    })
end

return M
