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

-- Regression: the "dialog unavailable" / search-failure popups used to
-- call T(cfg, ...) in functions that never define cfg, so they silently
-- fell back to English. They must use T(self:lang(), ...) instead.
-- (Same for the dialog titles/buttons in showSearchResults/searchCity.)
run("syntax: popups without a cfg use self:lang(), not T(cfg, ...)", function()
    local f = io.open(plugin_dir .. "/main.lua", "r")
    assert_not_nil(f, "main.lua must be readable")
    local src = f:read("*a")
    f:close()
    for _, key in ipairs({ "custom_unavailable", "results_unavailable",
                           "type_city", "search_failed", "no_city_prefix",
                           "search_unavailable", "choose_city",
                           "search_city_title", "search_hint" }) do
        assert_true(not string.find(src, 'T(cfg, "' .. key .. '")', 1, true),
            'T(cfg, "' .. key .. '") must not appear; use T(self:lang(), ...) instead')
    end
    -- "cancel"/"search" are legitimately T(cfg, ...) in setCustomLocation
    -- (cfg exists there), so check the fixed call sites directly instead.
    assert_contains(src, 'T(self:lang(), "choose_city")')
    assert_contains(src, 'T(self:lang(), "search_city_title")')
    assert_contains(src, 'T(self:lang(), "search_hint")')
    assert_contains(src, 'T(self:lang(), "search")')
end)

-- Auto-update wiring (KOReader-only code, checked by text): Resume /
-- Suspend handlers, daily timer via UIManager:scheduleIn, and the
-- silent Wi-Fi gate in the adapter.
run("syntax: auto-update wiring is present", function()
    local f = io.open(plugin_dir .. "/main.lua", "r")
    assert_not_nil(f, "main.lua must be readable")
    local src = f:read("*a")
    f:close()
    assert_contains(src, "self.onResume = self._onResume")
    assert_contains(src, "self.onSuspend = self._onSuspend")
    assert_contains(src, "UIManager:scheduleIn")
    assert_contains(src, "UIManager:unschedule")
    assert_contains(src, "maybeAutoUpdate")
    assert_contains(src, "auto_update_menu")
    local fa = io.open(plugin_dir .. "/koreader_adapter.lua", "r")
    assert_not_nil(fa, "koreader_adapter.lua must be readable")
    local asrc = fa:read("*a")
    fa:close()
    assert_contains(asrc, 'require("ui/network/manager")')
    assert_true(not string.find(asrc, 'require("ui/networkmgr")', 1, true),
        'adapter must require "ui/network/manager", not "ui/networkmgr"')
    assert_contains(asrc, "is_online")
end)
