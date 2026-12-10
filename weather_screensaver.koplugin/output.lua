--[[--
Atomic PNG output (pure Lua).

Writes to `<path>.tmp` in the same directory and renames it over `<path>`,
so a crash / power loss mid-write never leaves a half-written screensaver
behind, and a failed write never deletes the last good image.
--]]--

local output = {}

--- Parent directory of `path`, or nil when there is none.
local function parent_dir(path)
    local dir = string.match(path, "^(.*)/[^/]*$")
    if dir == "" then return "/" end
    return dir
end

--- Shell-quote a path for `mkdir -p`.
local function shell_quote(s)
    return "'" .. string.gsub(s, "'", "'\\''") .. "'"
end

--- Best-effort creation of the parent directory of `path` (mkdir -p).
-- Returns true when the directory exists afterwards (or there is none
-- to create). Never fails the write by itself: if creation is
-- impossible, the following io.open still reports the real error.
-- Without this, writing to a fresh KOReader install fails with
-- "cannot open temp file .../screensaver/weather.png.tmp: No such
-- file or directory" simply because the screensaver/ folder does not
-- exist yet on the device.
local function ensure_parent_dir(path)
    local dir = parent_dir(path)
    if not dir or dir == "." then return true end
    -- Try luafilesystem first (bundled with KOReader), recursively.
    local ok_lfs, lfs = pcall(require, "lfs")
    if ok_lfs and lfs and lfs.mkdir then
        local function mkdir_p(d)
            if d == "" or d == "." or d == "/" then return true end
            local attrs_ok, attrs = pcall(lfs.attributes, d)
            if attrs_ok and attrs and attrs.mode == "directory" then
                return true
            end
            local parent = parent_dir(d)
            if parent and parent ~= d then mkdir_p(parent) end
            pcall(lfs.mkdir, d)
            local ok2, attrs2 = pcall(lfs.attributes, d)
            return ok2 and attrs2 and attrs2.mode == "directory"
        end
        if mkdir_p(dir) then return true end
    end
    -- Fallback: mkdir -p via the shell (works on Kindle/Linux).
    if os.execute then
        pcall(os.execute, "mkdir -p " .. shell_quote(dir) .. " 2>/dev/null")
    end
    return true
end

--- Write `data` (string) to `path` atomically.
-- @return true|nil, err|nil
function output.write_png_atomic(path, data)
    if type(path) ~= "string" or path == "" then
        return nil, "output path is empty"
    end
    if type(data) ~= "string" or #data == 0 then
        return nil, "nothing to write"
    end
    ensure_parent_dir(path)
    local tmp = path .. ".tmp"
    local f, err = io.open(tmp, "wb")
    if not f then return nil, "cannot open temp file: " .. tostring(err) end
    local ok, werr = f:write(data)
    if not ok then
        f:close()
        os.remove(tmp)
        return nil, "cannot write temp file: " .. tostring(werr)
    end
    f:close()
    local ok2, rerr = os.rename(tmp, path)
    if not ok2 then
        os.remove(tmp)
        return nil, "cannot rename temp file: " .. tostring(rerr)
    end
    return true
end

return output
