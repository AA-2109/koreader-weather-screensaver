-- End-to-end tests: the whole update pipeline with real components.
--
-- test_generate.lua stubs the writer and only checks that *something*
-- was written; test_output.lua writes dummy bytes. Here the canned
-- Open-Meteo JSON goes through the real chain — json_min decode,
-- weather.parse_response, render.render, output.write_png_atomic to a
-- real temp directory — and the file is read back from disk and
-- verified (PNG signature, IHDR size, byte-identical to the in-process
-- render). Device-only parts (KOReader menu, the real network stack,
-- the e-ink display) are covered by the emulator runs, not here.
local generate = require("generate")
local config = require("config")
local render = require("render")
local weather = require("weather")
local output = require("output")

local TMPDIR = "/tmp/kws_test_e2e"

-- A realistic Open-Meteo response: current conditions in Warsaw plus
-- 5 daily days, exactly what the plugin asks for (forecast_days=5).
local FULL_JSON = [[{"current":{"time":"2026-12-08T14:30","interval":15,"temperature_2m":-3.2,"apparent_temperature":-7.1,"is_day":1,"precipitation":0.2,"weather_code":71,"cloud_cover":90,"pressure_msl":1015.5,"wind_speed_10m":18.4,"wind_direction_10m":270,"wind_gusts_10m":32.0,"relative_humidity_2m":80},"daily":{"time":["2026-12-08","2026-12-09","2026-12-10","2026-12-11","2026-12-12"],"weather_code":[71,3,0,2,61],"temperature_2m_max":[0.5,2.0,4.0,3.0,5.0],"temperature_2m_min":[-5.0,-3.0,-1.0,-2.0,0.0],"precipitation_probability_max":[80,10,0,20,60]}}]]

-- Same shape, different weather: a sunny day, so a second good update
-- must produce a different file.
local SUNNY_JSON = [[{"current":{"time":"2026-12-08T14:30","interval":15,"temperature_2m":24.5,"apparent_temperature":25.0,"is_day":1,"precipitation":0.0,"weather_code":0,"cloud_cover":5,"pressure_msl":1020.0,"wind_speed_10m":8.0,"wind_direction_10m":90,"wind_gusts_10m":12.0,"relative_humidity_2m":40},"daily":{"time":["2026-12-08","2026-12-09","2026-12-10"],"weather_code":[0,1,2],"temperature_2m_max":[25.0,24.0,22.0],"temperature_2m_min":[14.0,13.0,12.0],"precipitation_probability_max":[0,0,10]}}]]

local function setup()
    os.execute("rm -rf " .. TMPDIR .. " && mkdir -p " .. TMPDIR)
end

local function read_file(path)
    local f = io.open(path, "rb")
    if not f then return nil end
    local data = f:read("*a")
    f:close()
    return data
end

local function cfg_for(design, w, h, subdir)
    return config.from_user({
        latitude = 52.23, longitude = 21.01, timezone = "Europe/Warsaw",
        language = "pl", temperature_unit = "celsius",
        design = design, screen_width = w, screen_height = h,
        output_path = TMPDIR .. "/" .. (subdir or "") .. "weather.png",
    })
end

--- PNG width/height from the IHDR chunk (bytes 17-24, big-endian).
local function png_dimensions(data)
    assert_eq(string.sub(data, 1, 8),
              string.char(137, 80, 78, 71, 13, 10, 26, 10),
              "not a PNG file")
    assert_eq(string.sub(data, 13, 16), "IHDR", "first chunk is not IHDR")
    local function u32(off)
        local b1, b2, b3, b4 = string.byte(data, off, off + 3)
        return b1 * 16777216 + b2 * 65536 + b3 * 256 + b4
    end
    return u32(17), u32(21)
end

local function fetch_ok(body)
    return function(url)
        assert_contains(url, "api.open-meteo.com")
        assert_contains(url, "forecast_days=5")
        return body, 200, nil
    end
end

