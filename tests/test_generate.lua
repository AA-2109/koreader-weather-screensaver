local generate = require("generate")
local config = require("config")
local json_min = require("json_min")

local VALID_JSON = [[{"current":{"time":"2026-12-08T14:30","temperature_2m":2.5,"weather_code":2,"relative_humidity_2m":60,"wind_speed_10m":10},"daily":{"time":["2026-12-08"],"weather_code":[2],"temperature_2m_max":[4],"temperature_2m_min":[0],"precipitation_probability_max":[5]}}]]

local function small_cfg()
    return config.from_user({ screen_width = 320, screen_height = 240,
                              output_path = "/tmp/kws_test_generate/weather.png" })
end

local function fake_writer(store)
    return function(path, data)
        store.writes = store.writes or {}
        store.writes[#store.writes + 1] = { path = path, data = data }
        return true
    end
end

run("generate: happy path fetches, renders and writes a PNG", function()
    local store = {}
    local ok, info = generate.update(small_cfg(),
        function(url)
            assert_contains(url, "api.open-meteo.com")
            return VALID_JSON, 200, nil
        end, fake_writer(store))
    assert_true(ok, tostring(info))
    assert_eq(#store.writes, 1)
    assert_eq(store.writes[1].path, "/tmp/kws_test_generate/weather.png")
    assert_eq(string.sub(store.writes[1].data, 1, 8),
              string.char(137, 80, 78, 71, 13, 10, 26, 10))
    assert_eq(info.temperature, "3°C")
end)

run("generate: network failure writes nothing", function()
    local store = {}
    local ok, err = generate.update(small_cfg(),
        function(url) return nil, nil, "no route to host" end,
        fake_writer(store))
    assert_true(not ok)
    assert_contains(err, "network error")
    assert_eq(#(store.writes or {}), 0)
end)

run("generate: HTTP 500 writes nothing", function()
    local store = {}
    local ok, err = generate.update(small_cfg(),
        function(url) return "server error", 500, nil end,
        fake_writer(store))
    assert_true(not ok)
    assert_contains(err, "500")
    assert_eq(#(store.writes or {}), 0)
end)

run("generate: malformed JSON writes nothing", function()
    local store = {}
    local ok, err = generate.update(small_cfg(),
        function(url) return "{not json", 200, nil end,
        fake_writer(store))
    assert_true(not ok)
    assert_contains(err, "JSON")
    assert_eq(#(store.writes or {}), 0)
end)

run("generate: missing fields in a 200 response writes nothing", function()
    local store = {}
    local ok, err = generate.update(small_cfg(),
        function(url) return '{"current":{}}', 200, nil end,
        fake_writer(store))
    assert_true(not ok)
    assert_contains(err, "temperature_2m")
    assert_eq(#(store.writes or {}), 0)
end)

run("generate: write failure is reported", function()
    local ok, err = generate.update(small_cfg(),
        function(url) return VALID_JSON, 200, nil end,
        function(path, data) return nil, "disk full" end)
    assert_true(not ok)
    assert_contains(err, "disk full")
end)

run("generate: decode_json defaults to the bundled decoder", function()
    local v, err = generate.decode_json('{"a":1}')
    assert_nil(err)
    assert_eq(v.a, 1)
    local v2, err2 = generate.decode_json('{bad')
    assert_nil(v2)
    assert_not_nil(err2)
    -- json_min is reachable directly too (used by the adapter fallback).
    assert_not_nil(json_min)
end)
