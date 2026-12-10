--[[--
Weather Screensaver — KOReader plugin entry point.

Thin glue only: all weather parsing, rendering, PNG encoding and file
output live in pure-Lua modules (config/weather/render/png/...) that are
unit-tested off-device. KOReader-specific calls (menu, settings, UI,
network gating) live in koreader_adapter.lua / http_adapter.lua and are
pcall-guarded there.

Plugin shape verified against KOReader source:
plugins/hello.koplugin/main.lua (WidgetContainer:extend, init() calling
self.ui.menu:registerToMainMenu(self), addToMainMenu(menu_items) with
sorting_hint, UIManager + InfoMessage).
--]]--

local WidgetContainer = require("ui/widget/container/widgetcontainer")
local _ = require("gettext")

local config = require("config")
local generate = require("generate")
local http_adapter = require("http_adapter")
local koreader_adapter = require("koreader_adapter")
local output = require("output")

local WeatherScreensaver = WidgetContainer:extend{
    name = "weather_screensaver",
    is_doc_only = false,
}

function WeatherScreensaver:init()
    self.ui.menu:registerToMainMenu(self)
end

function WeatherScreensaver:getConfig()
    local cfg, errs = config.from_user(
        koreader_adapter.load_settings(config.DEFAULTS))
    if not cfg then
        return nil, table.concat(errs, "; ")
    end
    -- Use the real screen size when KOReader can report it.
    local w, h = koreader_adapter.screen_size(
        cfg.screen_width, cfg.screen_height)
    cfg.screen_width, cfg.screen_height = w, h
    cfg.output_path = koreader_adapter.resolve_output_path(cfg.output_path)
    return cfg
end

function WeatherScreensaver:updateNow()
    local cfg, cfg_err = self:getConfig()
    if not cfg then
        koreader_adapter.show_message(
            _("Weather Screensaver: bad configuration: ") .. cfg_err)
        return
    end
    generate.decode_json = http_adapter.decode_json
    local function do_update()
        local ok, info = generate.update(cfg,
            function(url) return http_adapter.fetch(url) end,
            output.write_png_atomic)
        if ok then
            koreader_adapter.show_message(
                _("Weather screensaver updated: ") .. info.temperature
                .. " — " .. info.condition .. "\n" .. info.path)
        else
            koreader_adapter.show_message(
                _("Weather update failed: ") .. tostring(info)
                .. _("\nLast good image was kept."))
        end
    end
    koreader_adapter.run_networked(do_update)
end

function WeatherScreensaver:addToMainMenu(menu_items)
    menu_items.weather_screensaver = {
        text = _("Weather Screensaver"),
        sorting_hint = "more_tools",
        sub_item_table = {
            {
                text = _("Update weather screensaver now"),
                callback = function() self:updateNow() end,
            },
            {
                text = _("Show current settings"),
                callback = function()
                    local cfg, cfg_err = self:getConfig()
                    if not cfg then
                        koreader_adapter.show_message(
                            _("Weather Screensaver: bad configuration: ") .. cfg_err)
                        return
                    end
                    koreader_adapter.show_message(
                        _("Location: ") .. cfg.location_name
                        .. " (" .. cfg.latitude .. ", " .. cfg.longitude .. ")\n"
                        .. _("Size: ") .. cfg.screen_width .. "x" .. cfg.screen_height .. "\n"
                        .. _("Units: ") .. cfg.temperature_unit .. ", " .. cfg.wind_speed_unit .. "\n"
                        .. _("Output: ") .. cfg.output_path)
                end,
            },
        },
    }
end

return WeatherScreensaver
