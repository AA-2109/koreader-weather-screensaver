--[[--
Update orchestration (pure Lua — all side effects injected).

generate.update(cfg, fetch_fn, write_fn):
  1. fetch_fn(url) -> body, code, err   (http_adapter.fetch on device)
  2. decode + parse the Open-Meteo response
  3. render the PNG
  4. write_fn(path, png_bytes)         (output.write_png_atomic on device)

On ANY failure before step 4, write_fn is never called, so the last good
screensaver image on disk is preserved. This is the behaviour the tests
pin down (no-network / HTTP 500 / malformed JSON / missing fields).
--]]--

local weather = require("weather")
local render = require("render")

local generate = {}

--- Run one update. Returns ok, info|err.
-- info on success: { path=..., temperature=..., condition=..., updated_at=... }
function generate.update(cfg, fetch_fn, write_fn)
    local url = weather.build_url(cfg)
    local body, code, ferr = fetch_fn(url)
    if not body then
        return false, "network error: " .. tostring(ferr or ("HTTP " .. tostring(code)))
    end
    if code ~= 200 then
        return false, "Open-Meteo returned HTTP " .. tostring(code)
    end
    local decoded, derr = generate.decode_json(body)
    if not decoded then
        return false, "invalid JSON from Open-Meteo: " .. tostring(derr)
    end
    local w, perr = weather.parse_response(decoded)
    if not w then
        return false, perr
    end
    local rendered = render.render(w, cfg)
    local ok, werr = write_fn(cfg.output_path, rendered.png)
    if not ok then
        return false, "cannot save screensaver image: " .. tostring(werr)
    end
    return true, {
        path = cfg.output_path,
        temperature = weather.format_temperature(w.temperature, cfg.temperature_unit),
        condition = weather.describe(w, cfg.language),
        updated_at = weather.format_time(w.time),
    }
end

-- Overridable JSON entry point: http_adapter plugs the real decoder in
-- (rapidjson/json); the bundled pure-Lua decoder is the default.
local json_min = require("json_min")
function generate.decode_json(body)
    return json_min.decode(body)
end

return generate
