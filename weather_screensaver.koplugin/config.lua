--[[--
Configuration for the Weather Screensaver plugin.

Pure Lua (no KOReader dependencies): defaults, merging and validation.
Persistence lives in koreader_adapter.lua (G_reader_settings) / main.lua;
this module only decides what a valid configuration looks like.

Defaults (confirmed by the user, 2026-12-08):
  location  Warsaw, Poland — latitude 52.23, longitude 21.01
  timezone  Europe/Warsaw
  units     Celsius, km/h
  screen    auto (0 x 0): the real device size is read from KOReader at
            update time (Device.screen, see koreader_adapter.screen_size);
            1072 x 1448 (Kindle Paperwhite 4) is only the fallback when
            KOReader cannot report a size (e.g. in the unit tests)
  language  pl (Polish weather descriptions; "en" for English)
  output    weather.png (resolved by the adapter to the KOReader
            screensaver folder on the device; see README.md)
--]]--

local config = {}

local autoupdate = require("autoupdate")

-- The screen size the pre-universal versions stored as their default
-- (Kindle Paperwhite 4). koreader_adapter.load_settings() treats a stored
-- 1072x1448 as "auto" (0,0): on a Paperwhite 4 auto resolves to exactly
-- this size, and on any other device it would pin the image to the wrong
-- size. An explicit size in settings.lua must differ from this.
config.LEGACY_DEFAULT_WIDTH = 1072
config.LEGACY_DEFAULT_HEIGHT = 1448

config.DEFAULTS = {
    latitude = 52.23,
    longitude = 21.01,
    timezone = "Europe/Warsaw",
    location_name = "Warszawa",
    language = "pl",
    temperature_unit = "celsius",
    wind_speed_unit = "kmh",
    screen_width = 0, -- 0 = auto: read the device screen size (see below)
    screen_height = 0,
    output_path = "weather.png",
    show_daily = true,
    update_on_start = false,
    design = "classic",
    auto_update = false,
    auto_update_time = autoupdate.DEFAULT_TIME,
    auto_update_interval = 0, -- 0 = daily at auto_update_time; else hours (1/6/12/24)
    last_auto_update = 0,
}

-- 32 European languages, Russian excluded at the user's request.
-- Must match i18n.LANGUAGES.
local VALID_LANGUAGES = { be = true, bg = true, bs = true, cs = true, da = true,
    de = true, el = true, en = true, es = true, et = true, fi = true,
    fr = true, ga = true, hr = true, hu = true, is = true, it = true,
    lt = true, lv = true, mk = true, mt = true, nb = true, nl = true,
    pl = true, pt = true, ro = true, sk = true, sl = true, sq = true,
    sr = true, sv = true, uk = true }
local VALID_TEMP_UNITS = { celsius = true, fahrenheit = true }
local VALID_WIND_UNITS = { kmh = true, ms = true, mph = true, kn = true }
-- Screensaver designs: classic (full dashboard), minimal (big
-- temperature only), forecast (today big, 4-day grid below).
local VALID_DESIGNS = { classic = true, minimal = true,
                        forecast = true }
config.DESIGNS = { "classic", "minimal", "forecast" }

local function is_number(v) return type(v) == "number" end
local function is_integer(v)
    return is_number(v) and v == math.floor(v)
end

--- Return a fresh copy of the defaults.
function config.defaults()
    local out = {}
    for k, v in pairs(config.DEFAULTS) do out[k] = v end
    return out
end

--- Merge user overrides over the defaults (unknown keys are kept out).
function config.merge(user)
    local out = config.defaults()
    if type(user) == "table" then
        for k, v in pairs(user) do
            if config.DEFAULTS[k] ~= nil then out[k] = v end
        end
    end
    return out
end

