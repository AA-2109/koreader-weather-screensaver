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
local locations = require("locations")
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

function WeatherScreensaver:setLocation(location)
    local stored = koreader_adapter.load_settings(config.DEFAULTS)
    local cfg, errs = locations.apply(stored, location)
    if not cfg then
        koreader_adapter.show_message(
            _("Weather Screensaver: bad location: ") .. table.concat(errs, "; "))
        return false
    end
    local ok, save_err = koreader_adapter.save_settings(cfg)
    if not ok then
        koreader_adapter.show_message(
            _("Weather Screensaver: could not save location: ") .. tostring(save_err))
        return false
    end
    koreader_adapter.show_message(
        _("Location set to ") .. cfg.location_name
        .. " (" .. cfg.latitude .. ", " .. cfg.longitude .. ")\n"
        .. _("Tap “Update weather screensaver now” to fetch weather for it."))
    return true
end

function WeatherScreensaver:setCustomLocation()
    local UIManager = nil
    local ok_ui, ui_mod = pcall(require, "ui/uimanager")
    if ok_ui then UIManager = ui_mod end
    local ok_dlg, MultiInputDialog = pcall(require, "ui/widget/multiinputdialog")
    if not (UIManager and ok_dlg and MultiInputDialog) then
        koreader_adapter.show_message(
            _("Weather Screensaver: custom location dialog is unavailable in this KOReader version."))
        return
    end
    local cfg, cfg_err = self:getConfig()
    if not cfg then
        koreader_adapter.show_message(
            _("Weather Screensaver: bad configuration: ") .. cfg_err)
        return
    end
    local dialog
    dialog = MultiInputDialog:new{
        title = _("Set location"),
        fields = {
            {
                text = cfg.location_name,
                description = _("Location name (shown on the screensaver)"),
            },
            {
                text = tostring(cfg.latitude),
                input_type = "number",
                description = _("Latitude, decimal degrees (−90 … 90)"),
            },
            {
                text = tostring(cfg.longitude),
                input_type = "number",
                description = _("Longitude, decimal degrees (−180 … 180)"),
            },
            {
                text = cfg.timezone,
                description = _("Timezone, e.g. Europe/Warsaw"),
            },
        },
        buttons = {
            {
                {
                    text = _("Cancel"),
                    id = "close",
                    callback = function()
                        UIManager:close(dialog)
                    end,
                },
                {
                    text = _("Save"),
                    callback = function()
                        local name, lat, lon, tz = unpack(dialog:getFields())
                        local loc, errs = locations.parse(name, lat, lon, tz)
                        if not loc then
                            UIManager:close(dialog)
                            koreader_adapter.show_message(
                                _("Weather Screensaver: bad location: ")
                                .. table.concat(errs, "; "))
                            return
                        end
                        UIManager:close(dialog)
                        self:setLocation(loc)
                    end,
                },
            },
        },
    }
    UIManager:show(dialog)
    dialog:onShowKeyboard()
end

function WeatherScreensaver:showSearchResults(results)
    local ok_ui, UIManager = pcall(require, "ui/uimanager")
    local ok_dlg, ButtonDialog = pcall(require, "ui/widget/buttondialog")
    if not (ok_ui and UIManager and ok_dlg and ButtonDialog) then
        koreader_adapter.show_message(
            _("Weather Screensaver: results dialog is unavailable in this KOReader version."))
        return
    end
    local dialog
    local buttons = {}
    for _, result in ipairs(results) do
        local r = result -- capture per iteration
        buttons[#buttons + 1] = {
            {
                text = r.display,
                callback = function()
                    UIManager:close(dialog)
                    self:setLocation(r)
                end,
            },
        }
    end
    buttons[#buttons + 1] = {
        {
            text = _("Cancel"),
            id = "close",
            callback = function()
                UIManager:close(dialog)
            end,
        },
    }
    dialog = ButtonDialog:new{
        title = _("Choose a city"),
        buttons = buttons,
    }
    UIManager:show(dialog)
end

function WeatherScreensaver:runCitySearch(query)
    local url = locations.search_url(query)
    if not url then
        koreader_adapter.show_message(
            _("Weather Screensaver: type a city name to search for."))
        return
    end
    local function do_search()
        local body, code, err = http_adapter.fetch(url)
        local results, rerrs = locations.handle_search_response(
            body, code, err, http_adapter.decode_json)
        if not results then
            koreader_adapter.show_message(
                _("City search failed: ") .. table.concat(rerrs, "; "))
            return
        end
        if #results == 0 then
            koreader_adapter.show_message(
                _("No city found for “") .. query .. _("”. Try another spelling."))
            return
        end
        self:showSearchResults(results)
    end
    koreader_adapter.run_networked(do_search)
end

function WeatherScreensaver:searchCity()
    local ok_ui, UIManager = pcall(require, "ui/uimanager")
    local ok_dlg, InputDialog = pcall(require, "ui/widget/inputdialog")
    if not (ok_ui and UIManager and ok_dlg and InputDialog) then
        koreader_adapter.show_message(
            _("Weather Screensaver: search dialog is unavailable in this KOReader version."))
        return
    end
    local dialog
    dialog = InputDialog:new{
        title = _("Search city"),
        input_hint = _("e.g. Gdynia"),
        buttons = {
            {
                {
                    text = _("Cancel"),
                    id = "close",
                    callback = function()
                        UIManager:close(dialog)
                    end,
                },
                {
                    text = _("Search"),
                    callback = function()
                        local query = dialog:getInputText()
                        UIManager:close(dialog)
                        self:runCitySearch(query)
                    end,
                },
            },
        },
    }
    UIManager:show(dialog)
    dialog:onShowKeyboard()
end

function WeatherScreensaver:addToMainMenu(menu_items)
    local location_items = {
        {
            text = _("Search city…"),
            callback = function()
                self:searchCity()
            end,
        },
        { separator = true },
    }
    for _, preset in ipairs(locations.list()) do
        local p = preset -- capture per iteration
        location_items[#location_items + 1] = {
            text = p.location_name .. " (" .. p.latitude .. ", " .. p.longitude .. ")",
            checked_func = function()
                local cfg = self:getConfig()
                return cfg ~= nil and cfg.latitude == p.latitude
                    and cfg.longitude == p.longitude
            end,
            callback = function()
                self:setLocation(p)
            end,
        }
    end
    location_items[#location_items + 1] = { separator = true }
    location_items[#location_items + 1] = {
        text = _("Custom location…"),
        callback = function()
            self:setCustomLocation()
        end,
    }
    menu_items.weather_screensaver = {
        text = _("Weather Screensaver"),
        sorting_hint = "tools",
        sub_item_table = {
            {
                text = _("Update weather screensaver now"),
                callback = function() self:updateNow() end,
            },
            {
                text_func = function()
                    local cfg = self:getConfig()
                    if cfg then
                        return _("Set location: ") .. cfg.location_name
                    end
                    return _("Set location…")
                end,
                sub_item_table = location_items,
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
                        .. _("Timezone: ") .. cfg.timezone .. "\n"
                        .. _("Size: ") .. cfg.screen_width .. "x" .. cfg.screen_height .. "\n"
                        .. _("Units: ") .. cfg.temperature_unit .. ", " .. cfg.wind_speed_unit .. "\n"
                        .. _("Output: ") .. cfg.output_path)
                end,
            },
        },
    }
end

return WeatherScreensaver
