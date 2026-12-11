--[[--
Localisation (i18n) for the Weather Screensaver plugin.

32 European languages, Russian excluded at the user's request:
be, bg, bs, cs, da, de, el, en, es, et, fi, fr, ga, hr, hu, is, it, lt,
lv, mk, mt, nb, nl, pl, pt, ro, sk, sl, sq, sr, sv, uk.

How it works: translation tables live in four group files
(i18n_west, i18n_north, i18n_central, i18n_east), each a pure table
keyed by language code. Every language provides the same three
sections: `ui` (menu/dialog/message strings), `labels` (screensaver
detail labels) and `codes` (WMO weather descriptions, keyed by code,
plus `unknown`). English is the fallback for any missing string, so
a partial translation can never crash or blank the UI.

The plugin's own language setting (config.language, changeable from
the menu under Language…) drives everything: menus, dialogs and the
rendered screensaver. KOReader's gettext `_()` is NOT used for these
strings, because the plugin's custom strings are not in KOReader's
translation catalog — `_()` would return English for all of them.

Non-Latin scripts (Greek, Cyrillic): the UI strings are in the
native script (KOReader's UI font renders them). The 5x7 bitmap
font used for the PNG screensaver draws Cyrillic natively; Greek
still has no glyphs, so font.lua transliterates Greek to Latin
letters and the screensaver stays readable instead of showing
"?" everywhere.
--]]--

local i18n = {}

i18n.LANGUAGES = {
    { code = "be", name = "Belarusian" },
    { code = "bg", name = "Bulgarian" },
    { code = "bs", name = "Bosnian" },
    { code = "cs", name = "Czech" },
    { code = "da", name = "Danish" },
    { code = "de", name = "German" },
    { code = "el", name = "Greek" },
    { code = "en", name = "English" },
    { code = "es", name = "Spanish" },
    { code = "et", name = "Estonian" },
    { code = "fi", name = "Finnish" },
    { code = "fr", name = "French" },
    { code = "ga", name = "Irish" },
    { code = "hr", name = "Croatian" },
    { code = "hu", name = "Hungarian" },
    { code = "is", name = "Icelandic" },
    { code = "it", name = "Italian" },
    { code = "lt", name = "Lithuanian" },
    { code = "lv", name = "Latvian" },
    { code = "mk", name = "Macedonian" },
    { code = "mt", name = "Maltese" },
    { code = "nb", name = "Norwegian" },
    { code = "nl", name = "Dutch" },
    { code = "pl", name = "Polish" },
    { code = "pt", name = "Portuguese" },
    { code = "ro", name = "Romanian" },
    { code = "sk", name = "Slovak" },
    { code = "sl", name = "Slovenian" },
    { code = "sq", name = "Albanian" },
    { code = "sr", name = "Serbian" },
    { code = "sv", name = "Swedish" },
    { code = "uk", name = "Ukrainian" },
}

i18n.CODES = { 0, 1, 2, 3, 45, 48, 51, 53, 55, 56, 57, 61, 63, 65,
               66, 67, 71, 73, 75, 77, 80, 81, 82, 85, 86, 95, 96, 97, 99 }

i18n.UI_KEYS = {
    "plugin_name", "update_now", "set_location", "set_location_menu",
    "show_settings", "search_city", "custom_location", "choose_city",
    "search", "save", "cancel", "set_location_title", "search_city_title",
    "location_name_desc", "latitude_desc", "longitude_desc", "timezone_desc",
    "bad_config", "bad_location", "could_not_save", "location_set_to",
    "tap_update", "custom_unavailable", "results_unavailable",
    "search_unavailable", "type_city", "search_failed", "no_city_prefix",
    "no_city_suffix", "updated", "update_failed", "last_good",
    "location_label", "timezone_label", "size_label", "units_label",
    "output_label", "language_menu", "search_hint",
    "design_menu", "design_classic", "design_minimal",
    "design_forecast",
    "auto_update_menu", "auto_update_toggle", "auto_update_time",
    "auto_update_time_title", "auto_update_time_hint",
    "auto_update_time_bad", "auto_update_time_set",
    "auto_update_time_unavailable", "auto_update_label",
    "auto_update_time_label", "next_update_label", "last_update_label",
    "auto_update_on", "auto_update_off",
    "auto_update_schedule", "auto_update_schedule_daily",
    "auto_update_interval_1h", "auto_update_interval_6h",
    "auto_update_interval_12h", "auto_update_interval_24h",
    "auto_update_schedule_label",
}

