-- Tests for native Cyrillic support in the 5x7 bitmap font:
-- Ukrainian, Bulgarian and Macedonian render in Cyrillic on the
-- screensaver instead of being transliterated to Latin.
local font = require("font5x7")

-- Every Cyrillic letter used by uk / bg / mk / be (plus Russian letters
-- kept in the transliteration table for completeness).
-- Ў (U+040E) is Belarusian-only.
CYRILLIC_UPPER = "АБВГҐДЕЁЄЖЗИЙІЇЈКЛЉМНЊОПРСТУЎФХЦЧШЩЪЫЬЭЮЯЃЅЌЏ"
CYRILLIC_LOWER = "абвгґдеёєжзийіїјклљмнњопрстуўфхцчшщъыьэюяѓѕќџ"

run("cyrillic: every uppercase Cyrillic letter has a real glyph", function()
    for _, ch in ipairs(font.chars(CYRILLIC_UPPER)) do
        assert_true(font.has_glyph(ch), "no glyph for uppercase " .. ch)
    end
end)

run("cyrillic: every lowercase Cyrillic letter has a real glyph", function()
    for _, ch in ipairs(font.chars(CYRILLIC_LOWER)) do
        assert_true(font.has_glyph(ch), "no glyph for lowercase " .. ch)
    end
end)

run("cyrillic: transliteration keeps Cyrillic text unchanged", function()
    assert_eq(font.transliterate("Ясно"), "Ясно")
    assert_eq(font.transliterate("невеликий сніг"), "невеликий сніг")
    assert_eq(font.transliterate("Вітер"), "Вітер")
    assert_eq(font.transliterate("Тиск"), "Тиск")
    assert_eq(font.transliterate("Хмарність"), "Хмарність")
    assert_eq(font.transliterate("Опади"), "Опади")
    assert_eq(font.transliterate("Пориви вітру"), "Пориви вітру")
    assert_eq(font.transliterate("Бурза"), "Бурза")
    assert_eq(font.transliterate("Ѓорѓи"), "Ѓорѓи")
    assert_eq(font.transliterate("Ѕвезда"), "Ѕвезда")
    assert_eq(font.transliterate("Џез"), "Џез")
    -- Belarusian (Ў is unique to it; Ё appears in its words too).
    assert_eq(font.transliterate("Навальніца"), "Навальніца")
    assert_eq(font.transliterate("Лёгкая імжа"), "Лёгкая імжа")
    assert_eq(font.transliterate("Ў"), "Ў")
    assert_eq(font.transliterate("ў"), "ў")
    assert_eq(font.transliterate("Вецер"), "Вецер")
    assert_eq(font.transliterate("Ціск"), "Ціск")
end)

run("cyrillic: each Cyrillic letter counts as one character of width", function()
    -- Before native glyphs, Щ counted as 4 ("SHCH"); now it is 1.
    assert_eq(font.text_width("Щ", 1), font.text_width("A", 1))
    assert_eq(font.text_width("Ясно", 1), font.text_width("ABCD", 1))
    assert_eq(font.text_width("Ясно", 2), font.text_width("ABCD", 2))
end)

run("cyrillic: Greek is still transliterated, not drawn as ?", function()
    assert_eq(font.transliterate("Καθαρός"), "KATHAROS")
    assert_true(font.has_glyph("Θ") == false, "Greek must have no glyph")
end)

run("cyrillic: uk/bg/mk/be screensavers render with no overflow, every WMO code", function()
    local render = require("render")
    local config = require("config")
    local i18n = require("i18n")
    local base = {
        temperature = -3.2, apparent_temperature = -7.1, humidity = 80,
        is_day = true, precipitation = 0.2, weather_code = 71,
        cloud_cover = 90, pressure = 1015.5, wind_speed = 18.4,
        wind_direction = 270, wind_gusts = 32.0, time = "2026-12-08T14:30",
        daily = {
            { date = "2026-12-08", weather_code = 71, temp_max = 0.5, temp_min = -5.0, precip_probability = 80 },
            { date = "2026-12-09", weather_code = 3, temp_max = 2.0, temp_min = -3.0, precip_probability = 10 },
            { date = "2026-12-10", weather_code = 0, temp_max = 4.0, temp_min = -1.0, precip_probability = 0 },
            { date = "2026-12-11", weather_code = 61, temp_max = 3.0, temp_min = -2.0, precip_probability = 60 },
            { date = "2026-12-12", weather_code = 1, temp_max = 5.0, temp_min = 0.0, precip_probability = 5 },
        },
    }
    for _, lang in ipairs({ "uk", "bg", "mk", "be" }) do
        for _, code in ipairs(i18n.CODES) do
            local w = {}
            for k, v in pairs(base) do w[k] = v end
            w.weather_code = code
            local cfg = config.from_user({ language = lang,
                screen_width = 1072, screen_height = 1448 })
            local out = render.render(w, cfg)
            assert_eq(#out.layout.overflow, 0,
                lang .. " code " .. code .. " overflow: " ..
                table.concat(out.layout.overflow, "; "))
        end
    end
end)
