-- Every Lua file in the plugin (including the KOReader-only glue that the
-- test suite never loads) must at least parse. loadfile() compiles without
-- executing, so KOReader-only requires are never evaluated here.

local plugin_dir = PLUGIN_DIR or "weather_screensaver.koplugin"

local FILES = {
    "_meta.lua", "main.lua", "config.lua", "weather.lua", "weather_codes.lua",
    "json_min.lua", "png.lua", "font5x7.lua", "render.lua", "output.lua",
    "generate.lua", "http_adapter.lua", "koreader_adapter.lua",
}

run("syntax: all plugin files parse", function()
    for _, name in ipairs(FILES) do
        local path = plugin_dir .. "/" .. name
        local chunk, err = loadfile(path)
        assert_not_nil(chunk, "syntax error in " .. path .. ": " .. tostring(err))
    end
end)
