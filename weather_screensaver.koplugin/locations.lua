--[[--
Preset locations and custom-location parsing.

Pure Lua (no KOReader dependencies): a small list of cities the user
can pick from the KOReader menu, plus parsing/validation of a custom
location typed in the menu dialog. Validation reuses config.validate,
so the menu can never save a location the rest of the plugin rejects.
--]]--

local config = require("config")

local locations = {}

--- Presets in menu order. Coordinates are decimal degrees.
locations.PRESETS = {
    { location_name = "Warszawa", latitude = 52.23, longitude = 21.01, timezone = "Europe/Warsaw" },
    { location_name = "Wrocław",  latitude = 51.11, longitude = 17.04, timezone = "Europe/Warsaw" },
    { location_name = "Kraków",   latitude = 50.06, longitude = 19.94, timezone = "Europe/Warsaw" },
    { location_name = "Gdańsk",   latitude = 54.35, longitude = 18.65, timezone = "Europe/Warsaw" },
    { location_name = "Poznań",   latitude = 52.41, longitude = 16.93, timezone = "Europe/Warsaw" },
    { location_name = "Łódź",     latitude = 51.76, longitude = 19.46, timezone = "Europe/Warsaw" },
    { location_name = "Berlin",   latitude = 52.52, longitude = 13.40, timezone = "Europe/Berlin" },
    { location_name = "London",   latitude = 51.50, longitude = -0.12, timezone = "Europe/London" },
    { location_name = "Paris",    latitude = 48.85, longitude = 2.35,  timezone = "Europe/Paris" },
    { location_name = "New York", latitude = 40.71, longitude = -74.01, timezone = "America/New_York" },
}

--- Return a fresh copy of the preset with this name, or nil.
function locations.preset(name)
    for _, p in ipairs(locations.PRESETS) do
        if p.location_name == name then
            return {
                location_name = p.location_name,
                latitude = p.latitude,
                longitude = p.longitude,
                timezone = p.timezone,
            }
        end
    end
    return nil
end

--- Return a fresh copy of the preset list (menu order).
function locations.list()
    local out = {}
    for i, p in ipairs(locations.PRESETS) do
        out[i] = {
            location_name = p.location_name,
            latitude = p.latitude,
            longitude = p.longitude,
            timezone = p.timezone,
        }
    end
    return out
end

local function trim(s)
    if type(s) ~= "string" then return "" end
    return (string.gsub(s, "^%s*(.-)%s*$", "%1"))
end

--- Parse the four text fields of the custom-location dialog.
-- @return location|nil, errors|nil  (location has only the 4 location keys)
function locations.parse(name, lat_text, lon_text, timezone)
    local lat = tonumber(trim(lat_text))
    local lon = tonumber(trim(lon_text))
    -- tonumber(nil) is nil, and merging nil over the defaults would
    -- silently keep the default — reject non-numeric input explicitly.
    if lat == nil then return nil, { "latitude must be a number" } end
    if lon == nil then return nil, { "longitude must be a number" } end
    local cfg, errs = config.from_user({
        location_name = trim(name),
        latitude = lat,
        longitude = lon,
        timezone = trim(timezone),
    })
    if not cfg then return nil, errs end
    return {
        location_name = cfg.location_name,
        latitude = cfg.latitude,
        longitude = cfg.longitude,
        timezone = cfg.timezone,
    }, nil
end

--- Apply a location (preset or parsed custom) to a config table.
-- Only the four location keys change; everything else is preserved.
-- @return cfg|nil, errors|nil
function locations.apply(cfg, location)
    local merged = {}
    for k, v in pairs(cfg) do merged[k] = v end
    for _, k in ipairs({ "location_name", "latitude", "longitude", "timezone" }) do
        if location[k] ~= nil then merged[k] = location[k] end
    end
    return config.validate(merged)
end

--- Open-Meteo Geocoding API (same provider as the weather fetch,
-- also no API key): https://geocoding-api.open-meteo.com/v1/search
locations.GEOCODING_URL = "https://geocoding-api.open-meteo.com/v1/search"

local function url_encode(s)
    return (string.gsub(s, "([^%w%-%._~])", function(c)
        return string.format("%%%02X", string.byte(c))
    end))
end

--- Build the search URL for a city name, or nil when the name is empty.
function locations.search_url(name, count)
    local q = trim(name)
    if q == "" then return nil end
    count = count or 6
    return locations.GEOCODING_URL
        .. "?name=" .. url_encode(q)
        .. "&count=" .. tostring(count)
        .. "&language=en&format=json"
end

--- Parse a decoded Geocoding API response into a list of locations.
-- Each entry has the four location keys plus a `display` string
-- ("City, Region, Country") for the results dialog. A response with
-- no matches returns an empty list, not an error.
-- @return list|nil, errors|nil
function locations.parse_search_results(data)
    if type(data) ~= "table" then
        return nil, { "search response was not a JSON object" }
    end
    local raw = data.results
    if raw == nil then return {}, nil end
    if type(raw) ~= "table" then
        return nil, { "search response has no results list" }
    end
    local out = {}
    for _, r in ipairs(raw) do
        if type(r) == "table" and type(r.name) == "string"
            and type(r.latitude) == "number" and type(r.longitude) == "number"
            and type(r.timezone) == "string" then
            local display = r.name
            if type(r.admin1) == "string" and r.admin1 ~= "" then
                display = display .. ", " .. r.admin1
            end
            if type(r.country) == "string" and r.country ~= "" then
                display = display .. ", " .. r.country
            end
            out[#out + 1] = {
                location_name = r.name,
                latitude = r.latitude,
                longitude = r.longitude,
                timezone = r.timezone,
                display = display,
            }
        end
    end
    return out, nil
end

--- Handle a completed geocoding fetch: check the transport result
-- BEFORE decoding (fetch returns a possibly empty body even on a
-- non-200 response, and decoding that would blame the JSON for what
-- is really a network failure — the same rule generate.update uses).
-- decode_fn is http_adapter.decode_json on device, json_min.decode
-- in tests. @return results|nil, errors|nil
function locations.handle_search_response(body, code, err, decode_fn)
    if not body then
        return nil, { "network error: " .. tostring(err or ("HTTP " .. tostring(code))) }
    end
    if code ~= 200 then
        return nil, { "Open-Meteo returned HTTP " .. tostring(code) }
    end
    local ok, data = pcall(decode_fn, body)
    if not ok then
        return nil, { "could not read the search results" }
    end
    return locations.parse_search_results(data)
end

return locations
