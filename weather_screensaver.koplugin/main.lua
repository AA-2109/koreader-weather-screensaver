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
local logger = require("logger")

local autoupdate = require("autoupdate")
local config = require("config")
local generate = require("generate")
local http_adapter = require("http_adapter")
local koreader_adapter = require("koreader_adapter")
local i18n = require("i18n")
local locations = require("locations")
local output = require("output")

--- Translate a UI key in the language of `cfg` (or English when cfg
-- is nil, e.g. on the bad-configuration branch where there is no cfg).
-- `cfg` may also be a language code string.
local function T(cfg, key)
    local lang = "en"
    if type(cfg) == "string" then
        lang = cfg
    elseif cfg then
        lang = cfg.language or "en"
    end
    return i18n.t(lang, key)
end

local WeatherScreensaver = WidgetContainer:extend{
    name = "weather_screensaver",
    is_doc_only = false,
}

function WeatherScreensaver:init()
    self.ui.menu:registerToMainMenu(self)
    self:setEventHandlers()
end

--- (Un)register Resume/Suspend handlers and the daily timer, following
-- the AutoWarmth precedent: handlers are only active while
-- auto-update is enabled, and the timer is unscheduled on suspend
-- (timers do not fire while the device sleeps).
function WeatherScreensaver:setEventHandlers()
    local cfg = self:getConfig()
    if cfg and cfg.auto_update then
        self.onResume = self._onResume
        self.onSuspend = self._onSuspend
        self:scheduleAutoUpdate()
    else
        self.onResume = nil
        self.onSuspend = nil
        self:unscheduleAutoUpdate()
    end
end

function WeatherScreensaver:unscheduleAutoUpdate()
    local ok_ui, UIManager = pcall(require, "ui/uimanager")
    if ok_ui and UIManager then
        UIManager:unschedule(self._onAutoUpdateTimer)
    end
end

--- Schedule the next automatic update: one interval from now in
-- interval mode (auto_update_interval > 0), otherwise the next daily
-- occurrence of cfg.auto_update_time.
-- Returns false when auto-update is off or UIManager is unavailable.
function WeatherScreensaver:scheduleAutoUpdate()
    local ok_ui, UIManager = pcall(require, "ui/uimanager")
    if not (ok_ui and UIManager) then return false end
    local cfg = self:getConfig()
    if not cfg or not cfg.auto_update then return false end
    local delay
    if cfg.auto_update_interval and cfg.auto_update_interval > 0 then
        delay = autoupdate.interval_seconds(cfg.auto_update_interval)
    else
        local hour, minute = autoupdate.parse_time(cfg.auto_update_time)
        if not hour then return false end
        delay = autoupdate.seconds_until_next(hour, minute)
    end
    if not delay then return false end
    self:unscheduleAutoUpdate()
    UIManager:scheduleIn(delay, self._onAutoUpdateTimer, self)
    logger.info(string.format(
        "Weather Screensaver: next auto-update in %d seconds", delay))
    return true
end