i18n.LABEL_KEYS = { "feels_like", "humidity", "wind", "pressure",
                    "cloud", "precip", "gusts" }

-- English is the built-in reference (also the fallback).
local EN = {
    ui = {
        plugin_name = "Weather Screensaver",
        update_now = "Update weather screensaver now",
        set_location = "Set location: ",
        set_location_menu = "Set location…",
        show_settings = "Show current settings",
        search_city = "Search city…",
        custom_location = "Custom location…",
        choose_city = "Choose a city",
        search = "Search",
        save = "Save",
        cancel = "Cancel",
        set_location_title = "Set location",
        search_city_title = "Search city",
        location_name_desc = "Location name (shown on the screensaver)",
        latitude_desc = "Latitude, decimal degrees (−90 … 90)",
        longitude_desc = "Longitude, decimal degrees (−180 … 180)",
        timezone_desc = "Timezone, e.g. Europe/Warsaw",
        bad_config = "Weather Screensaver: bad configuration: ",
        bad_location = "Weather Screensaver: bad location: ",
        could_not_save = "Weather Screensaver: could not save location: ",
        location_set_to = "Location set to ",
        tap_update = "Tap “Update weather screensaver now” to fetch weather for it.",
        custom_unavailable = "Weather Screensaver: custom location dialog is unavailable in this KOReader version.",
        results_unavailable = "Weather Screensaver: results dialog is unavailable in this KOReader version.",
        search_unavailable = "Weather Screensaver: search dialog is unavailable in this KOReader version.",
        type_city = "Weather Screensaver: type a city name to search for.",
        search_failed = "City search failed: ",
        no_city_prefix = "No city found for “",
        no_city_suffix = "”. Try another spelling.",
        updated = "Weather screensaver updated: ",
        update_failed = "Weather update failed: ",
        last_good = "Last good image was kept.",
        location_label = "Location: ",
        timezone_label = "Timezone: ",
        size_label = "Size: ",
        units_label = "Units: ",
        output_label = "Output: ",
        design_label = "Design: ",
        language_menu = "Language…",
        search_hint = "e.g. Gdynia",
        design_menu = "Design…",
        design_classic = "Classic",
        design_minimal = "Minimal",
        design_forecast = "Forecast",
        auto_update_menu = "Auto-update…",
        auto_update_toggle = "Automatic updates",
        auto_update_time = "Update time…",
        auto_update_time_title = "Set update time",
        auto_update_time_hint = "Time in HH:MM, e.g. 10:00",
        auto_update_time_bad = "Weather Screensaver: time must be HH:MM, e.g. 10:00: ",
        auto_update_time_set = "Auto-update time set to %s",
        auto_update_time_unavailable = "Weather Screensaver: time dialog is unavailable in this KOReader version.",
        auto_update_label = "Auto-update: ",
        auto_update_time_label = "Update time: ",
        next_update_label = "Next update: ",
        last_update_label = "Last automatic update: ",
        auto_update_on = "On",
        auto_update_off = "Off",
        auto_update_schedule = "Update schedule…",
        auto_update_schedule_daily = "Daily at a set time",
        auto_update_interval_1h = "Every hour",
        auto_update_interval_6h = "Every 6 hours",
        auto_update_interval_12h = "Every 12 hours",
        auto_update_interval_24h = "Every 24 hours",
        auto_update_schedule_label = "Schedule: ",
    },
    labels = {
        feels_like = "Feels like",
        humidity = "Humidity",
        wind = "Wind",
        pressure = "Pressure",
        cloud = "Cloud cover",
        precip = "Precipitation",
        gusts = "Wind gusts",
    },
    codes = {
        [0] = "Clear sky", [1] = "Mainly clear", [2] = "Partly cloudy",
        [3] = "Overcast", [45] = "Fog", [48] = "Depositing rime fog",
        [51] = "Light drizzle", [53] = "Moderate drizzle",
        [55] = "Dense drizzle", [56] = "Light freezing drizzle",
        [57] = "Dense freezing drizzle", [61] = "Slight rain",
        [63] = "Moderate rain", [65] = "Heavy rain",
        [66] = "Light freezing rain", [67] = "Heavy freezing rain",
        [71] = "Slight snowfall", [73] = "Moderate snowfall",
        [75] = "Heavy snowfall", [77] = "Snow grains",
        [80] = "Slight rain showers", [81] = "Moderate rain showers",
        [82] = "Violent rain showers", [85] = "Slight snow showers",
        [86] = "Heavy snow showers", [95] = "Thunderstorm",
        [96] = "Thunderstorm with slight hail", [97] = "Heavy thunderstorm",
        [99] = "Thunderstorm with heavy hail",
        unknown = "Unknown",
    },
}

