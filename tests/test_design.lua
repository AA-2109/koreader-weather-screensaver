local config = require("config")
local i18n = require("i18n")
local render = require("render")

local function sample_weather()
    return {
        temperature = -3.2, apparent_temperature = -7.1, humidity = 80,
        is_day = true, precipitation = 0.2, weather_code = 71,
        cloud_cover = 90, pressure = 1015.5, wind_speed = 18.4,
        wind_direction = 270, wind_gusts = 32.0, time = "2026-12-08T14:30",
        daily = {
            { date = "2026-12-08", weather_code = 71, temp_max = 0.5, temp_min = -5.0, precip_probability = 80 },
            { date = "2026-12-09", weather_code = 3, temp_max = 2.0, temp_min = -3.0, precip_probability = 10 },
            { date = "2026-12-10", weather_code = 0, temp_max = 4.0, temp_min = -1.0, precip_probability = 0 },
        },
    }
end

local function kinds(layout)
    local out = {}
    for _, el in ipairs(layout.elements) do out[el.kind] = (out[el.kind] or 0) + 1 end
    return out
end

run("design: config accepts all four designs, rejects others", function()
    for _, d in ipairs(config.DESIGNS) do
        local cfg, errs = config.from_user({ design = d })
        assert_not_nil(cfg, "design " .. d .. " rejected: "
            .. table.concat(errs or {}, "; "))
    end
    assert_eq(config.defaults().design, "classic")
    assert_nil(config.from_user({ design = "dark" }))
    assert_nil(config.from_user({ design = "" }))
    local cfg = config.from_user({ design = "MINIMAL" })
    assert_not_nil(cfg)
    assert_eq(cfg.design, "minimal")
end)

run("design: every design name is translated in every language", function()
    for _, l in ipairs(i18n.LANGUAGES) do
        for _, d in ipairs(config.DESIGNS) do
            local name = i18n.t(l.code, "design_" .. d)
            assert_true(name ~= nil and name ~= "",
                l.code .. " missing design name " .. d)
            assert_true(name ~= "design_" .. d,
                l.code .. " fell back to key for " .. d)
        end
        assert_true(i18n.t(l.code, "design_menu") ~= "", l.code .. " missing design_menu")
    end
end)

run("design: all four layouts render without overflow at Paperwhite size", function()
    for _, d in ipairs(config.DESIGNS) do
        local cfg = config.from_user({ design = d })
        local layout = render.layout(sample_weather(), cfg)
        assert_eq(layout.width, 1072)
        assert_eq(layout.height, 1448)
        assert_eq(#layout.overflow, 0, "overflow in design " .. d .. ": "
            .. table.concat(layout.overflow, " | "))
        local out = render.render(sample_weather(), cfg)
        assert_not_nil(out.png)
        assert_true(#out.png > 1000, "PNG too small for design " .. d)
    end
end)

run("design: all four layouts render without overflow at 320x240", function()
    for _, d in ipairs(config.DESIGNS) do
        local cfg = config.from_user({ design = d, screen_width = 320, screen_height = 240 })
        local layout = render.layout(sample_weather(), cfg)
        assert_eq(#layout.overflow, 0, "overflow in design " .. d .. " at 320x240: "
            .. table.concat(layout.overflow, " | "))
    end
end)

run("design: layouts differ in structure", function()
    local classic = kinds(render.layout(sample_weather(), config.from_user({ design = "classic" })))
    local minimal = kinds(render.layout(sample_weather(), config.from_user({ design = "minimal" })))
    local forecast = kinds(render.layout(sample_weather(), config.from_user({ design = "forecast" })))
    local compact = kinds(render.layout(sample_weather(), config.from_user({ design = "compact" })))
    -- Minimal has no detail rows and no daily strip.
    assert_nil(minimal.detail_label)
    assert_nil(minimal.day_date)
    assert_true((classic.detail_label or 0) > 0, "classic must have detail rows")
    assert_true((classic.day_date or 0) == 3, "classic must have 3 forecast days")
    -- Forecast and compact keep the strip and the details.
    assert_true((forecast.day_date or 0) == 3, "forecast must have 3 forecast days")
    assert_true((compact.day_date or 0) == 3, "compact must have 3 forecast days")
    assert_true((forecast.detail_label or 0) > 0, "forecast must have detail rows")
    -- Minimal temperature is the biggest of the four.
    local function temp_scale(layout)
        for _, el in ipairs(layout.elements) do
            if el.kind == "temp" then return el.scale end
        end
        return 0
    end
    local ms = temp_scale(render.layout(sample_weather(), config.from_user({ design = "minimal" })))
    local cs = temp_scale(render.layout(sample_weather(), config.from_user({ design = "classic" })))
    assert_true(ms > cs, "minimal temp scale " .. ms .. " must exceed classic " .. cs)
end)

run("design: no overflow in any design, any language, any WMO code", function()
    for _, d in ipairs(config.DESIGNS) do
        for _, l in ipairs(i18n.LANGUAGES) do
            local cfg = config.from_user({ design = d, language = l.code })
            for _, code in ipairs(i18n.CODES) do
                local w = sample_weather()
                w.weather_code = code
                w.daily[1].weather_code = code
                local layout = render.layout(w, cfg)
                assert_eq(#layout.overflow, 0,
                    "overflow in " .. d .. "/" .. l.code .. " code " .. code .. ": "
                    .. table.concat(layout.overflow, " | "))
            end
        end
    end
end)
