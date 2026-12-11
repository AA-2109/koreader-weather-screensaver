local i18n = require("i18n")
local codes = require("weather_codes")
local font = require("font5x7")
local config = require("config")

run("i18n: 32 languages listed, no Russian", function()
    assert_eq(#i18n.LANGUAGES, 32)
    for _, l in ipairs(i18n.LANGUAGES) do
        assert_true(l.code ~= "ru", "Russian must not be listed")
        assert_true(i18n.is_supported(l.code), l.code .. " not supported")
    end
    assert_true(not i18n.is_supported("ru"), "ru must be unsupported")
    assert_true(not i18n.is_supported("xx"), "xx must be unsupported")
end)

run("i18n: every language has every UI key, label and WMO code", function()
    for _, l in ipairs(i18n.LANGUAGES) do
        local data = i18n.data(l.code)
        assert_not_nil(data, "no data for " .. l.code)
        for _, k in ipairs(i18n.UI_KEYS) do
            assert_true(data.ui and data.ui[k] and data.ui[k] ~= "",
                l.code .. " missing ui key " .. k)
        end
        for _, k in ipairs(i18n.LABEL_KEYS) do
            assert_true(data.labels and data.labels[k] and data.labels[k] ~= "",
                l.code .. " missing label " .. k)
        end
        for _, c in ipairs(i18n.CODES) do
            assert_true(data.codes and data.codes[c] and data.codes[c] ~= "",
                l.code .. " missing code " .. c)
        end
        assert_true(data.codes.unknown and data.codes.unknown ~= "",
            l.code .. " missing unknown")
    end
end)

run("i18n: fallback to English for unknown language and missing keys", function()
    assert_eq(i18n.t("xx", "update_now"), "Update weather screensaver now")
    assert_eq(i18n.t("xx", "cancel"), "Cancel")
    assert_eq(i18n.t("de", "no_such_key"), "no_such_key")
    assert_eq(i18n.code_description(0, "xx"), "Clear sky")
    assert_eq(i18n.code_description(999, "de"), nil)
end)

run("i18n: bad-time message has no dangling colon (run 9)", function()
    -- The message is shown standalone (no value appended), but every
    -- translation ended with ": " — a leftover from when the raw parse
    -- error was appended. Labels and "…: " prefixes are intentional
    -- and are not covered by this test.
    for _, l in ipairs(i18n.LANGUAGES) do
        local msg = i18n.t(l.code, "auto_update_time_bad")
        assert_true(msg:sub(-1) ~= " " and msg:sub(-1) ~= ":",
            l.code .. " auto_update_time_bad ends with dangling ': ': " .. msg)
        assert_true(msg:find("10:00", 1, true) ~= nil,
            l.code .. " auto_update_time_bad lost its example: " .. msg)
    end
end)

run("i18n: German, French and Greek translations are used", function()
    assert_eq(i18n.t("de", "update_now"), "Wetter jetzt aktualisieren")
    assert_eq(i18n.t("fr", "search_city"), "Rechercher une ville…")
    assert_eq(i18n.code_description(0, "de"), "Klarer Himmel")
    assert_eq(i18n.code_description(95, "el"), "Καταιγίδα")
    assert_eq(i18n.code_description(71, "uk"), "Невеликий сніг")
    local labels = i18n.labels("es")
    assert_eq(labels.humidity, "Humedad")
    assert_eq(labels.wind, "Viento")
end)

run("i18n: weather_codes.describe uses translations and unknown fallback", function()
    assert_eq(codes.describe(0, "de"), "Klarer Himmel")
    assert_eq(codes.describe(0, "pl"), "Bezchmurnie")
    assert_eq(codes.describe(0, "en"), "Clear sky")
    assert_eq(codes.describe(999, "pl"), "Nieznana pogoda")
    assert_eq(codes.describe(999, "de"), "Unbekannt")
    assert_eq(codes.describe(999, "en"), "Unknown")
    assert_eq(codes.describe(nil, "en"), "Unknown")
end)

run("i18n: config accepts all 32 languages, rejects Russian", function()
    for _, l in ipairs(i18n.LANGUAGES) do
        local cfg, errs = config.from_user({ language = l.code })
        assert_not_nil(cfg, "language " .. l.code .. " rejected: "
            .. table.concat(errs or {}, "; "))
    end
    local cfg = config.from_user({ language = "ru" })
    assert_nil(cfg, "Russian must be rejected")
    cfg = config.from_user({ language = "xx" })
    assert_nil(cfg, "unknown language must be rejected")
end)

run("i18n: font transliterates diacritics and Greek, keeps Cyrillic native", function()
    -- The bitmap font is all-caps, so transliteration yields capitals.
    assert_eq(font.transliterate("Café"), "CafE")
    assert_eq(font.transliterate("München"), "MUnchen")
    assert_eq(font.transliterate("Zürich"), "ZUrich")
    assert_eq(font.transliterate("Łódź"), "Łódź") -- Polish glyphs kept
    assert_eq(font.transliterate("Bezchmurnie"), "Bezchmurnie")
    assert_eq(font.transliterate("Καθαρός"), "KATHAROS")
    assert_eq(font.transliterate("Ясно"), "Ясно") -- Cyrillic glyphs kept
    assert_eq(font.transliterate("Бурза"), "Бурза")
    assert_eq(font.transliterate("São Paulo"), "SAo Paulo")
    -- transliterated text must contain no "?" glyphs for these inputs
    local w = font.text_width("Καθαρός", 1)
    assert_true(w > 0, "Greek width must be positive")
end)

run("i18n: screensaver layout has no overflow in any language", function()
    local render = require("render")
    for _, l in ipairs(i18n.LANGUAGES) do
        local cfg = config.from_user({ language = l.code,
            screen_width = 1072, screen_height = 1448 })
        assert_not_nil(cfg, "cfg for " .. l.code)
        for _, code in ipairs(i18n.CODES) do
            local w = { temperature = -3, apparent_temperature = -7,
                weather_code = code, humidity = 80, wind_speed = 18,
                wind_direction = 270, pressure = 1016, cloud_cover = 90,
                precipitation = 0.2, wind_gusts = 32,
                time = "2026-12-08T14:30",
                daily = {
                    { date = "2026-12-08", weather_code = code, temp_max = 0, temp_min = -5, precip_probability = 80 },
                    { date = "2026-12-09", weather_code = 3, temp_max = 2, temp_min = -3, precip_probability = 10 },
                    { date = "2026-12-10", weather_code = 0, temp_max = 4, temp_min = -1, precip_probability = 0 },
                } }
            local layout = render.layout(w, cfg)
            assert_eq(#layout.overflow, 0,
                "overflow in " .. l.code .. " for code " .. code .. ": "
                .. table.concat(layout.overflow, " | "))
        end
    end
end)
