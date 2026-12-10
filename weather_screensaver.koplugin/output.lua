--[[--
Atomic PNG output (pure Lua).

Writes to `<path>.tmp` in the same directory and renames it over `<path>`,
so a crash / power loss mid-write never leaves a half-written screensaver
behind, and a failed write never deletes the last good image.
--]]--

local output = {}

--- Write `data` (string) to `path` atomically.
-- @return true|nil, err|nil
function output.write_png_atomic(path, data)
    if type(path) ~= "string" or path == "" then
        return nil, "output path is empty"
    end
    if type(data) ~= "string" or #data == 0 then
        return nil, "nothing to write"
    end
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