--- Timer callback: reschedule first (so a failure here never loses
-- tomorrow's update), then attempt one update.
function WeatherScreensaver:_onAutoUpdateTimer()
    self:scheduleAutoUpdate()
    self:maybeAutoUpdate()
end

--- Reader woke up and is being used again: the scheduled time may
-- have passed while suspended, so rebuild the schedule and update
-- once if Wi-Fi is up and the last automatic update is old enough.
function WeatherScreensaver:_onResume()
    self:scheduleAutoUpdate()
    self:maybeAutoUpdate()
end

function WeatherScreensaver:_onSuspend()
    self:unscheduleAutoUpdate()
end

--- One automatic update attempt. Silent: no popups, no Wi-Fi prompts,
-- no retries. Returns true only when the image was actually updated.
-- Skips when auto-update is off, Wi-Fi is not connected, or the last
-- automatic update is younger than the schedule gap (the interval in
-- interval mode, otherwise autoupdate.MIN_INTERVAL_S). A skipped
-- attempt keeps the last good image; the next attempt is one interval
-- (or one day) later.
function WeatherScreensaver:maybeAutoUpdate()
    local cfg = self:getConfig()
    if not cfg or not cfg.auto_update then return false end
    if not koreader_adapter.is_online() then
        logger.info("Weather Screensaver: auto-update skipped, Wi-Fi is off")
        return false
    end
    local gap = autoupdate.MIN_INTERVAL_S
    if cfg.auto_update_interval and cfg.auto_update_interval > 0 then
        gap = autoupdate.interval_seconds(cfg.auto_update_interval)
    end
    if not autoupdate.should_update(cfg.last_auto_update, nil, gap) then
        logger.info(
            "Weather Screensaver: auto-update skipped, last update too recent")
        return false
    end
    logger.info("Weather Screensaver: auto-update attempt")
    local ok, info = self:performUpdate(cfg)
    if ok then
        logger.info("Weather Screensaver: auto-update succeeded")
    else
        -- info is the failure reason string (network/HTTP/JSON/save);
        -- log it so the log proves not just that the attempt failed,
        -- but why (run 10 could only prove "failed").
        logger.info("Weather Screensaver: auto-update failed: "
            .. tostring(info))
    end
    if ok then
        local stored = koreader_adapter.load_settings(config.DEFAULTS)
        stored.last_auto_update = os.time()
        local saved = config.from_user(stored)
        if saved then koreader_adapter.save_settings(saved) end
    end
    return ok
end

--- Run one update and return ok, info (shared by manual and automatic
-- updates; the caller decides about Wi-Fi gating and messages).
function WeatherScreensaver:performUpdate(cfg)
    generate.decode_json = http_adapter.decode_json
    return generate.update(cfg,
        function(url) return http_adapter.fetch(url) end,
        output.write_png_atomic)
end

function WeatherScreensaver:getConfig()
    local cfg, errs = config.from_user(
        koreader_adapter.load_settings(config.DEFAULTS))
    if not cfg then
        return nil, table.concat(errs, "; ")
    end
    -- Screen size: an explicit size in settings.lua wins; otherwise the
    -- real (portrait, native) device size from KOReader; otherwise the
    -- Paperwhite 4 fallback. This is what makes the plugin universal
    -- across Kindle/Kobo/PocketBook models.
    local dw, dh = koreader_adapter.screen_size(
        cfg.screen_width, cfg.screen_height)
    cfg.screen_width, cfg.screen_height =
        config.resolve_screen_size(cfg, dw, dh)
    cfg.output_path = koreader_adapter.resolve_output_path(cfg.output_path)
    return cfg
end

--- Current UI language code ("en" when the config cannot be read).
function WeatherScreensaver:lang()
    local cfg = self:getConfig()
    return cfg and cfg.language or "en"
end

function WeatherScreensaver:updateNow()
    local cfg, cfg_err = self:getConfig()
    if not cfg then
        koreader_adapter.show_message(
            T(cfg, "bad_config") .. cfg_err)
        return
    end
    generate.decode_json = http_adapter.decode_json
    local function do_update()
        local ok, info = self:performUpdate(cfg)
        if ok then
            koreader_adapter.show_message(
                T(cfg, "updated") .. info.temperature
                .. " — " .. info.condition .. "\n" .. info.path)
        else
            koreader_adapter.show_message(
                T(cfg, "update_failed") .. tostring(info)
                .. "\n" .. T(cfg, "last_good"))
        end
    end
    koreader_adapter.run_networked(do_update)
end

--- Turn automatic updates on or off (saves the setting and
-- (un)registers the Resume/Suspend handlers and daily timer).
function WeatherScreensaver:setAutoUpdate(enabled)
    local stored = koreader_adapter.load_settings(config.DEFAULTS)
    stored.auto_update = enabled and true or false
    local cfg, errs = config.from_user(stored)
    if not cfg then
        koreader_adapter.show_message(
            T(stored, "bad_config") .. table.concat(errs, "; "))
        return false
    end
    local ok, save_err = koreader_adapter.save_settings(cfg)
    if not ok then
        koreader_adapter.show_message(
            T(cfg, "could_not_save") .. tostring(save_err))
        return false
    end
    self:setEventHandlers()
    return true
end

--- Set the automatic-update schedule: 0 = daily at auto_update_time,
-- otherwise an interval in hours (1, 6, 12 or 24). Saves the setting
-- and reschedules the timer; an invalid value is rejected by
-- config validation and the old schedule stays.
function WeatherScreensaver:setAutoUpdateInterval(hours)
    local stored = koreader_adapter.load_settings(config.DEFAULTS)
    stored.auto_update_interval = hours
    local cfg, errs = config.from_user(stored)
    if not cfg then
        koreader_adapter.show_message(
            T(stored, "bad_config") .. table.concat(errs, "; "))
        return false
    end
    local ok, save_err = koreader_adapter.save_settings(cfg)
    if not ok then
        koreader_adapter.show_message(
            T(cfg, "could_not_save") .. tostring(save_err))
        return false
    end
    self:scheduleAutoUpdate()
    return true
end

--- Dialog to set the daily automatic-update time ("HH:MM").
function WeatherScreensaver:setAutoUpdateTimeDialog()
    local ok_ui, UIManager = pcall(require, "ui/uimanager")
    local ok_dlg, InputDialog = pcall(require, "ui/widget/inputdialog")
    if not (ok_ui and UIManager and ok_dlg and InputDialog) then
        koreader_adapter.show_message(
            T(self:lang(), "auto_update_time_unavailable"))
        return
    end
    local cfg = self:getConfig()
    local current_time = cfg and cfg.auto_update_time
        or autoupdate.DEFAULT_TIME
    local dialog
    dialog = InputDialog:new{
        title = T(self:lang(), "auto_update_time_title"),
        input = current_time,
        description = T(self:lang(), "auto_update_time_hint"),
        input_hint = T(self:lang(), "auto_update_time_hint"),
        buttons = {
            {
                {
                    text = T(self:lang(), "cancel"),
                    id = "close",
                    callback = function()
                        UIManager:close(dialog)
                    end,
                },
                {
                    text = T(self:lang(), "save"),
                    callback = function()
                        local text = dialog:getInputText()
                        UIManager:close(dialog)
                        -- normalize_time returns the canonical "HH:MM"
                        -- string, or nil + error on bad input.
                        local stored_time = autoupdate.normalize_time(text)
                        if not stored_time then
                            -- auto_update_time_bad already contains the
                            -- full instruction; appending the raw
                            -- parse_time error would repeat it.
                            koreader_adapter.show_message(
                                T(self:lang(), "auto_update_time_bad"))
                            return
                        end
                        local stored =
                            koreader_adapter.load_settings(config.DEFAULTS)
                        stored.auto_update_time = stored_time
                        local new_cfg, errs = config.from_user(stored)
                        if not new_cfg then
                            koreader_adapter.show_message(
                                T(self:lang(), "bad_config")
                                .. table.concat(errs, "; "))
                            return
                        end
                        local ok, save_err =
                            koreader_adapter.save_settings(new_cfg)
                        if not ok then
                            koreader_adapter.show_message(
                                T(self:lang(), "could_not_save")
                                .. tostring(save_err))
                            return
                        end
                        self:scheduleAutoUpdate()
                        koreader_adapter.show_message(
                            string.format(
                                T(self:lang(), "auto_update_time_set"),
                                new_cfg.auto_update_time))
                    end,
                },
            },
        },
    }
    UIManager:show(dialog)
    dialog:onShowKeyboard()
end

function WeatherScreensaver:setLocation(location)
    local stored = koreader_adapter.load_settings(config.DEFAULTS)
    local cfg, errs = locations.apply(stored, location)
    if not cfg then
        koreader_adapter.show_message(
            T(cfg, "bad_location") .. table.concat(errs, "; "))
        return false
    end
    local ok, save_err = koreader_adapter.save_settings(cfg)
    if not ok then
        koreader_adapter.show_message(
            T(cfg, "could_not_save") .. tostring(save_err))
        return false
    end
    koreader_adapter.show_message(
        T(cfg, "location_set_to") .. cfg.location_name
        .. " (" .. cfg.latitude .. ", " .. cfg.longitude .. ")\n"
        .. T(cfg, "tap_update"))
    return true
end

function WeatherScreensaver:setLanguage(code)
    if not i18n.is_supported(code) then return false end
    local stored = koreader_adapter.load_settings(config.DEFAULTS)
    stored.language = code
    local cfg, errs = config.from_user(stored)
    if not cfg then
        koreader_adapter.show_message(
            T(stored, "bad_config") .. table.concat(errs, "; "))
        return false
    end
    local ok, save_err = koreader_adapter.save_settings(cfg)
    if not ok then
        koreader_adapter.show_message(
            T(cfg, "could_not_save") .. tostring(save_err))
        return false
    end
    return true
end

function WeatherScreensaver:setDesign(design)
    local stored = koreader_adapter.load_settings(config.DEFAULTS)
    stored.design = design
    local cfg, errs = config.from_user(stored)
    if not cfg then
        koreader_adapter.show_message(
            T(stored, "bad_config") .. table.concat(errs, "; "))
        return false
    end
    local ok, save_err = koreader_adapter.save_settings(cfg)
    if not ok then
        koreader_adapter.show_message(
            T(cfg, "could_not_save") .. tostring(save_err))
        return false
    end
    return true
end

function WeatherScreensaver:setCustomLocation()
    local UIManager = nil
    local ok_ui, ui_mod = pcall(require, "ui/uimanager")
    if ok_ui then UIManager = ui_mod end
    local ok_dlg, MultiInputDialog = pcall(require, "ui/widget/multiinputdialog")
    if not (UIManager and ok_dlg and MultiInputDialog) then
        koreader_adapter.show_message(
            T(self:lang(), "custom_unavailable"))
        return
    end
    local cfg, cfg_err = self:getConfig()
    if not cfg then
        koreader_adapter.show_message(
            T(cfg, "bad_config") .. cfg_err)
        return
    end
    local dialog
    dialog = MultiInputDialog:new{
        title = T(cfg, "set_location_title"),
        fields = {
            {
                text = cfg.location_name,
                description = T(cfg, "location_name_desc"),
            },
            {
                text = tostring(cfg.latitude),
                input_type = "number",
                description = T(cfg, "latitude_desc"),
            },
            {
                text = tostring(cfg.longitude),
                input_type = "number",
                description = T(cfg, "longitude_desc"),
            },
            {
                text = cfg.timezone,
                description = T(cfg, "timezone_desc"),
            },
        },
        buttons = {
            {
                {
                    text = T(cfg, "cancel"),
                    id = "close",
                    callback = function()
                        UIManager:close(dialog)
                    end,
                },
                {
                    text = T(cfg, "save"),
                    callback = function()
                        local name, lat, lon, tz = unpack(dialog:getFields())
                        local loc, errs = locations.parse(name, lat, lon, tz)
                        if not loc then
                            UIManager:close(dialog)
                            koreader_adapter.show_message(
                                T(cfg, "bad_location")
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
            T(self:lang(), "results_unavailable"))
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
            text = T(self:lang(), "cancel"),
            id = "close",
            callback = function()
                UIManager:close(dialog)
            end,
        },
    }
    dialog = ButtonDialog:new{
        title = T(self:lang(), "choose_city"),
        buttons = buttons,
    }
    UIManager:show(dialog)
end

function WeatherScreensaver:runCitySearch(query)
    local url = locations.search_url(query)
    if not url then
        koreader_adapter.show_message(
            T(self:lang(), "type_city"))
        return
    end
    local function do_search()
        local body, code, err = http_adapter.fetch(url)
        local results, rerrs = locations.handle_search_response(
            body, code, err, http_adapter.decode_json)
        if not results then
            koreader_adapter.show_message(
                T(self:lang(), "search_failed") .. table.concat(rerrs, "; "))
            return
        end
        if #results == 0 then
            koreader_adapter.show_message(
                T(self:lang(), "no_city_prefix") .. query .. T(self:lang(), "no_city_suffix"))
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
            T(self:lang(), "search_unavailable"))
        return
    end
    local dialog
    dialog = InputDialog:new{
        title = T(self:lang(), "search_city_title"),
        input_hint = T(self:lang(), "search_hint"),
        buttons = {
            {
                {
                    text = T(self:lang(), "cancel"),
                    id = "close",
                    callback = function()
                        UIManager:close(dialog)
                    end,
                },
                {
                    text = T(self:lang(), "search"),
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
    local menu_cfg = self:getConfig()
    local lang = menu_cfg and menu_cfg.language or "en"
    local function MT(key) return i18n.t(lang, key) end
    local location_items = {
        {
            text = MT("search_city"),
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
        text = MT("custom_location"),
        callback = function()
            self:setCustomLocation()
        end,
    }
    local language_items = {}
    for _, l in ipairs(i18n.LANGUAGES) do
        local entry = l -- capture per iteration
        language_items[#language_items + 1] = {
            text = entry.name .. " (" .. entry.code .. ")",
            checked_func = function()
                local cfg = self:getConfig()
                return cfg ~= nil and cfg.language == entry.code
            end,
            callback = function()
                self:setLanguage(entry.code)
            end,
        }
    end
    local design_items = {}
    for _, d in ipairs(config.DESIGNS) do
        local entry = d -- capture per iteration
        design_items[#design_items + 1] = {
            text = MT("design_" .. entry),
            checked_func = function()
                local cfg = self:getConfig()
                return cfg ~= nil and cfg.design == entry
            end,
            callback = function()
                self:setDesign(entry)
            end,
        }
    end
    local schedule_items = {}
    for _, hours in ipairs({ 0, 1, 6, 12, 24 }) do
        local entry = hours -- capture per iteration
        local key = entry == 0 and "auto_update_schedule_daily"
            or "auto_update_interval_" .. entry .. "h"
        schedule_items[#schedule_items + 1] = {
            text = MT(key),
            checked_func = function()
                local cfg = self:getConfig()
                return cfg ~= nil
                    and (cfg.auto_update_interval or 0) == entry
            end,
            callback = function()
                self:setAutoUpdateInterval(entry)
            end,
        }
    end
    local auto_update_items = {
        {
            text = MT("auto_update_toggle"),
            checked_func = function()
                local cfg = self:getConfig()
                return cfg ~= nil and cfg.auto_update
            end,
            callback = function()
                local cfg = self:getConfig()
                self:setAutoUpdate(cfg == nil or not cfg.auto_update)
            end,
        },
        {
            text = MT("auto_update_schedule"),
            sub_item_table = schedule_items,
        },
        {
            text_func = function()
                local cfg = self:getConfig()
                local time = cfg and cfg.auto_update_time
                    or autoupdate.DEFAULT_TIME
                return MT("auto_update_time") .. " " .. time
            end,
            callback = function()
                self:setAutoUpdateTimeDialog()
            end,
        },
    }
    menu_items.weather_screensaver = {
        text = MT("plugin_name"),
        sorting_hint = "tools",
        sub_item_table = {
            {
                text = MT("update_now"),
                callback = function() self:updateNow() end,
            },
            {
                text_func = function()
                    local cfg = self:getConfig()
                    if cfg then
                        return T(cfg, "set_location") .. cfg.location_name
                    end
                    return MT("set_location_menu")
                end,
                sub_item_table = location_items,
            },
            {
                text = MT("language_menu"),
                sub_item_table = language_items,
            },
            {
                text = MT("design_menu"),
                sub_item_table = design_items,
            },
            {
                text = MT("auto_update_menu"),
                sub_item_table = auto_update_items,
            },
            {
                text = MT("show_settings"),
                callback = function()
                    local cfg, cfg_err = self:getConfig()
                    if not cfg then
                        koreader_adapter.show_message(
                            T(cfg, "bad_config") .. cfg_err)
                        return
                    end
                    local interval = cfg.auto_update_interval or 0
                    local schedule_txt
                    if interval > 0 then
                        schedule_txt = i18n.t(cfg.language,
                            "auto_update_interval_" .. interval .. "h")
                    else
                        schedule_txt = i18n.t(cfg.language,
                            "auto_update_schedule_daily")
                    end
                    local next_ts
                    if interval > 0 then
                        next_ts = autoupdate.next_interval_at(
                            cfg.last_auto_update, interval)
                    else
                        next_ts = autoupdate.next_update_at(
                            cfg.auto_update_time)
                    end
                    local next_txt = next_ts
                        and os.date("%Y-%m-%d %H:%M", next_ts) or "—"
                    local last_txt = cfg.last_auto_update > 0
                        and os.date("%Y-%m-%d %H:%M", cfg.last_auto_update)
                        or "—"
                    koreader_adapter.show_message(
                        T(cfg, "location_label") .. cfg.location_name
                        .. " (" .. cfg.latitude .. ", " .. cfg.longitude .. ")\n"
                        .. T(cfg, "timezone_label") .. cfg.timezone .. "\n"
                        .. T(cfg, "size_label") .. cfg.screen_width .. "x" .. cfg.screen_height .. "\n"
                        .. T(cfg, "units_label") .. cfg.temperature_unit .. ", " .. cfg.wind_speed_unit .. "\n"
                        .. T(cfg, "design_label") .. i18n.t(cfg.language, "design_" .. cfg.design) .. "\n"
                        .. T(cfg, "auto_update_label")
                        .. (cfg.auto_update and T(cfg, "auto_update_on")
                            or T(cfg, "auto_update_off")) .. "\n"
                        .. T(cfg, "auto_update_schedule_label")
                        .. schedule_txt .. "\n"
                        .. (interval == 0 and (T(cfg, "auto_update_time_label")
                            .. cfg.auto_update_time .. "\n") or "")
                        .. T(cfg, "next_update_label") .. next_txt .. "\n"
                        .. T(cfg, "last_update_label") .. last_txt .. "\n"
                        .. T(cfg, "output_label") .. cfg.output_path)
                end,
            },
        },
    }
end

return WeatherScreensaver