run("e2e: full update writes a valid PNG with the configured size", function()
    setup()
    local cfg = cfg_for("classic", 1072, 1448)
    local ok, info = generate.update(cfg, fetch_ok(FULL_JSON),
                                     output.write_png_atomic)
    assert_true(ok, tostring(info))
    assert_eq(info.path, TMPDIR .. "/weather.png")
    assert_eq(info.temperature, "-3°C")
    assert_eq(info.condition, "Lekkie opady śniegu")
    local bytes = read_file(cfg.output_path)
    assert_not_nil(bytes, "PNG file was not written")
    assert_true(#bytes > 10000, "PNG suspiciously small: " .. #bytes .. " bytes")
    local w, h = png_dimensions(bytes)
    assert_eq(w, 1072, "PNG width")
    assert_eq(h, 1448, "PNG height")
    -- The file on disk is exactly what the renderer produced.
    local parsed = weather.parse_response(generate.decode_json(FULL_JSON))
    assert_eq(bytes, render.render(parsed, cfg).png,
              "disk bytes differ from the in-process render")
    assert_nil(read_file(cfg.output_path .. ".tmp"), "temp file left behind")
end)

run("e2e: all 3 designs x 2 sizes produce correct PNGs", function()
    setup()
    for _, design in ipairs({ "classic", "minimal", "forecast" }) do
        for _, size in ipairs({ { 1072, 1448 }, { 600, 800 } }) do
            local cfg = cfg_for(design, size[1], size[2], design .. "-")
            local ok, info = generate.update(cfg, fetch_ok(FULL_JSON),
                                             output.write_png_atomic)
            assert_true(ok, design .. " " .. size[1] .. "x" .. size[2]
                        .. ": " .. tostring(info))
            local bytes = read_file(cfg.output_path)
            assert_not_nil(bytes, "no PNG for " .. design)
            local w, h = png_dimensions(bytes)
            assert_eq(w, size[1], design .. " PNG width")
            assert_eq(h, size[2], design .. " PNG height")
            assert_nil(read_file(cfg.output_path .. ".tmp"),
                       design .. " left a temp file")
        end
    end
end)

run("e2e: failed updates preserve the last good image on disk", function()
    setup()
    local cfg = cfg_for("classic", 1072, 1448)
    local ok, info = generate.update(cfg, fetch_ok(FULL_JSON),
                                     output.write_png_atomic)
    assert_true(ok, tostring(info))
    local good = read_file(cfg.output_path)
    assert_not_nil(good)

    -- HTTP 500, malformed JSON and a network error must all leave the
    -- file byte-identical: the reader keeps showing the last good image.
    local bad_cases = {
        { "HTTP 500", function() return nil, 500, nil end },
        { "malformed JSON", function() return "{not json", 200, nil end },
        { "network error", function() return nil, nil, "timeout" end },
        { "Open-Meteo error field",
          function() return [[{"error":true,"reason":"bad latitude"}]], 200, nil end },
    }
    for _, case in ipairs(bad_cases) do
        local ok2, err = generate.update(cfg, case[2],
                                         output.write_png_atomic)
        assert_true(not ok2, case[1] .. " should fail")
        assert_not_nil(err, case[1] .. " should report an error")
        assert_eq(read_file(cfg.output_path), good,
                  case[1] .. " changed the file on disk")
    end

    -- Recovery: a good update after the failures replaces the image.
    local ok3, info3 = generate.update(cfg, fetch_ok(SUNNY_JSON),
                                       output.write_png_atomic)
    assert_true(ok3, tostring(info3))
    assert_eq(info3.temperature, "25°C")
    local sunny = read_file(cfg.output_path)
    assert_true(sunny ~= good, "sunny update wrote the same bytes")
    local w, h = png_dimensions(sunny)
    assert_eq(w, 1072)
    assert_eq(h, 1448)
end)

run("e2e: update creates a missing nested screensaver folder", function()
    setup()
    -- A fresh KOReader install has no screensaver/ folder yet.
    local cfg = cfg_for("minimal", 600, 800, "screensaver/nested/")
    local ok, info = generate.update(cfg, fetch_ok(FULL_JSON),
                                     output.write_png_atomic)
    assert_true(ok, tostring(info))
    local bytes = read_file(cfg.output_path)
    assert_not_nil(bytes, "PNG not written to the new folder")
    local w, h = png_dimensions(bytes)
    assert_eq(w, 600)
    assert_eq(h, 800)
end)
