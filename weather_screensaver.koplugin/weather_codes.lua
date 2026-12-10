--[[--
WMO weather-code mapping (Open-Meteo `weather_code`).

Source: Open-Meteo documentation, "WMO Weather interpretation codes (WW)"
(https://open-meteo.com/en/docs — e.g. the Forecast / GEM / Historical APIs
all publish the same table). Codes 96/99 are only produced by models with an
explicit hail forecast; 97 (heavy thunderstorm) is reported by some models.
Unknown / unlisted codes fall back to "unknown" — never crash on a new code.

Each entry: English + Polish description and a simple icon key used by
render.lua (sun, partly, cloud, fog, drizzle, rain, snow, storm, unknown).
--]]--

local codes = {}

codes.MAP = {
    [0]  = { en = "Clear sky",               pl = "Bezchmurnie",            icon = "sun" },
    [1]  = { en = "Mainly clear",            pl = "Przeważnie bezchmurnie", icon = "sun" },
    [2]  = { en = "Partly cloudy",           pl = "Częściowe zachmurzenie", icon = "partly" },
    [3]  = { en = "Overcast",                pl = "Zachmurzenie całkowite", icon = "cloud" },
    [45] = { en = "Fog",                     pl = "Mgła",                   icon = "fog" },
    [48] = { en = "Depositing rime fog",     pl = "Mgła osadzająca szadź",  icon = "fog" },
    [51] = { en = "Light drizzle",           pl = "Lekka mżawka",           icon = "drizzle" },
    [53] = { en = "Moderate drizzle",        pl = "Umiarkowana mżawka",     icon = "drizzle" },
    [55] = { en = "Dense drizzle",           pl = "Gęsta mżawka",           icon = "drizzle" },
    [56] = { en = "Light freezing drizzle",  pl = "Lekka marznąca mżawka",  icon = "drizzle" },
    [57] = { en = "Dense freezing drizzle",  pl = "Gęsta marznąca mżawka",  icon = "drizzle" },
    [61] = { en = "Slight rain",             pl = "Lekki deszcz",           icon = "rain" },
    [63] = { en = "Moderate rain",           pl = "Umiarkowany deszcz",     icon = "rain" },
    [65] = { en = "Heavy rain",              pl = "Silny deszcz",           icon = "rain" },
    [66] = { en = "Light freezing rain",     pl = "Lekki marznący deszcz",  icon = "rain" },
    [67] = { en = "Heavy freezing rain",     pl = "Silny marznący deszcz",  icon = "rain" },
    [71] = { en = "Slight snowfall",         pl = "Lekkie opady śniegu",    icon = "snow" },
    [73] = { en = "Moderate snowfall",       pl = "Umiarkowane opady śniegu", icon = "snow" },
    [75] = { en = "Heavy snowfall",          pl = "Silne opady śniegu",     icon = "snow" },
    [77] = { en = "Snow grains",             pl = "Ziarna śniegu",          icon = "snow" },
    [80] = { en = "Slight rain showers",     pl = "Lekkie przelotne deszcze", icon = "rain" },
    [81] = { en = "Moderate rain showers",   pl = "Umiarkowane przelotne deszcze", icon = "rain" },
    [82] = { en = "Violent rain showers",    pl = "Gwałtowne przelotne deszcze", icon = "rain" },
    [85] = { en = "Slight snow showers",     pl = "Lekkie przelotne opady śniegu", icon = "snow" },
    [86] = { en = "Heavy snow showers",      pl = "Silne przelotne opady śniegu", icon = "snow" },
    [95] = { en = "Thunderstorm",            pl = "Burza",                  icon = "storm" },
    [96] = { en = "Thunderstorm with slight hail", pl = "Burza z lekkim gradem", icon = "storm" },
    [97] = { en = "Heavy thunderstorm",      pl = "Silna burza",            icon = "storm" },
    [99] = { en = "Thunderstorm with heavy hail", pl = "Burza z silnym gradem", icon = "storm" },
}

codes.UNKNOWN = { en = "Unknown", pl = "Nieznana pogoda", icon = "unknown" }

--- Describe a code in the requested language.
-- Descriptions come from i18n (31 languages, English fallback);
-- the en/pl entries in MAP below are kept as the reference and as
-- a fallback if i18n is unavailable. Unknown codes and non-numbers
-- return the UNKNOWN entry.
function codes.describe(code, lang)
    local ok, i18n = pcall(require, "i18n")
    if ok and i18n then
        local desc = i18n.code_description(code, lang)
        if desc then return desc end
        -- Unknown code: use the language's own "unknown" text if any.
        local data = i18n.data(lang)
        if data and data.codes and data.codes.unknown then
            return data.codes.unknown
        end
    end
    local entry = codes.MAP[code] or codes.UNKNOWN
    if lang == "pl" then return entry.pl end
    return entry.en
end

--- Icon key for a code ("sun", "partly", "cloud", "fog", "drizzle",
-- "rain", "snow", "storm" or "unknown").
function codes.icon_for(code)
    local entry = codes.MAP[code]
    if not entry then return "unknown" end
    return entry.icon
end

return codes
