local render = require("render")
local config = require("config")
local font = require("font5x7")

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

-- Paperwhite 4 size, spelled out: defaults are now 0,0 (auto), which
-- only resolves to a real size through config.resolve_screen_size().
local function pw4_cfg()
    return config.from_user({ screen_width = 1072, screen_height = 1448 })
end

run("render: layout has no overflow at the default Paperwhite 4 size", function()
    local cfg = pw4_cfg()
    local layout = render.layout(sample_weather(), cfg)
    assert_eq(#layout.overflow, 0)
    assert_eq(layout.width, 1072)
    assert_eq(layout.height, 1448)
end)

run("render: layout has no overflow with the longest Polish descriptions", function()
    local cfg = pw4_cfg()
    for _, code in ipairs({ 48, 57, 67, 75, 82, 86, 99 }) do
        local w = sample_weather()
        w.weather_code = code
        w.temperature = -23.5
        local layout = render.layout(w, cfg)
        assert_eq(#layout.overflow, 0, "overflow for code " .. code)
    end
end)

run("render: layout fits a small screen by shrinking text scale", function()
    local cfg = config.from_user({ screen_width = 320, screen_height = 240 })
    local layout = render.layout(sample_weather(), cfg)
    assert_eq(#layout.overflow, 0)
    assert_eq(layout.width, 320)
end)

run("render: layout works with minimal weather (no daily, no optional fields)", function()
    local cfg = pw4_cfg()
    local layout = render.layout({ temperature_2m = nil, temperature = 5, weather_code = 0 }, cfg)
    assert_eq(#layout.overflow, 0)
end)

run("render: full render produces a valid PNG of the right size", function()
    local cfg = config.from_user({ screen_width = 320, screen_height = 240 })
    local out = render.render(sample_weather(), cfg)
    assert_eq(out.width, 320)
    assert_eq(out.height, 240)
    assert_eq(string.sub(out.png, 1, 8), string.char(137, 80, 78, 71, 13, 10, 26, 10))
    -- IHDR width/height (bytes 17-24, big-endian).
    local function u32(s, p)
        local a, b, c, d = string.byte(s, p, p + 3)
        return a * 16777216 + b * 65536 + c * 256 + d
    end
    assert_eq(u32(out.png, 17), 320)
    assert_eq(u32(out.png, 21), 240)
end)

run("render: canvas draws text and icons as dark pixels", function()
    local canvas = render.new_canvas(200, 100)
    assert_eq(canvas:get(10, 10), 255)
    font.draw(canvas, "A", 10, 10, 2, 0)
    local dark = 0
    for y = 10, 24 do
        for x = 10, 20 do
            if canvas:get(x, y) == 0 then dark = dark + 1 end
        end
    end
    assert_true(dark > 10, "glyph 'A' should draw dark pixels, got " .. dark)
    render.draw_icon(canvas, "sun", 150, 50, 40, 0)
    local dark2 = 0
    for y = 30, 70 do
        for x = 130, 170 do
            if canvas:get(x, y) == 0 then dark2 = dark2 + 1 end
        end
    end
    assert_true(dark2 > 20, "sun icon should draw dark pixels, got " .. dark2)
end)

run("render: every icon key draws without error", function()
    local canvas = render.new_canvas(400, 100)
    local icons = { "sun", "partly", "cloud", "fog", "drizzle", "rain", "snow", "storm", "unknown" }
    for i, icon in ipairs(icons) do
        render.draw_icon(canvas, icon, i * 40, 50, 30, 0)
    end
    assert_true(true) -- reaching here means no icon crashed
end)

run("render: sun rays are short and stay inside the icon box", function()
    -- Regression: the old rays reached r + half - gap from the centre,
    -- sticking out past the icon's own bounding box. Rays are now
    -- short stubs (length size/8) ending well inside the box.
    local canvas = render.new_canvas(400, 400)
    render.draw_icon(canvas, "sun", 200, 200, 200, 0)
    -- Ray tip is at r + gap + size/8 = 40 + 10 + 25 = 75 from centre.
    assert_eq(canvas:get(200 + 65, 200), 0, "sun ray should reach near its tip")
    -- Past the tip, up to the box edge (half = 100), the ray must be gone.
    assert_eq(canvas:get(200 + 90, 200), 255, "sun ray sticks out of the box")
end)

run("render: sun disc is smaller than half the icon box", function()
    -- The sun disc used to be size/4 in radius (half the box wide),
    -- which read as a heavy black ball next to the cloud. It is now
    -- size/5; the rays still reach near the box edge.
    local canvas = render.new_canvas(400, 400)
    render.draw_icon(canvas, "sun", 200, 200, 200, 0)
    -- A point at size/4 from the centre, between two rays (22.5 deg),
    -- is outside the new disc (radius 40) but was inside the old one
    -- (radius 50): it must be white now.
    local a = math.pi / 8
    local px = 200 + math.floor(50 * math.cos(a))
    local py = 200 - math.floor(50 * math.sin(a))
    assert_eq(canvas:get(px, py), 255, "sun disc reaches too far")
    -- A point well inside the disc must still be dark.
    assert_eq(canvas:get(200 + 30, 200), 0, "sun disc should be dark")
end)

run("render: drizzle and rain draw different icons", function()
    -- Regression: drizzle and rain used to share one branch and draw
    -- identical slanted lines. Drizzle is short vertical dashes, rain
    -- is long slanted lines, so the canvases must differ.
    local function draw(icon)
        local canvas = render.new_canvas(400, 400)
        render.draw_icon(canvas, icon, 200, 200, 190, 0)
        return canvas
    end
    local d, r = draw("drizzle"), draw("rain")
    local diff, dark_d, dark_r = 0, 0, 0
    for y = 200, 380 do
        for x = 100, 300 do
            local a, b = d:get(x, y) == 0, r:get(x, y) == 0
            if a then dark_d = dark_d + 1 end
            if b then dark_r = dark_r + 1 end
            if a ~= b then diff = diff + 1 end
        end
    end
    assert_true(diff > 50, "drizzle and rain canvases barely differ: " .. diff .. " px")
    assert_true(dark_r > dark_d, "rain lines must be longer than drizzle dashes")
end)

run("render: snow dots and storm bolt scale with size", function()
    -- Regression: snow dots had a fixed radius of 4 px and the storm
    -- bolt fixed offsets, so at 365 px they were nearly invisible.
    -- Both must grow with the icon size.
    local function extent(icon, size)
        local canvas = render.new_canvas(600, 600)
        render.draw_icon(canvas, icon, 300, 300, size, 0)
        local lo, hi = nil, nil
        for y = 300 + math.floor(size / 8), 300 + math.floor(size / 2) do
            for x = 300 - math.floor(size / 2), 300 + math.floor(size / 2) do
                if canvas:get(x, y) == 0 then
                    if not lo or y < lo then lo = y end
                    if not hi or y > hi then hi = y end
                end
            end
        end
        if not lo then return 0 end
        return hi - lo + 1
    end
    local snow_small, snow_big = extent("snow", 64), extent("snow", 256)
    assert_true(snow_big > 2 * snow_small,
        "snow dots do not scale: extent " .. snow_small .. " at 64, " .. snow_big .. " at 256")
    local storm_small, storm_big = extent("storm", 64), extent("storm", 256)
    assert_true(storm_big > 2 * storm_small,
        "storm bolt does not scale: extent " .. storm_small .. " at 64, " .. storm_big .. " at 256")
end)

run("render: font handles Polish letters and the degree sign", function()
    assert_true(font.text_width("Zaśźółć ęń °C", 2) > 0)
    local canvas = render.new_canvas(400, 40)
    font.draw(canvas, "Śnieg -3°C", 10, 10, 2, 0)
    local dark = 0
    for y = 10, 24 do
        for x = 10, 200 do
            if canvas:get(x, y) == 0 then dark = dark + 1 end
        end
    end
    assert_true(dark > 20, "Polish text should draw dark pixels")
end)

run("render: degree sign is a small ring, not a diamond", function()
    local canvas = render.new_canvas(20, 20)
    font.draw(canvas, "°", 1, 1, 1, 0)
    -- Ring pattern (3 wide, 3 tall, hollow centre):
    --   .###.
    --   .#.#.
    --   .###.
    -- (the old glyph was a 5x4 ring: ".###."/"#...#"/"#...#"/".###.",
    -- as wide as a digit and too big next to the temperature;
    -- before that, a diamond: "..#.."/".#.#."/"#...#"/".#.#."/"..#..")
    local function on(x, y) return canvas:get(x, y) == 0 end
    assert_true(on(2, 1) and on(3, 1) and on(4, 1), "top row of ° should be ###")
    assert_true(on(2, 2) and on(4, 2),
        "sides of ° should be # (a diamond has a gap here)")
    assert_true(on(2, 3) and on(3, 3) and on(4, 3), "bottom row of ° should be ###")
    assert_true(not on(3, 2), "centre of ° should be hollow")
    assert_true(not on(1, 1) and not on(5, 1) and not on(1, 3) and not on(5, 3),
        "corners of ° should be empty")
    -- Rows 4-7 are empty: the glyph sits at the top of its cell.
    local dark = 0
    for y = 1, 7 do
        for x = 1, 5 do if on(x, y) then dark = dark + 1 end end
    end
    assert_eq(dark, 8, "° ring should have exactly 8 dark pixels (was 10)")

    -- The same ring shows up inside a real temperature string.
    local c2 = render.new_canvas(200, 40)
    font.draw(c2, "-3°C", 10, 10, 2, 0)
    -- '°' is the 3rd char: x = 10 + 2 chars * (5+1)*2 = 34.
    assert_true(c2:get(36, 10) == 0, "° top row should be dark in -3°C")
    assert_true(c2:get(38, 12) == 255, "° centre should be hollow in -3°C")
end)

run("render: Open-Meteo credit never overlaps the daily forecast", function()
    local function elem_bbox(el)
        if el.kind == "day_icon" then
            local half = math.floor(el.size / 2)
            return { x1 = el.cx - half, y1 = el.cy - half,
                     x2 = el.cx + half, y2 = el.cy + half }
        end
        return { x1 = el.x, y1 = el.y,
                 x2 = el.x + el.width, y2 = el.y + el.scale * 7 }
    end
    local function intersects(a, b)
        return a.x1 < b.x2 and b.x1 < a.x2 and a.y1 < b.y2 and b.y1 < a.y2
    end
    local day_kinds = { day_date = true, day_icon = true,
                        day_temps = true, day_precip = true }
    local sizes = {
        pw4_cfg(), -- 1072x1448
        config.from_user({ screen_width = 320, screen_height = 240 }),
    }
    for _, cfg in ipairs(sizes) do
        local layout = render.layout(sample_weather(), cfg)
        local label = layout.width .. "x" .. layout.height
        local footer, days = nil, {}
        for _, el in ipairs(layout.elements) do
            if el.kind == "footer" then footer = el
            elseif day_kinds[el.kind] then days[#days + 1] = el end
        end
        assert_not_nil(footer, "footer missing at " .. label)
        assert_true(#days > 0, "no forecast-day elements at " .. label)
        local fb = elem_bbox(footer)
        -- Footer stays inside the canvas, above the 6 px bottom frame.
        assert_true(fb.y2 <= layout.height - 6,
            "footer touches the bottom frame at " .. label)
        for _, d in ipairs(days) do
            assert_true(not intersects(fb, elem_bbox(d)),
                "footer overlaps " .. d.kind .. " at " .. label)
        end
    end
end)

run("render: canvas set() ignores out-of-bounds pixels", function()
    local canvas = render.new_canvas(10, 10)
    canvas:set(0, 0, 0)
    canvas:set(11, 11, 0)
    canvas:set(-5, 5, 0)
    assert_eq(canvas:get(1, 1), 255)
    assert_nil(canvas:get(0, 0))
end)