local DATA = { en = EN }

local function load_group(name)
    local ok, mod = pcall(require, name)
    if ok and type(mod) == "table" then
        for code, tbl in pairs(mod) do DATA[code] = tbl end
        return true
    end
    return false
end

-- Group files are loaded lazily on first use, so a missing group file
-- degrades to English instead of failing the require.
local loaded = false
local function ensure_loaded()
    if loaded then return end
    loaded = true
    load_group("i18n_west")
    load_group("i18n_north")
    load_group("i18n_central")
    load_group("i18n_east")
    -- Polish is bundled here (the user's language) so the plugin
    -- works even if a group file is missing.
    DATA.pl = DATA.pl or {
        ui = {
            plugin_name = "Pogoda na wygaszaczu",
            update_now = "Aktualizuj pogodę teraz",
            set_location = "Ustaw lokalizację: ",
            set_location_menu = "Ustaw lokalizację…",
            show_settings = "Pokaż bieżące ustawienia",
            search_city = "Szukaj miasta…",
            custom_location = "Własna lokalizacja…",
            choose_city = "Wybierz miasto",
            search = "Szukaj",
            save = "Zapisz",
            cancel = "Anuluj",
            set_location_title = "Ustaw lokalizację",
            search_city_title = "Szukaj miasta",
            location_name_desc = "Nazwa lokalizacji (widoczna na wygaszaczu)",
            latitude_desc = "Szerokość geograficzna, stopnie dziesiętne (−90 … 90)",
            longitude_desc = "Długość geograficzna, stopnie dziesiętne (−180 … 180)",
            timezone_desc = "Strefa czasowa, np. Europe/Warsaw",
            bad_config = "Pogoda na wygaszaczu: błędna konfiguracja: ",
            bad_location = "Pogoda na wygaszaczu: błędna lokalizacja: ",
            could_not_save = "Pogoda na wygaszaczu: nie można zapisać lokalizacji: ",
            location_set_to = "Ustawiono lokalizację: ",
            tap_update = "Dotknij „Aktualizuj pogodę teraz”, aby pobrać pogodę.",
            custom_unavailable = "Pogoda na wygaszaczu: okno własnej lokalizacji jest niedostępne w tej wersji KOReadera.",
            results_unavailable = "Pogoda na wygaszaczu: okno wyników jest niedostępne w tej wersji KOReadera.",
            search_unavailable = "Pogoda na wygaszaczu: okno wyszukiwania jest niedostępne w tej wersji KOReadera.",
            type_city = "Pogoda na wygaszaczu: wpisz nazwę miasta.",
            search_failed = "Wyszukiwanie miasta nie powiodło się: ",
            no_city_prefix = "Nie znaleziono miasta „",
            no_city_suffix = "”. Spróbuj inną pisownię.",
            updated = "Wygaszacz pogody zaktualizowany: ",
            update_failed = "Aktualizacja pogody nie powiodła się: ",
            last_good = "Zachowano ostatni dobry obraz.",
            location_label = "Lokalizacja: ",
            timezone_label = "Strefa czasowa: ",
            size_label = "Rozmiar: ",
            units_label = "Jednostki: ",
            output_label = "Wyjście: ",
            design_label = "Wygląd: ",
            language_menu = "Język…",
            search_hint = "np. Gdynia",
            design_menu = "Wygląd…",
            design_classic = "Klasyczny",
            design_minimal = "Minimalny",
            design_forecast = "Prognoza",
            auto_update_menu = "Aktualizacja automatyczna…",
            auto_update_toggle = "Aktualizacje automatyczne",
            auto_update_time = "Godzina aktualizacji…",
            auto_update_time_title = "Ustaw godzinę aktualizacji",
            auto_update_time_hint = "Godzina w formacie GG:MM, np. 10:00",
            auto_update_time_bad = "Pogoda na wygaszaczu: godzina musi być w formacie GG:MM, np. 10:00: ",
            auto_update_time_set = "Ustawiono godzinę aktualizacji automatycznej: %s",
            auto_update_time_unavailable = "Pogoda na wygaszaczu: okno godziny jest niedostępne w tej wersji KOReadera.",
            auto_update_label = "Aktualizacja automatyczna: ",
            auto_update_time_label = "Godzina aktualizacji: ",
            next_update_label = "Następna aktualizacja: ",
            last_update_label = "Ostatnia aktualizacja automatyczna: ",
            auto_update_on = "Włączona",
            auto_update_off = "Wyłączona",
            auto_update_schedule = "Harmonogram aktualizacji…",
            auto_update_schedule_daily = "Codziennie o ustalonej godzinie",
            auto_update_interval_1h = "Co godzinę",
            auto_update_interval_6h = "Co 6 godzin",
            auto_update_interval_12h = "Co 12 godzin",
            auto_update_interval_24h = "Co 24 godziny",
            auto_update_schedule_label = "Harmonogram: ",
        },
        labels = {
            feels_like = "Odczuwalna",
            humidity = "Wilgotność",
            wind = "Wiatr",
            pressure = "Ciśnienie",
            cloud = "Zachmurzenie",
            precip = "Opady",
            gusts = "Porywy wiatru",
        },
        codes = {
            [0] = "Bezchmurnie", [1] = "Przeważnie bezchmurnie",
            [2] = "Częściowe zachmurzenie", [3] = "Zachmurzenie całkowite",
            [45] = "Mgła", [48] = "Mgła osadzająca szadź",
            [51] = "Lekka mżawka", [53] = "Umiarkowana mżawka",
            [55] = "Gęsta mżawka", [56] = "Lekka marznąca mżawka",
            [57] = "Gęsta marznąca mżawka", [61] = "Lekki deszcz",
            [63] = "Umiarkowany deszcz", [65] = "Silny deszcz",
            [66] = "Lekki marznący deszcz", [67] = "Silny marznący deszcz",
            [71] = "Lekkie opady śniegu", [73] = "Umiarkowane opady śniegu",
            [75] = "Silne opady śniegu", [77] = "Ziarna śniegu",
            [80] = "Lekkie przelotne deszcze",
            [81] = "Umiarkowane przelotne deszcze",
            [82] = "Gwałtowne przelotne deszcze",
            [85] = "Lekkie przelotne opady śniegu",
            [86] = "Silne przelotne opady śniegu",
            [95] = "Burza", [96] = "Burza z lekkim gradem",
            [97] = "Silna burza", [99] = "Burza z silnym gradem",
            unknown = "Nieznana pogoda",
        },
    }
end

function i18n.is_supported(lang)
    ensure_loaded()
    for _, l in ipairs(i18n.LANGUAGES) do
        if l.code == lang then return true end
    end
    return false
end

local function section(lang, name)
    ensure_loaded()
    local tbl = DATA[lang]
    if tbl and tbl[name] then return tbl[name] end
    return EN[name]
end

--- Translate a UI string key; falls back to English, then to the key.
function i18n.t(lang, key)
    local ui = section(lang, "ui")
    if ui[key] and ui[key] ~= "" then return ui[key] end
    if EN.ui[key] then return EN.ui[key] end
    return key
end

--- Screensaver detail labels for a language (English fallback per key).
function i18n.labels(lang)
    local got = section(lang, "labels")
    local out = {}
    for _, k in ipairs(i18n.LABEL_KEYS) do
        out[k] = (got[k] and got[k] ~= "") and got[k] or EN.labels[k]
    end
    return out
end

--- WMO weather-code description for a language (English fallback).
-- Returns nil for a code that is in no table (unknown codes), so the
-- caller can use its own per-language UNKNOWN text.
function i18n.code_description(code, lang)
    local codes = section(lang, "codes")
    local entry = codes[code]
    if entry and entry ~= "" then return entry end
    entry = EN.codes[code]
    if entry then return entry end
    return nil
end

--- Raw data for one language (for tests); nil if not loaded.
function i18n.data(lang)
    ensure_loaded()
    return DATA[lang]
end

return i18n
