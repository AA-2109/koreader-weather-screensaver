local weather = require("weather")
local config = require("config")
local json_min = require("json_min")

local VALID_JSON = [[{
  "latitude": 52.23, "longitude": 21.01, "timezone": "Europe/Warsaw",
  "current": {
    "time": "2026-12-08T14:30", "temperature_2m": -3.2,
    "relative_humidity_2m": 80, "apparent_temperature": -7.1,
    "is_day": 1, "precipitation": 0.2, "weather_code": 71,
    "cloud_cover": 90, "pressure_msl": 1015.5,
    "wind_speed_10m": 18.4, "wind_direction_10m": 270, "wind_gusts_10m": 32.0
  },
  "daily": {
    "time": ["2026-12-08", "2026-12-09", "2026-12-10"],
    "weather_code": [71, 3, 0],
    "temperature_2m_max": [0.5, 2.0, 4.0],
    "temperature_2m_min": [-5.0, -3.0, -1.0],
    "precipitation_probability_max": [80, 10, 0]
  }
}]]

run("weather: URL contains Warsaw coords, units and all variables", function()
    local cfg = config.defaults()
    local url = weather.build_url(cfg)
    assert_contains(url, "https://api.open-meteo.com/v1/forecast?")
    assert_contains(url, "latitude=52.23")
    assert_contains(url, "longitude=21.01")
    assert_contains(url, "timezone=Europe%2FWarsaw")
    assert_contains(url, "temperature_unit=celsius")
    assert_contains(url, "wind_speed_unit=kmh")
    assert_contains(url, "current=temperature_2m")
    assert_contains(url, "weather_code")
    assert_contains(url, "daily=")
    assert_contains(url, "forecast_days=3")
end)

run("weather: URL honours fahrenheit / mph overrides", function()
    local cfg = config.from_user({ temperature_unit = "fahrenheit", wind_speed_unit = "mph" })
    local url = weather.build_url(cfg)
    assert_contains(url, "temperature_unit=fahrenheit")
    assert_contains(url, "wind_speed_unit=mph")
end)

run("weather: parse valid response incl. daily", function()
    local data = json_min.decode(VALID_JSON)
    local w, err = weather.parse_response(data)
    assert_nil(err)
    assert_eq(w.temperature, -3.2)
    assert_eq(w.weather_code, 71)
    assert_eq(w.humidity, 80)
    assert_eq(w.apparent_temperature, -7.1)
    assert_eq(w.is_day, true)
    assert_eq(w.wind_direction, 270)
    assert_eq(#w.daily, 3)
    assert_eq(w.daily[1].date, "2026-12-08")
    assert_eq(w.daily[1].temp_max, 0.5)
    assert_eq(w.daily[3].weather_code, 0)
    assert_eq(w.daily[2].precip_probability, 10)
end)

run("weather: missing 'current' is an error", function()
    local w, err = weather.parse_response({ latitude = 52.23 })
    assert_nil(w)
    assert_contains(err, "current")
end)

run("weather: missing temperature or weather_code is an error", function()
    local _, e1 = weather.parse_response({ current = { weather_code = 0 } })
    assert_contains(e1, "temperature_2m")
    local _, e2 = weather.parse_response({ current = { temperature_2m = 5 } })
    assert_contains(e2, "weather_code")
    local w3, e3 = weather.parse_response("not a table")
    assert_nil(w3)
    assert_not_nil(e3)
end)

run("weather: missing optional fields still parse (partial response)", function()
    local w, err = weather.parse_response({
        current = { temperature_2m = 21.0, weather_code = 0 } })
    assert_nil(err)
    assert_eq(w.temperature, 21.0)
    assert_nil(w.humidity)
    assert_nil(w.daily)
    assert_nil(w.wind_speed)
end)

run("weather: missing daily is fine", function()
    local data = json_min.decode('{"current":{"temperature_2m":5,"weather_code":2}}')
    local w, err = weather.parse_response(data)
    assert_nil(err)
    assert_nil(w.daily)
end)

run("weather: API error object is an error", function()
    local w, err = weather.parse_response({ error = "out of range" })
    assert_nil(w)
    assert_contains(err, "Open-Meteo error")
end)

run("weather: format helpers", function()
    assert_eq(weather.format_time("2026-12-08T14:30"), "14:30")
    assert_eq(weather.format_time("2026-12-08T09:05"), "09:05")
    assert_eq(weather.format_day("2026-12-08"), "08.12")
    assert_eq(weather.format_temperature(-3.2, "celsius"), "-3°C")
    assert_eq(weather.format_temperature(21.6, "celsius"), "22°C")
    assert_eq(weather.format_temperature(70, "fahrenheit"), "70°F")
    assert_eq(weather.format_temperature(nil, "celsius"), "—")
    assert_eq(weather.format_wind_speed(18.4, "kmh"), "18 km/h")
    assert_eq(weather.format_wind_speed(5, "ms"), "5 m/s")
    assert_eq(weather.format_wind_speed(nil, "kmh"), "—")
    assert_eq(weather.wind_compass(0), "N")
    assert_eq(weather.wind_compass(90), "E")
    assert_eq(weather.wind_compass(270), "W")
    assert_eq(weather.wind_compass(45), "NE")
    assert_eq(weather.wind_compass(359), "N")
    assert_nil(weather.wind_compass(nil))
    assert_eq(weather.describe({ weather_code = 0 }, "pl"), "Bezchmurnie")
    assert_eq(weather.describe({}, "en"), "Unknown")
end)
