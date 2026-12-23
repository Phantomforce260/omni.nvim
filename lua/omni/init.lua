local M = {}

local defaults = {

    -- Supported file extensions (so far)
    extensions = {
        "mp3", "flac", "ogg", "m4a", "opus", "wav",
        "mp4", "webm", "mov", "avi", "m4v"
    },

    -- Binary names
    python = "python3",
    ffmpeg = "ffmpeg",
    ffprobe = "ffprobe",

    -- Prevent writes when read-only fields are changed (e.g. _source/_format/info).
    -- Set to false to allow writing anyway.
    guard = true,
}

M.options = vim.deepcopy(defaults)

local group = vim.api.nvim_create_augroup("Omni", { clear = true })

-- Resolve plugin root from this file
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
    m4v = true
}

local FFMPEG_EXTS = {
    webm = true,
    avi = true,
    mov = true,
    mkv = true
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

local function notify_err(msg) vim.notify("omni.nvim: " .. msg, vim.log.levels.ERROR) end

local function notify_info(msg) vim.notify("omni.nvim: " .. msg, vim.log.levels.INFO) end

local function deep_equal(a, b)
    if a == b then
        return true
    end
    if type(a) == "number" and type(b) == "number" then
        if a ~= a and b ~= b then
            return true
        end
        local diff = math.abs(a - b)
        local scale = math.max(math.abs(a), math.abs(b), 1)
        return diff <= 1e-12 * scale
    end
    if type(a) ~= type(b) or type(a) ~= "table" then
        return false
    end

    -- Compare array/hash keys.
    -- JSON objects/arrays decoded by vim.json.
    local seen = {}
    for k, v in pairs(a) do
        seen[k] = true
        if not deep_equal(v, b[k]) then
            return false
        end
    end
    for k, _ in pairs(b) do
        if not seen[k] then
            return false
        end
    end
    return true
end

local function guard_violations(original, current, backend)
    local violations = {}

    if type(original) ~= "table" or type(current) ~= "table" then
        return { "<root>" }
    end

    if backend == "ffmpeg" then
        -- Writable: format.tags only. Everything else is read-only.
        local orig_format = type(original.format) == "table" and original.format or {}
        local curr_format = type(current.format) == "table" and current.format or {}

        local seen = {}
        for k, _ in pairs(original) do
            seen[k] = true
            if k == "format" then
                -- compare format except tags
            elseif not deep_equal(original[k], current[k]) then
                table.insert(violations, k)
            end
        end
        for k, _ in pairs(current) do
            if not seen[k] then
                if k == "format" then
                    -- handled below
                else
                    table.insert(violations, k)
                end
            end
        end

        local seen_fmt = {}
        for k, _ in pairs(orig_format) do
            seen_fmt[k] = true
            if k ~= "tags" and not deep_equal(orig_format[k], curr_format[k]) then
                table.insert(violations, "format." .. tostring(k))
            end
        end
        for k, _ in pairs(curr_format) do
            if not seen_fmt[k] and k ~= "tags" then
                table.insert(violations, "format." .. tostring(k))
            end
        end

        -- If format.tags exists but format itself changed type in a weird way, catch it.
        if original.format ~= nil and type(current.format) ~= "table" then
            table.insert(violations, "format")
        end

        return violations
    end

    -- Mutagen backend (default): writable = tags only.
    local seen = {}
    for k, _ in pairs(original) do
        seen[k] = true
        if k ~= "tags" and not deep_equal(original[k], current[k]) then
            table.insert(violations, k)
        end
    end
    for k, _ in pairs(current) do
        if not seen[k] and k ~= "tags" then
            table.insert(violations, k)
        end
    end

    table.sort(violations, function(a, b) return tostring(a) < tostring(b) end)
    return violations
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
-- FFmpeg/FFprobe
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

local function ffmpeg_write(path, content, original_raw)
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
    -- Keep existing metadata mapping, then apply edited tags.
    table.insert(cmd, "-map_metadata")
    table.insert(cmd, "0")

    -- If a tag existed before but was removed from format.tags, explicitly clear it.
    local original_tags = {}
    if type(original_raw) == "string" and original_raw ~= "" then
        local ok_orig, orig = pcall(vim.json.decode, original_raw)
        if ok_orig and type(orig) == "table" and type(orig.format) == "table" and type(orig.format.tags) == "table" then
            original_tags = orig.format.tags
        end
    end
    for k, _ in pairs(original_tags) do
        if fmt.tags[k] == nil then
            table.insert(cmd, "-metadata")
            table.insert(cmd, tostring(k) .. "=")
        end
    end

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

-- Test surface (no behavior change)
M._deep_equal = deep_equal
M._guard_violations = guard_violations
M._backend_for = backend_for
M._get_ext = get_ext
M._extension_patterns = extension_patterns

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

function M.write_metadata(path, content, original_raw)
    local backend = backend_for(path)
    if backend == "ffmpeg" then
        return ffmpeg_write(path, content, original_raw)
    end
    return mutagen_write(path, content)
end

function M.open(path, buf)
    path = vim.fn.fnamemodify(path, ":p")
    buf = buf or vim.api.nvim_get_current_buf()

    local lines, err = M.read(path)
    local content = table.concat(err or lines, "\n")

    vim.bo[buf].modifiable = true
    vim.bo[buf].readonly = false
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, err or lines)

    vim.bo[buf].buftype = "acwrite"
    vim.bo[buf].swapfile = false
    vim.bo[buf].filetype = err and "text" or "json"
    vim.bo[buf].modified = false

    vim.b[buf].omni_source = path
    vim.b[buf].omni_backend = backend_for(path)
    vim.b[buf].omni_original = (not err) and content or nil
end

function M.write(path, buf)
    buf = buf or vim.api.nvim_get_current_buf()
    path = vim.b[buf].omni_source or vim.fn.fnamemodify(path, ":p")

    local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
    local content = table.concat(lines, "\n")

    -- Basic JSON validation before touching the file
    local ok_json, decoded_or_err = pcall(vim.json.decode, content)
    if not ok_json then
        notify_err("invalid JSON: " .. tostring(decoded_or_err))
        return
    end

    local original_raw = vim.b[buf].omni_original

    if M.options.guard then
        if type(original_raw) == "string" and original_raw ~= "" then
            local ok_orig, original = pcall(vim.json.decode, original_raw)
            if ok_orig then
                local violations = guard_violations(original, decoded_or_err, vim.b[buf].omni_backend)
                if #violations > 0 then
                    notify_err(
                        "refusing to write: read-only field(s) changed: "
                            .. table.concat(violations, ", ")
                            .. " (set guard = false to override)"
                    )
                    return
                end
            end
        end
    end

    local ok, err = M.write_metadata(path, content, original_raw)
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

    local ok = pcall(vim.api.nvim_clear_autocmds, { group = group })
    if not ok then
        group = vim.api.nvim_create_augroup("Omni", { clear = true })
    end

    local patterns = extension_patterns(M.options.extensions)

    vim.api.nvim_create_autocmd("BufReadCmd", {
        group = group,
        pattern = patterns,
        desc = "Load media metadata",
        callback = function(ev)
            M.open(ev.match, ev.buf)
        end
    })

    vim.api.nvim_create_autocmd("BufWriteCmd", {
        group = group,
        pattern = patterns,
        desc = "Apply edited media metadata",
        callback = function(ev)
            M.write(ev.match, ev.buf)
        end
    })
end

return M
