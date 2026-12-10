-- Universal screen size: adapter.screen_size() reads the native device
-- size from KOReader (Device.screen), and load_settings() migrates the
-- pre-universal 1072x1448 default to auto (0,0).
local config = require("config")

local saved_device = package.loaded["device"]
local saved_settings = G_reader_settings

local function with_device(screen, fn)
    package.loaded["device"] = screen and { screen = screen } or nil
    package.loaded["koreader_adapter"] = nil
    local adapter = require("koreader_adapter")
    local ok, err = pcall(fn, adapter)
    package.loaded["device"] = saved_device
    package.loaded["koreader_adapter"] = nil
    if not ok then error(err, 2) end
end

run("universal: native portrait size wins over current rotation", function()
    -- A Kobo Elipsa (1404x1872 native) held in landscape: getWidth/
    -- getHeight report 1872x1404, but the screensaver is shown in
    -- portrait, so the PNG must be 1404x1872.
    with_device({
        getScreenWidth = function() return 1404 end,
        getScreenHeight = function() return 1872 end,
        getWidth = function() return 1872 end,
        getHeight = function() return 1404 end,
    }, function(adapter)
        local w, h = adapter.screen_size(1072, 1448)
        assert_eq(w, 1404)
        assert_eq(h, 1872)
    end)
end)

run("universal: landscape native size is normalised to portrait", function()
    -- Some devices report native size landscape-first (1872x1404):
    -- still portrait out.
    with_device({
        getScreenWidth = function() return 1872 end,
        getScreenHeight = function() return 1404 end,
        getWidth = function() return 1872 end,
        getHeight = function() return 1404 end,
    }, function(adapter)
        local w, h = adapter.screen_size(1072, 1448)
        assert_eq(w, 1404)
        assert_eq(h, 1872)
    end)
end)

run("universal: rotation-aware getters are the fallback", function()
    -- Older Screen implementations have no getScreenWidth: fall back
    -- to getWidth/getHeight (current rotation) and normalise.
    with_device({
        getWidth = function() return 758 end,
        getHeight = function() return 1024 end,
    }, function(adapter)
        local w, h = adapter.screen_size(1072, 1448)
        assert_eq(w, 758)
        assert_eq(h, 1024)
    end)
    with_device({
        getWidth = function() return 1024 end,
        getHeight = function() return 758 end,
    }, function(adapter)
        local w, h = adapter.screen_size(1072, 1448)
        assert_eq(w, 758)
        assert_eq(h, 1024)
    end)
end)

run("universal: no device, or erroring getters, fall back", function()
    with_device(nil, function(adapter)
        local w, h = adapter.screen_size(800, 600)
        assert_eq(w, 800)
        assert_eq(h, 600)
    end)
    with_device({
        getScreenWidth = function() error("no screen") end,
        getScreenHeight = function() error("no screen") end,
        getWidth = function() error("no screen") end,
        getHeight = function() error("no screen") end,
    }, function(adapter)
        local w, h = adapter.screen_size(800, 600)
        assert_eq(w, 800)
        assert_eq(h, 600)
    end)
    -- Zero/invalid sizes from the device never win over the fallback.
    with_device({
        getScreenWidth = function() return 0 end,
        getScreenHeight = function() return 0 end,
        getWidth = function() return 0 end,
        getHeight = function() return 0 end,
    }, function(adapter)
        local w, h = adapter.screen_size(800, 600)
        assert_eq(w, 800)
        assert_eq(h, 600)
    end)
end)

run("universal: stored 1072x1448 migrates to auto, explicit sizes stay", function()
    with_device(nil, function(adapter)
        G_reader_settings = {
            readSetting = function(_, key)
                if key == "weather_screensaver" then
                    return { screen_width = 1072, screen_height = 1448 }
                end
                return nil
            end,
        }
        local settings = adapter.load_settings(config.DEFAULTS)
        assert_eq(settings.screen_width, 0)
        assert_eq(settings.screen_height, 0)
        G_reader_settings = {
            readSetting = function(_, key)
                if key == "weather_screensaver" then
                    return { screen_width = 800, screen_height = 600 }
                end
                return nil
            end,
        }
        settings = adapter.load_settings(config.DEFAULTS)
        assert_eq(settings.screen_width, 800)
        assert_eq(settings.screen_height, 600)
        G_reader_settings = saved_settings
    end)
end)

run("universal: stored compact design migrates to classic", function()
    -- The compact design was removed; a stored "compact" must not
    -- break every Update with a bad-config error.
    with_device(nil, function(adapter)
        G_reader_settings = {
            readSetting = function(_, key)
                if key == "weather_screensaver" then
                    return { design = "compact" }
                end
                return nil
            end,
        }
        local settings = adapter.load_settings(config.DEFAULTS)
        assert_eq(settings.design, "classic")
        local cfg, errs = config.from_user(settings)
        assert_not_nil(cfg, "migrated settings must validate: "
            .. table.concat(errs or {}, "; "))
        assert_eq(cfg.design, "classic")
        G_reader_settings = saved_settings
    end)
end)

run("universal: getConfig wiring resolves auto to the device size", function()
    -- main.lua must call resolve_screen_size with the adapter size;
    -- checked on source so the wiring cannot silently regress.
    local f = assert(io.open(PLUGIN_DIR .. "/main.lua"))
    local src = f:read("*a")
    f:close()
    assert_contains(src, "config.resolve_screen_size(cfg, dw, dh)",
        "getConfig must resolve the screen size through config")
    assert_contains(src, "koreader_adapter.screen_size(",
        "getConfig must ask the adapter for the device size")
end)
