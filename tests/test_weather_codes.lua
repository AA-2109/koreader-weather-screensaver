local codes = require("weather_codes")

run("codes: every documented WMO code is mapped", function()
    local expected = { 0, 1, 2, 3, 45, 48, 51, 53, 55, 56, 57, 61, 63, 65,
                       66, 67, 71, 73, 75, 77, 80, 81, 82, 85, 86, 95, 96, 97, 99 }
    for _, code in ipairs(expected) do
        assert_not_nil(codes.MAP[code], "code " .. code .. " missing")
        assert_not_nil(codes.MAP[code].en)
        assert_not_nil(codes.MAP[code].pl)
        assert_not_nil(codes.MAP[code].icon)
    end
end)

run("codes: describe in Polish and English", function()
    assert_eq(codes.describe(0, "pl"), "Bezchmurnie")
    assert_eq(codes.describe(0, "en"), "Clear sky")
    assert_eq(codes.describe(71, "pl"), "Lekkie opady śniegu")
    assert_eq(codes.describe(95, "en"), "Thunderstorm")
end)

run("codes: unknown code falls back gracefully", function()
    assert_eq(codes.describe(999, "pl"), "Nieznana pogoda")
    assert_eq(codes.describe(999, "en"), "Unknown")
    assert_eq(codes.describe(nil, "en"), "Unknown")
    assert_eq(codes.describe("x", "en"), "Unknown")
    assert_eq(codes.icon_for(999), "unknown")
    assert_eq(codes.icon_for(nil), "unknown")
end)

run("codes: icon mapping covers the icon set used by the renderer", function()
    local known = { sun = true, partly = true, cloud = true, fog = true,
                    drizzle = true, rain = true, snow = true, storm = true }
    assert_eq(codes.icon_for(0), "sun")
    assert_eq(codes.icon_for(2), "partly")
    assert_eq(codes.icon_for(3), "cloud")
    assert_eq(codes.icon_for(45), "fog")
    assert_eq(codes.icon_for(51), "drizzle")
    assert_eq(codes.icon_for(61), "rain")
    assert_eq(codes.icon_for(71), "snow")
    assert_eq(codes.icon_for(95), "storm")
    for _, code in pairs({ 0, 1, 2, 3, 45, 51, 61, 71, 95 }) do
        assert_true(known[codes.icon_for(code)], "icon for " .. code)
    end
end)
