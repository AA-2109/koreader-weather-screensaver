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
            { date = "2026-12-11", weather_code = 2, temp_max = 3.0, temp_min = -2.0, precip_probability = 20 },
            { date = "2026-12-12", weather_code = 61, temp_max = 5.0, temp_min = 0.0, precip_probability = 60 },
        },
    }
end

local function kinds(layout)
    local out = {}
    for _, el in ipairs(layout.elements) do out[el.kind] = (out[el.kind] or 0) + 1 end
    return out
end

run("design: config accepts all three designs, rejects others", function()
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

run("design: all layouts render without overflow at Paperwhite size", function()
    for _, d in ipairs(config.DESIGNS) do
        local cfg = config.from_user({ design = d,
            screen_width = 1072, screen_height = 1448 })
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

run("design: all layouts render without overflow at 320x240", function()
    for _, d in ipairs(config.DESIGNS) do
        local cfg = config.from_user({ design = d, screen_width = 320, screen_height = 240 })
        local layout = render.layout(sample_weather(), cfg)
        assert_eq(#layout.overflow, 0, "overflow in design " .. d .. " at 320x240: "
            .. table.concat(layout.overflow, " | "))
    end
end)

run("design: all three layouts fit real device sizes, strip stays visible", function()
    -- Real readers (portrait, native px): Kindle basic 600x800, Kindle
    -- Paperwhite 2/3 & Kobo Aura 758x1024, Paperwhite 4 / Clara HD
    -- 1072x1448, Kindle Scribe / Kobo Libra 2 1264x1680, Kobo Elipsa
    -- 1404x1872. "Fit" means: no overflow, every element inside the
    -- canvas, and the classic 3-day strip fully on screen (it used to
    -- fall below the fold on small screens, when gaps were fixed pixels).
    local sizes = { { 600, 800 }, { 758, 1024 }, { 1072, 1448 },
                    { 1264, 1680 }, { 1404, 1872 } }
    for _, size in ipairs(sizes) do
        local label = size[1] .. "x" .. size[2]
        for _, d in ipairs(config.DESIGNS) do
            local cfg = config.from_user({ design = d,
                screen_width = size[1], screen_height = size[2] })
            local layout = render.layout(sample_weather(), cfg)
            assert_eq(#layout.overflow, 0, "overflow in " .. d .. " at " .. label
                .. ": " .. table.concat(layout.overflow, " | "))
            for _, el in ipairs(layout.elements) do
                local x1, y1, x2, y2
                if el.kind == "icon" or el.kind == "day_icon" then
                    local half = math.floor(el.size / 2)
                    x1, y1, x2, y2 = el.cx - half, el.cy - half,
                                     el.cx + half, el.cy + half
                elseif el.kind == "divider" then
                    x1, y1, x2, y2 = el.x1, el.y, el.x2, el.y + 2
                else
                    x1, y1, x2, y2 = el.x, el.y,
                                     el.x + el.width, el.y + el.scale * 7
                end
                assert_true(x1 >= 0 and y1 >= 0 and x2 <= size[1] and y2 <= size[2],
                    el.kind .. " outside canvas in " .. d .. " at " .. label
                    .. " (" .. x1 .. "," .. y1 .. " - " .. x2 .. "," .. y2 .. ")")
            end
            if d == "classic" then
                local strip_bottom = 0
                for _, el in ipairs(layout.elements) do
                    if el.kind == "day_precip" then
                        strip_bottom = math.max(strip_bottom, el.y + el.scale * 7)
                    end
                end
                assert_true(strip_bottom > 0, "classic has no forecast strip at " .. label)
                assert_true(strip_bottom <= size[2],
                    "classic forecast strip below fold at " .. label
                    .. " (bottom " .. strip_bottom .. " of " .. size[2] .. ")")
            end
            local out = render.render(sample_weather(), cfg)
            assert_eq(out.width, size[1])
            assert_eq(out.height, size[2])
        end
    end
end)

run("design: layout scales grow with screen size", function()
    -- The layout unit scales font scales with the smaller screen side:
    -- the classic temperature must be bigger on an Elipsa than on a
    -- 600x800 Kindle, and the same design at 1072x1448 is unchanged.
    local function temp_at(w, h)
        local layout = render.layout(sample_weather(),
            config.from_user({ design = "classic",
                screen_width = w, screen_height = h }))
        for _, el in ipairs(layout.elements) do
            if el.kind == "temp" then return el.scale end
        end
        return 0
    end
    assert_true(temp_at(600, 800) < temp_at(1072, 1448),
        "temp scale must grow from 600x800 to 1072x1448")
    assert_true(temp_at(1072, 1448) < temp_at(1404, 1872),
        "temp scale must grow from 1072x1448 to 1404x1872")
    assert_eq(temp_at(1072, 1448), 12, "classic temp scale at 1072x1448 must stay 12")
    assert_eq(render.unit(config.from_user(
        { screen_width = 1072, screen_height = 1448 })), 1)
end)

run("design: layouts differ in structure", function()
    local classic = kinds(render.layout(sample_weather(), config.from_user({ design = "classic", screen_width = 1072, screen_height = 1448 })))
    local minimal = kinds(render.layout(sample_weather(), config.from_user({ design = "minimal", screen_width = 1072, screen_height = 1448 })))
    local forecast = kinds(render.layout(sample_weather(), config.from_user({ design = "forecast", screen_width = 1072, screen_height = 1448 })))
    -- Minimal has no detail rows and no daily strip.
    assert_nil(minimal.detail_label)
    assert_nil(minimal.day_date)
    assert_true((classic.detail_label or 0) > 0, "classic must have detail rows")
    assert_true((classic.day_date or 0) == 3, "classic must have 3 forecast days")
    -- Forecast shows the next 4 days in the grid (today is the big hero).
    assert_true((forecast.day_date or 0) == 4, "forecast must have 4 grid days")
    assert_nil(forecast.detail_label, "forecast must have no detail rows")
    local grid_days = {}
    for _, el in ipairs(render.layout(sample_weather(), config.from_user({ design = "forecast", screen_width = 1072, screen_height = 1448 })).elements) do
        if el.kind == "day_date" then grid_days[#grid_days + 1] = el.text end
    end
    assert_eq(#grid_days, 4, "forecast grid must list 4 days")
    assert_eq(grid_days[1], "09.12", "forecast grid must start with tomorrow, got " .. tostring(grid_days[1]))
    assert_eq(grid_days[4], "12.12", "forecast grid must end 4 days out, got " .. tostring(grid_days[4]))
    -- Minimal temperature is the biggest of the three.
    local function temp_scale(layout)
        for _, el in ipairs(layout.elements) do
            if el.kind == "temp" then return el.scale end
        end
        return 0
    end
    local ms = temp_scale(render.layout(sample_weather(), config.from_user({ design = "minimal", screen_width = 1072, screen_height = 1448 })))
    local cs = temp_scale(render.layout(sample_weather(), config.from_user({ design = "classic", screen_width = 1072, screen_height = 1448 })))
    assert_true(ms > cs, "minimal temp scale " .. ms .. " must exceed classic " .. cs)
end)

run("design: forecast fills the screen", function()
    -- Regression: the old forecast packed everything into the top
    -- half and left the bottom ~40% empty. The lowest content
    -- element (ignoring the footer credit) must end in the bottom
    -- quarter of the screen, and the grid icons must be big.
    local cfg = config.from_user({ design = "forecast",
        screen_width = 1072, screen_height = 1448 })
    local layout = render.layout(sample_weather(), cfg)
    local bottom = 0
    local grid_icon = 0
    for _, el in ipairs(layout.elements) do
        if el.kind ~= "footer" then
            local y2
            if el.kind == "icon" or el.kind == "day_icon" then
                y2 = el.cy + math.floor(el.size / 2)
            elseif el.kind == "divider" then
                y2 = el.y + 2
            else
                y2 = el.y + el.scale * 7
            end
            bottom = math.max(bottom, y2)
        end
        if el.kind == "day_icon" then grid_icon = math.max(grid_icon, el.size) end
    end
    assert_true(bottom >= 1448 * 0.8,
        "forecast content ends at " .. bottom .. ", screen is 1448 tall")
    assert_true(grid_icon >= 140, "forecast grid icons too small: " .. grid_icon)
end)

run("design: forecast grid cells do not touch", function()
    -- Regression: with 4 columns the "2°C / -3°C" temp strings ran
    -- the full cell width and touched the neighbour's string, and
    -- the sun's top ray touched the date above it. Every cell's text
    -- must keep a gap to the next cell, and every icon must clear
    -- the date above it.
    local cfg = config.from_user({ design = "forecast",
        screen_width = 1072, screen_height = 1448 })
    local els = render.layout(sample_weather(), cfg).elements
    local temps, dates, icons = {}, {}, {}
    for _, el in ipairs(els) do
        if el.kind == "day_temps" then temps[#temps + 1] = el end
        if el.kind == "day_date" then dates[#dates + 1] = el end
        if el.kind == "day_icon" then icons[#icons + 1] = el end
    end
    table.sort(temps, function(a, b) return a.x < b.x end)
    for i = 1, #temps - 1 do
        local gap = temps[i + 1].x - (temps[i].x + temps[i].width)
        assert_true(gap >= 8, "forecast temp cells touch: gap " .. gap)
    end
    table.sort(dates, function(a, b) return a.x < b.x end)
    table.sort(icons, function(a, b) return a.cx < b.cx end)
    for i = 1, #dates do
        local date_bottom = dates[i].y + dates[i].scale * 7
        local icon_top = icons[i].cy - math.floor(icons[i].size / 2)
        assert_true(icon_top - date_bottom >= 8,
            "forecast icon touches date above it: gap " .. (icon_top - date_bottom))
    end
end)

run("design: no overflow in any design, any language, any WMO code", function()
    for _, d in ipairs(config.DESIGNS) do
        for _, l in ipairs(i18n.LANGUAGES) do
            local cfg = config.from_user({ design = d, language = l.code,
                screen_width = 1072, screen_height = 1448 })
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
