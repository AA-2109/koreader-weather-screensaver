--[[--
KOReader-only adapter: UI, settings, screen size, data directory.

UNVERIFIED ON A REAL DEVICE (see WORKLOG.md). Everything here is
pcall-guarded and returns nil+error when KOReader is absent, so the
module can be required safely — but it only *works* inside KOReader.

Verified against KOReader source (master, Dec 2026):
  * `G_reader_settings:readSetting / saveSetting / hasNot / makeFalse`
    — used all over frontend/ui/screensaver.lua and plugins.
  * `self.ui.menu:registerToMainMenu(self)` + `addToMainMenu(menu_items)`
    with `sorting_hint` — plugins/hello.koplugin/main.lua.
  * `UIManager:show(InfoMessage:new{text=...})` — hello.koplugin.
  * `Device.screen:getScreenWidth() / getScreenHeight()` — the native
    (rotation-independent) screen size (ffi/framebuffer.lua); `getWidth() /
    getHeight()` return the same in the *current* rotation. KOReader
    forces portrait for image screensavers (frontend/ui/screensaver.lua:
    modeExpectsPortrait() is true for cover/random_image, and show()
    calls setRotationMode(DEVICE_ROTATED_UPRIGHT) when in landscape),
    so the image must be portrait in native orientation. Screen:getDPI()
    exists too, but a pixel-matched PNG needs pixel size, not DPI;
    KOReader's own scaleBySize() scales by min(w,h)/600, the same
    proportional idea render.lua uses for its layout scale.
  * `DataStorage:getDataDir()` — used by third-party plugins to locate
    the KOReader data directory.
  * Network gating: `NetworkMgr` is `require("ui/network/manager")`
    (verified: plugins/autosuspend, newsdownloader, calibre all use
    this path), `Trapper` is `require("ui/trapper")`. `is_online()`
    uses NetworkMgr:isWifiOn() + isConnected() as a silent check.
    run_networked() falls back to calling fn() directly when those
    modules are missing.
--]]--

local adapter = {}

local config = require("config")

local function try_require(name)
    local ok, mod = pcall(require, name)
    if ok then return mod end
    return nil
end

function adapter.available()
    return try_require("ui/uimanager") ~= nil
        and try_require("ui/widget/infomessage") ~= nil
end

function adapter.show_message(text)
    local UIManager = try_require("ui/uimanager")
    local InfoMessage = try_require("ui/widget/infomessage")
    if not (UIManager and InfoMessage) then return false, "KOReader UI unavailable" end
    UIManager:show(InfoMessage:new{ text = text })
    return true
end

--- Load stored settings (table) merged over `defaults`.
function adapter.load_settings(defaults)
    local settings = {}
    for k, v in pairs(defaults) do settings[k] = v end
    if G_reader_settings then
        local stored = G_reader_settings:readSetting("weather_screensaver")
        if type(stored) == "table" then
            for k, v in pairs(stored) do
                if defaults[k] ~= nil then settings[k] = v end
            end
        end
    end
    -- Optional plain-Lua override file next to the plugin (advanced users):
    -- weather_screensaver.koplugin/settings.lua returning a table.
    local ok, file_settings = pcall(dofile, "settings.lua")
    if ok and type(file_settings) == "table" then
        for k, v in pairs(file_settings) do
            if defaults[k] ~= nil then settings[k] = v end
        end
    end
    -- A size stored by a pre-universal version is the old Paperwhite 4
    -- default, not a choice: on any other device it would pin the image
    -- to the wrong size, so treat it as "auto" (0,0). On a Paperwhite 4
    -- auto resolves to exactly this size, so nothing changes there. An
    -- explicit size in settings.lua must differ from the legacy default.
    if settings.screen_width == config.LEGACY_DEFAULT_WIDTH
        and settings.screen_height == config.LEGACY_DEFAULT_HEIGHT then
        settings.screen_width, settings.screen_height = 0, 0
    end
    -- The "compact" design was removed in favour of the forecast grid:
    -- a stored "compact" would fail validation and break every Update
    -- with a bad-config error, so migrate it to the classic default.
    if settings.design == "compact" then settings.design = "classic" end
    return settings
end

function adapter.save_settings(settings)
    if G_reader_settings then
        G_reader_settings:saveSetting("weather_screensaver", settings)
        return true
    end
    return false, "G_reader_settings unavailable"
end

--- Native screen size in pixels, normalised to portrait; falls back to
-- the given size when KOReader cannot report one. KOReader forces
-- portrait for image screensavers (see the header note), so the image
-- must be portrait in native orientation whatever the current rotation
-- is: getScreenWidth/getScreenHeight are rotation-independent, while
-- getWidth/getHeight follow the current rotation — both are normalised
-- to portrait (w = min, h = max) here.
function adapter.screen_size(fallback_w, fallback_h)
    local Device = try_require("device")
    if Device and Device.screen then
        local ok, w = pcall(function()
            return Device.screen:getScreenWidth() end)
        local ok2, h = pcall(function()
            return Device.screen:getScreenHeight() end)
        if ok and ok2 and type(w) == "number" and type(h) == "number"
            and w > 0 and h > 0 then
            if w > h then w, h = h, w end
            return math.floor(w), math.floor(h)
        end
        -- Older/alternate Screen implementations only have the
        -- rotation-aware getters; normalise those the same way.
        local ok3, w2 = pcall(function()
            return Device.screen:getWidth() end)
        local ok4, h2 = pcall(function()
            return Device.screen:getHeight() end)
        if ok3 and ok4 and type(w2) == "number" and type(h2) == "number"
            and w2 > 0 and h2 > 0 then
            if w2 > h2 then w2, h2 = h2, w2 end
            return math.floor(w2), math.floor(h2)
        end
    end
    return fallback_w, fallback_h
end

--- Absolute path for a relative output_path: <data dir>/screensaver/<name>.
function adapter.resolve_output_path(output_path)
    if string.sub(output_path, 1, 1) == "/" then return output_path end
    local DataStorage = try_require("datastorage")
    if DataStorage and DataStorage.getDataDir then
        local ok, dir = pcall(DataStorage.getDataDir)
        if ok and dir then return dir .. "/screensaver/" .. output_path end
    end
    return output_path
end

--- Silent Wi-Fi check for automatic updates: true only when Wi-Fi is
-- already on and connected. Never turns Wi-Fi on, never prompts — a
-- scheduled update that finds no Wi-Fi is simply skipped.
-- (Verified against KOReader source: NetworkMgr lives at
-- "ui/network/manager", isWifiOn/isConnected are its methods.)
function adapter.is_online()
    local NetworkMgr = try_require("ui/network/manager")
    if not NetworkMgr then return false end
    local ok, connected = pcall(function()
        return NetworkMgr:isWifiOn() and NetworkMgr:isConnected()
    end)
    return ok and connected or false
end

--- Run fn() with Wi-Fi gating when NetworkMgr/Trapper exist.
function adapter.run_networked(fn)
    local Trapper = try_require("ui/trapper")
    local NetworkMgr = try_require("ui/network/manager")
    if Trapper and NetworkMgr then
        -- Exact NetworkMgr/Trapper call shape is UNVERIFIED; wrap in pcall
        -- and fall back to a direct call on any error.
        local ok = pcall(function()
            Trapper:wrap(function()
                if NetworkMgr.isWifiOn and not NetworkMgr:isWifiOn() then
                    NetworkMgr:turnOnWifi(function() fn() end)
                else
                    fn()
                end
            end)
        end)
        if ok then return true end
    end
    local ok2, err = pcall(fn)
    if not ok2 then return false, err end
    return true
end

return adapter
