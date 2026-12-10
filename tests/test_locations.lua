local locations = require("locations")
local config = require("config")

run("locations: presets are valid configs and include Wrocław", function()
    assert_true(#locations.PRESETS >= 3)
    for _, p in ipairs(locations.PRESETS) do
        local cfg, errs = config.from_user(p)
        assert_not_nil(cfg, "preset " .. tostring(p.location_name) .. " must validate")
        assert_nil(errs)
    end
    local w = locations.preset("Wrocław")
    assert_not_nil(w)
    assert_eq(w.latitude, 51.11)
    assert_eq(w.longitude, 17.04)
    assert_eq(w.timezone, "Europe/Warsaw")
end)

run("locations: preset lookup is case-sensitive and returns a copy", function()
    assert_nil(locations.preset("wrocław"))
    assert_nil(locations.preset("Nowhere"))
    local a = locations.preset("Warszawa")
    local b = locations.preset("Warszawa")
    assert_eq(a.latitude, b.latitude)
    a.latitude = 0
    assert_eq(b.latitude, 52.23)
end)

run("locations: list returns all presets in order, as copies", function()
    local list = locations.list()
    assert_eq(#list, #locations.PRESETS)
    assert_eq(list[1].location_name, "Warszawa")
    assert_eq(list[2].location_name, "Wrocław")
    list[1].latitude = 0
    assert_eq(locations.PRESETS[1].latitude, 52.23)
end)

run("locations: parse accepts a valid custom location", function()
    local loc, errs = locations.parse("  Wrocław ", "51.11", "17.04", " Europe/Warsaw ")
    assert_not_nil(loc)
    assert_nil(errs)
    assert_eq(loc.location_name, "Wrocław")
    assert_eq(loc.latitude, 51.11)
    assert_eq(loc.longitude, 17.04)
    assert_eq(loc.timezone, "Europe/Warsaw")
end)

run("locations: parse rejects out-of-range coordinates", function()
    local loc1, e1 = locations.parse("X", "91", "17", "Europe/Warsaw")
    assert_nil(loc1)
    assert_not_nil(e1)
    local loc2, e2 = locations.parse("X", "51", "181", "Europe/Warsaw")
    assert_nil(loc2)
    assert_not_nil(e2)
end)

run("locations: parse rejects non-numeric coordinates and empty fields", function()
    local loc1, e1 = locations.parse("X", "fifty", "17", "Europe/Warsaw")
    assert_nil(loc1)
    assert_not_nil(e1)
    local loc2, e2 = locations.parse("", "51", "17", "Europe/Warsaw")
    assert_nil(loc2)
    assert_not_nil(e2)
    local loc3, e3 = locations.parse("X", "51", "17", "")
    assert_nil(loc3)
    assert_not_nil(e3)
end)

run("locations: apply changes only the location fields", function()
    local cfg = config.defaults()
    local updated, errs = locations.apply(cfg, locations.preset("Wrocław"))
    assert_not_nil(updated)
    assert_nil(errs)
    assert_eq(updated.location_name, "Wrocław")
    assert_eq(updated.latitude, 51.11)
    assert_eq(updated.longitude, 17.04)
    assert_eq(updated.timezone, "Europe/Warsaw")
    -- everything else is untouched
    assert_eq(updated.language, "pl")
    assert_eq(updated.temperature_unit, "celsius")
    assert_eq(updated.screen_width, 0) -- auto (defaults are 0,0 now)
    assert_eq(updated.output_path, "weather.png")
end)

run("locations: apply rejects an invalid location and keeps the old config", function()
    local cfg = config.defaults()
    local updated, errs = locations.apply(cfg, {
        location_name = "X", latitude = 200, longitude = 0, timezone = "Europe/Warsaw",
    })
    assert_nil(updated)
    assert_not_nil(errs)
    assert_eq(cfg.latitude, 52.23)
end)

run("locations: apply ignores extra fields like display", function()
    local cfg = config.defaults()
    local updated, errs = locations.apply(cfg, {
        location_name = "Wroclaw", latitude = 51.1, longitude = 17.03,
        timezone = "Europe/Warsaw", display = "Wroclaw, Lower Silesia, Poland",
        country = "Poland",
    })
    assert_not_nil(updated)
    assert_nil(errs)
    assert_eq(updated.location_name, "Wroclaw")
    assert_nil(updated.display)
    assert_nil(updated.country)
end)

run("locations: search_url builds a geocoding URL and rejects an empty query", function()
    assert_nil(locations.search_url(""))
    assert_nil(locations.search_url("   "))
    local url = locations.search_url("Wrocław")
    assert_contains(url, "geocoding-api.open-meteo.com/v1/search?name=")
    assert_contains(url, "count=6")
    assert_contains(url, "language=en")
    -- "ł" is percent-encoded, never sent raw
    assert_true(not string.find(url, "ł", 1, true))
    local url2 = locations.search_url("New York", 3)
    assert_contains(url2, "name=New%20York")
    assert_contains(url2, "count=3")
end)

run("locations: parse_search_results extracts cities with display names", function()
    local data = {
        results = {
            { name = "Wroclaw", latitude = 51.10286, longitude = 17.03006,
              timezone = "Europe/Warsaw", country = "Poland", admin1 = "Lower Silesia" },
            { name = "Wrocławki", latitude = 53.25189, longitude = 18.60434,
              timezone = "Europe/Warsaw", country = "Poland", admin1 = "Kujawsko-Pomorskie" },
        },
    }
    local list, errs = locations.parse_search_results(data)
    assert_not_nil(list)
    assert_nil(errs)
    assert_eq(#list, 2)
    assert_eq(list[1].location_name, "Wroclaw")
    assert_eq(list[1].latitude, 51.10286)
    assert_eq(list[1].timezone, "Europe/Warsaw")
    assert_eq(list[1].display, "Wroclaw, Lower Silesia, Poland")
    -- each result validates as a location
    local cfg, verrs = locations.apply(config.defaults(), list[2])
    assert_not_nil(cfg)
    assert_nil(verrs)
    assert_eq(cfg.location_name, "Wrocławki")
end)

run("locations: parse_search_results handles no matches and bad data", function()
    local empty, errs = locations.parse_search_results({ generationtime_ms = 0.14 })
    assert_not_nil(empty)
    assert_nil(errs)
    assert_eq(#empty, 0)
    local bad1, e1 = locations.parse_search_results(nil)
    assert_nil(bad1)
    assert_not_nil(e1)
    local bad2, e2 = locations.parse_search_results({ results = "nope" })
    assert_nil(bad2)
    assert_not_nil(e2)
    -- entries missing coordinates/timezone are skipped, not fatal
    local partial = locations.parse_search_results({
        results = {
            { name = "Broken" },
            { name = "Gdansk", latitude = 54.35, longitude = 18.65,
              timezone = "Europe/Warsaw", country = "Poland" },
        },
    })
    assert_eq(#partial, 1)
    assert_eq(partial[1].location_name, "Gdansk")
    assert_eq(partial[1].display, "Gdansk, Poland")
end)

run("locations: handle_search_response blames the network, not the JSON, on fetch failure", function()
    -- Regression: emulator run 4 showed "search response was not a
    -- JSON object" when the fetch itself failed (empty body, no 200),
    -- because the code decoded before checking the transport result.
    local function fake_decode(body) return { results = {} } end
    local r1, e1 = locations.handle_search_response(nil, nil, "Broken pipe", fake_decode)
    assert_nil(r1)
    assert_contains(table.concat(e1, "; "), "Broken pipe")
    local r2, e2 = locations.handle_search_response("", 500, "HTTP 500", fake_decode)
    assert_nil(r2)
    assert_contains(table.concat(e2, "; "), "500")
    -- a 200 with a good body still parses
    local r3, e3 = locations.handle_search_response(
        "{}", 200, nil,
        function(_) return { results = {
            { name = "Gdynia", latitude = 54.52, longitude = 18.55,
              timezone = "Europe/Warsaw", country = "Poland" },
        } } end)
    assert_not_nil(r3)
    assert_nil(e3)
    assert_eq(#r3, 1)
    assert_eq(r3[1].location_name, "Gdynia")
    -- a 200 with undecodable JSON is reported as a read failure
    local r4, e4 = locations.handle_search_response("not json", 200, nil,
        function(_) error("bad json") end)
    assert_nil(r4)
    assert_contains(table.concat(e4, "; "), "could not read")
end)