--- Validate a config table in place (normalises language/units case).
-- @return cfg|nil, errors|nil
function config.validate(cfg)
    local errors = {}
    local function err(msg) errors[#errors + 1] = msg end

    if type(cfg) ~= "table" then return nil, { "config must be a table" } end

    if not is_number(cfg.latitude) or cfg.latitude < -90 or cfg.latitude > 90 then
        err("latitude must be a number between -90 and 90")
    end
    if not is_number(cfg.longitude) or cfg.longitude < -180 or cfg.longitude > 180 then
        err("longitude must be a number between -180 and 180")
    end
    if type(cfg.timezone) ~= "string" or cfg.timezone == "" then
        err("timezone must be a non-empty string")
    end
    if type(cfg.location_name) ~= "string" or cfg.location_name == "" then
        err("location_name must be a non-empty string")
    end
    if type(cfg.language) == "string" then
        cfg.language = string.lower(cfg.language)
    end
    if not VALID_LANGUAGES[cfg.language] then
        err("language must be one of: be, bg, bs, cs, da, de, el, en, es, et, fi, fr, ga, hr, hu, is, it, lt, lv, mk, mt, nb, nl, pl, pt, ro, sk, sl, sq, sr, sv, uk")
    end
    if type(cfg.temperature_unit) == "string" then
        cfg.temperature_unit = string.lower(cfg.temperature_unit)
    end
    if not VALID_TEMP_UNITS[cfg.temperature_unit] then
        err("temperature_unit must be 'celsius' or 'fahrenheit'")
    end
    if type(cfg.wind_speed_unit) == "string" then
        cfg.wind_speed_unit = string.lower(cfg.wind_speed_unit)
    end
    if not VALID_WIND_UNITS[cfg.wind_speed_unit] then
        err("wind_speed_unit must be 'kmh', 'ms', 'mph' or 'kn'")
    end
    if not is_integer(cfg.screen_width)
        or (cfg.screen_width ~= 0
            and (cfg.screen_width < 100 or cfg.screen_width > 4000)) then
        err("screen_width must be 0 (auto) or an integer between 100 and 4000")
    end
    if not is_integer(cfg.screen_height)
        or (cfg.screen_height ~= 0
            and (cfg.screen_height < 100 or cfg.screen_height > 4000)) then
        err("screen_height must be 0 (auto) or an integer between 100 and 4000")
    end
    if (cfg.screen_width == 0) ~= (cfg.screen_height == 0) then
        err("screen_width and screen_height must both be 0 (auto) or both set")
    end
    if type(cfg.output_path) ~= "string" or cfg.output_path == "" then
        err("output_path must be a non-empty string")
    elseif not string.match(cfg.output_path, "%.png$") then
        err("output_path must end with .png")
    end
    if cfg.show_daily ~= nil and type(cfg.show_daily) ~= "boolean" then
        err("show_daily must be a boolean")
    end
    if cfg.update_on_start ~= nil and type(cfg.update_on_start) ~= "boolean" then
        err("update_on_start must be a boolean")
    end
    if type(cfg.design) == "string" then
        cfg.design = string.lower(cfg.design)
    end
    if not VALID_DESIGNS[cfg.design] then
        err("design must be 'classic', 'minimal' or 'forecast'")
    end
    if type(cfg.auto_update) ~= "boolean" then
        err("auto_update must be a boolean")
    end
    if type(cfg.auto_update_time) ~= "string" then
        err("auto_update_time must be HH:MM, e.g. 10:00")
    else
        -- parse_time returns hour, minute on success, nil + error on
        -- failure (the error message is the second return then).
        local hour, minute = autoupdate.parse_time(cfg.auto_update_time)
        if not hour then
            err(minute)
        else
            -- Normalise "9:5" to "09:05" so the stored value is canonical.
            cfg.auto_update_time = autoupdate.format_time(hour, minute)
        end
    end
    if not autoupdate.is_interval(cfg.auto_update_interval) then
        err("auto_update_interval must be 0 (daily) or 1, 6, 12, 24 (hours)")
    end
    if not is_number(cfg.last_auto_update) or cfg.last_auto_update < 0 then
        err("last_auto_update must be a unix timestamp >= 0")
    end

    if #errors > 0 then return nil, errors end
    return cfg, nil
end

--- Decide the pixel size to render at. Priority:
--   1. an explicit size in the config (both dimensions > 0);
--   2. the device size reported by KOReader (both dimensions valid);
--   3. the Paperwhite 4 fallback (1072x1448).
-- @return width, height (integers)
function config.resolve_screen_size(cfg, dev_w, dev_h)
    if cfg.screen_width > 0 and cfg.screen_height > 0 then
        return cfg.screen_width, cfg.screen_height
    end
    if type(dev_w) == "number" and type(dev_h) == "number"
        and dev_w >= 100 and dev_w <= 4000
        and dev_h >= 100 and dev_h <= 4000 then
        return math.floor(dev_w), math.floor(dev_h)
    end
    return config.LEGACY_DEFAULT_WIDTH, config.LEGACY_DEFAULT_HEIGHT
end

--- Merge + validate in one step; returns cfg|nil, errors|nil.
function config.from_user(user)
    return config.validate(config.merge(user))
end

return config
