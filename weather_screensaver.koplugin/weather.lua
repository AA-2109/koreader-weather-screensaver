--[[--
Open-Meteo client logic (pure Lua — no network, no KOReader APIs).

Endpoint: https://api.open-meteo.com/v1/forecast (no API key).
Docs: https://open-meteo.com/en/docs — current variables
temperature_2m, relative_humidity_2m, apparent_temperature, is_day,
precipitation, weather_code, cloud_cover, pressure_msl, wind_speed_10m,
wind_direction_10m, wind_gusts_10m; daily weather_code,
temperature_2m_max, temperature_2m_min, precipitation_probability_max.

Actual HTTP lives in http_adapter.lua; this module builds the URL and
parses an already-decoded JSON table, so it is fully unit-testable.
--]]--

local weather_codes = require("weather_codes")

local weather = {}

weather.API_URL = "https://api.open-meteo.com/v1/forecast"

local CURRENT_VARS = {
    "temperature_2m", "relative_humidity_2m", "apparent_temperature",
    "is_day", "precipitation", "weather_code", "cloud_cover",
    "pressure_msl", "wind_speed_10m", "wind_direction_10m",
    "wind_gusts_10m",
}
local DAILY_VARS = {
    "weather_code", "temperature_2m_max", "temperature_2m_min",
    "precipitation_probability_max",
}

local function url_escape(s)
    return (string.gsub(s, "([^A-Za-z0-9_%.%-%~])", function(c)
        return string.format("%%%02X", string.byte(c))
    end))
end

--- Build the forecast URL for a validated config table.
function weather.build_url(cfg)
    local parts = {
        "latitude=" .. tostring(cfg.latitude),
        "longitude=" .. tostring(cfg.longitude),
        "current=" .. table.concat(CURRENT_VARS, ","),
        "daily=" .. table.concat(DAILY_VARS, ","),
        "timezone=" .. url_escape(cfg.timezone),
        "forecast_days=5",
        "temperature_unit=" .. cfg.temperature_unit,
        "wind_speed_unit=" .. cfg.wind_speed_unit,
    }
    return weather.API_URL .. "?" .. table.concat(parts, "&")
end

local function is_num(v) return type(v) == "number" end

--- Parse a decoded Open-Meteo JSON table into a plain weather table.
-- Required: `current.temperature_2m` and `current.weather_code`.
-- Everything else is optional (nil when absent) so a partial response
-- still renders instead of failing the whole update.
-- @return weather|nil, err|nil
function weather.parse_response(data)
    if type(data) ~= "table" then
        return nil, "response is not a JSON object"
    end
    if data.error then
        return nil, "Open-Meteo error: " .. tostring(data.error)
    end
    local cur = data.current
    if type(cur) ~= "table" then
        return nil, "response is missing 'current' weather"
    end
    if not is_num(cur.temperature_2m) then
        return nil, "response is missing 'current.temperature_2m'"
    end
    if not is_num(cur.weather_code) then
        return nil, "response is missing 'current.weather_code'"
    end

    local out = {
        temperature = cur.temperature_2m,
        apparent_temperature = cur.apparent_temperature, -- may be nil
        humidity = cur.relative_humidity_2m,
        is_day = cur.is_day == 1,
        precipitation = cur.precipitation,
        weather_code = cur.weather_code,
        cloud_cover = cur.cloud_cover,
        pressure = cur.pressure_msl,
        wind_speed = cur.wind_speed_10m,
        wind_direction = cur.wind_direction_10m,
        wind_gusts = cur.wind_gusts_10m,
        time = cur.time,
        daily = nil,
    }

    local daily = data.daily
    if type(daily) == "table" and type(daily.time) == "table" then
        local days = {}
        for i = 1, #daily.time do
            local function at(t, idx)
                if type(t) == "table" then return t[idx] end
                return nil
            end
            days[#days + 1] = {
                date = daily.time[i],
                weather_code = at(daily.weather_code, i),
                temp_max = at(daily.temperature_2m_max, i),
                temp_min = at(daily.temperature_2m_min, i),
                precip_probability = at(daily.precipitation_probability_max, i),
            }
        end
        if #days > 0 then out.daily = days end
    end
    return out
end

--- "2026-12-08T14:30" -> "14:30"; anything else passes through unchanged.
function weather.format_time(iso)
    if type(iso) ~= "string" then return nil end
    local hh, mm = string.match(iso, "T(%d%d):(%d%d)")
    if hh then return hh .. ":" .. mm end
    return iso
end

--- "2026-12-08" -> "08.12" (day.month, as used on the daily strip).
function weather.format_day(date)
    if type(date) ~= "string" then return "?" end
    local y, m, d = string.match(date, "(%d+)-(%d+)-(%d+)")
    if d then return d .. "." .. m end
    return date
end

local COMPASS = { "N", "NNE", "NE", "ENE", "E", "ESE", "SE", "SSE",
                  "S", "SSW", "SW", "WSW", "W", "WNW", "NW", "NNW" }

--- Wind direction in degrees (0-360) -> 16-point compass label.
function weather.wind_compass(deg)
    if not is_num(deg) then return nil end
    local idx = math.floor(((deg % 360) + 11.25) / 22.5) % 16 + 1
    return COMPASS[idx]
end

--- Format a temperature number for display, e.g. -3 -> "-3°C", 21.4 -> "21°C".
function weather.format_temperature(value, unit)
    if not is_num(value) then return "—" end
    local rounded = math.floor(value + 0.5)
    if value < 0 and rounded == 0 then rounded = 0 end
    if unit == "fahrenheit" then return tostring(rounded) .. "°F" end
    return tostring(rounded) .. "°C"
end

--- Format a wind speed for display, e.g. 12, "kmh" -> "12 km/h".
function weather.format_wind_speed(value, unit)
    if not is_num(value) then return "—" end
    local v = math.floor(value + 0.5)
    if unit == "ms" then return tostring(v) .. " m/s"
    elseif unit == "mph" then return tostring(v) .. " mph"
    elseif unit == "kn" then return tostring(v) .. " kn" end
    return tostring(v) .. " km/h"
end

--- Human-readable condition for a weather table + language.
function weather.describe(w, lang)
    if not w or not is_num(w.weather_code) then
        return weather_codes.describe(nil, lang)
    end
    return weather_codes.describe(w.weather_code, lang)
end

return weather
