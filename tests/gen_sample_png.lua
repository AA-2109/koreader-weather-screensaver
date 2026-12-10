-- Generate sample PNGs for the Python cross-check (tests/test_png_python.py).
-- Usage: lua5.4 tests/gen_sample_png.lua <output-dir>
local script_dir = string.match(arg[0], "^(.*)/[^/]*$") or "tests"
package.path = script_dir .. "/../weather_screensaver.koplugin/?.lua;" .. package.path

local render = require("render")
local config = require("config")

local outdir = arg[1] or "/tmp/kws_sample"
os.execute("mkdir -p " .. outdir)

local w = {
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

local function write(path, data)
    local f = assert(io.open(path, "wb"))
    f:write(data)
    f:close()
end

local small = render.render(w, config.from_user({ screen_width = 320, screen_height = 240 }))
write(outdir .. "/small.png", small.png)

local full = render.render(w, config.from_user({ screen_width = 1072, screen_height = 1448 }))
write(outdir .. "/full.png", full.png)

print("wrote " .. outdir .. "/small.png (" .. #small.png .. " bytes)")
print("wrote " .. outdir .. "/full.png (" .. #full.png .. " bytes)")
