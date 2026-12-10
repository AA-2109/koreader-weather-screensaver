-- Every Lua file in the plugin (including the KOReader-only glue that the
-- test suite never loads) must at least parse. loadfile() compiles without
-- executing, so KOReader-only requires are never evaluated here.

local plugin_dir = PLUGIN_DIR or "weather_screensaver.koplugin"

local FILES = {
    "_meta.lua", "main.lua", "config.lua", "locations.lua", "weather.lua", "weather_codes.lua",
    "json_min.lua", "png.lua", "font5x7.lua", "render.lua", "output.lua",
    "generate.lua", "http_adapter.lua", "koreader_adapter.lua",
    "i18n.lua", "i18n_west.lua", "i18n_north.lua", "i18n_central.lua", "i18n_east.lua",
}

run("syntax: all plugin files parse", function()
    for _, name in ipairs(FILES) do
        local path = plugin_dir .. "/" .. name
        local chunk, err = loadfile(path)
        assert_not_nil(chunk, "syntax error in " .. path .. ": " .. tostring(err))
    end
end)

run("syntax: menu entry sits directly in Tools, not under More tools", function()
    local f = io.open(plugin_dir .. "/main.lua", "r")
    assert_not_nil(f, "main.lua must be readable")
    local src = f:read("*a")
    f:close()
    assert_contains(src, 'sorting_hint = "tools"')
    assert_true(not string.find(src, 'sorting_hint = "more_tools"', 1, true),
        'sorting_hint must not be "more_tools"')
end)
