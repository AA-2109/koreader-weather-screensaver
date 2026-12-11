# `main.lua` — Plugin entry point

`main.lua` is the KOReader entry point of the Weather Screensaver plugin
(`weather_screensaver.koplugin/main.lua`). It is deliberately thin glue:
it builds the plugin's menu, opens the location / city-search dialogs,
and hands the actual work to the pure-Lua modules. All weather parsing,
rendering, PNG encoding and file output live in `config.lua`,
`weather.lua`, `render.lua`, `png.lua`, `generate.lua` and `output.lua`;
all KOReader-only calls (menu, settings, UI, network gating) go through
`koreader_adapter.lua` and `http_adapter.lua`. The class follows the
shape of KOReader's own `plugins/hello.koplugin/main.lua`:
`WidgetContainer:extend`, `init()` calling
`self.ui.menu:registerToMainMenu(self)`, and `addToMainMenu(menu_items)`
with a `sorting_hint`.

## Dependencies

| Module | Used for |
|---|---|
| `ui/widget/container/widgetcontainer` | `WidgetContainer:extend` — the plugin class |
| `config` | `config.DEFAULTS`, `config.from_user`, `config.DESIGNS` |
| `generate` | `generate.update` (the update pipeline); `generate.decode_json` is set to `http_adapter.decode_json` before each update |
| `http_adapter` | `http_adapter.fetch`, `http_adapter.decode_json` |
| `koreader_adapter` | `load_settings`, `save_settings`, `screen_size`, `resolve_output_path`, `show_message`, `run_networked` |
| `i18n` | `i18n.t`, `i18n.LANGUAGES`, `i18n.is_supported` — all UI strings |
| `locations` | `locations.list`, `locations.apply`, `locations.parse`, `locations.search_url`, `locations.handle_search_response` |
| `output` | `output.write_png_atomic` (passed to `generate.update`) |

KOReader UI widgets (`ui/uimanager`, `ui/widget/multiinputdialog`,
`ui/widget/buttondialog`, `ui/widget/inputdialog`) are loaded lazily
with `pcall(require, ...)` inside the functions that need them, so a
KOReader version without one of those dialogs degrades to an
informative popup instead of crashing the plugin.

## API reference

The module returns one value: the `WeatherScreensaver` class (a
`WidgetContainer` subclass). It is instantiated by KOReader, not by
other code. All methods below are called on the plugin instance
(`self`); none of them is meant to be called from outside KOReader.

### Class fields

| Field | Type | Value / meaning |
|---|---|---|
| `name` | string | `"weather_screensaver"` — the plugin's internal name. |
| `is_doc_only` | boolean | `false` — the plugin is available in any document context. |

### `T(cfg, key)` — local helper (not a method)

```lua
local function T(cfg, key)
```

Translates a UI key in the language of a config table — or of a
language code passed directly as a string.

| Parameter | Type | Meaning |
|---|---|---|
| `cfg` | table, string or `nil` | A validated config table (see `getConfig`) — only `cfg.language` is read — or a language code such as `"de"`. May be `nil`, which means English. |
| `key` | string | A key from `i18n.UI_KEYS` (e.g. `"update_now"`, `"bad_config"`). |

**Returns:** `string` — the translation from `i18n.t(cfg.language, key)`,
or the English translation when `cfg` is `nil` (e.g. on the
bad-configuration branch, where there is no config yet).

### `WeatherScreensaver:init()`

```lua
function WeatherScreensaver:init()
```

Registers the plugin with KOReader's main menu. Called by KOReader
when the plugin is loaded.

**Parameters:** none. **Returns:** nothing.

### `WeatherScreensaver:getConfig()`

```lua
function WeatherScreensaver:getConfig()
```

Loads the stored settings over `config.DEFAULTS`, validates them, and
fills in the real screen size and the resolved output path.

**Parameters:** none.

**Returns:**

- On success: `cfg` — a validated config table. `cfg.screen_width` /
  `cfg.screen_height` are the resolved render size: an explicit size
  from `settings.lua` wins, otherwise the portrait native device size
  from `koreader_adapter.screen_size` (via
  `config.resolve_screen_size`), otherwise the 1072×1448 fallback.
  `cfg.output_path` is the absolute path resolved by
  `koreader_adapter.resolve_output_path`.
- On failure: `nil, err` — `err` is a single string, the validation
  errors joined with `"; "`.

**Errors:** returns `nil` (does not raise) when `config.from_user`
rejects the stored settings.

```lua
-- KOReader only. Inside another method:
local cfg, err = self:getConfig()
if not cfg then
    koreader_adapter.show_message(T(cfg, "bad_config") .. err)
    return
end
-- cfg.language, cfg.latitude, cfg.design, ... are valid here.
```

### `WeatherScreensaver:lang()`

```lua
function WeatherScreensaver:lang() --> string
```

Returns the current UI language code from the saved settings, or
`"en"` when the config cannot be read. Used by popups in functions
that have no `cfg` in scope (see `T` above): `T(self:lang(), key)`.

### `WeatherScreensaver:updateNow()`

```lua
function WeatherScreensaver:updateNow()
```

Fetches the current weather and rewrites the screensaver PNG. This is
the menu action **Update weather screensaver now**.

**Parameters:** none. **Returns:** nothing — the result is reported
with a popup via `koreader_adapter.show_message`.

**Behaviour:**

1. Loads the config with `getConfig()`; on failure shows
   `bad_config` + the error and returns.
2. Sets `generate.decode_json = http_adapter.decode_json`.
3. Runs the update inside `koreader_adapter.run_networked`, so KOReader
   turns Wi-Fi on first when needed.
4. Calls `generate.update(cfg, fetch_fn, output.write_png_atomic)`,
   where `fetch_fn(url)` is `http_adapter.fetch(url)`.
5. On success shows `updated` + temperature + `" — "` + condition +
   `"\n"` + output path. On failure shows `update_failed` + the error
   + `"\n"` + `last_good` ("Last good image was kept") — a failed
   update never overwrites the previous `weather.png`.

```lua
-- KOReader only: wired to the menu item "Update weather screensaver now".
-- Tapping it is equivalent to:
plugin:updateNow()
```

### `WeatherScreensaver:setLocation(location)`

```lua
function WeatherScreensaver:setLocation(location)
```

Validates a location, saves it to `G_reader_settings`, and confirms
with a popup. Used by the preset menu items, the custom-location
dialog and the city-search results.

| Parameter | Type | Meaning |
|---|---|---|
| `location` | table | `{ location_name = string, latitude = number, longitude = number, timezone = string }`. Latitude must be −90…90, longitude −180…180, `timezone` a non-empty IANA name such as `"Europe/Warsaw"`. Extra keys (e.g. the search result's `display`) are ignored by `locations.apply`. |

**Returns:** `true` on success, `false` on failure. On failure a
popup explains the problem (`bad_location` + errors, or
`could_not_save` + the save error) and the previous location is kept.
On success the popup reads `location_set_to` + name + `" (lat, lon)"`
+ a newline + `tap_update`.

```lua
-- KOReader only.
local ok = plugin:setLocation({
    location_name = "Wrocław",
    latitude = 51.11, longitude = 17.04,
    timezone = "Europe/Warsaw",
})
-- ok == true, and the popup says the location was set.
```

### `WeatherScreensaver:setLanguage(code)`

```lua
function WeatherScreensaver:setLanguage(code)
```

Changes the plugin language and saves it.

| Parameter | Type | Meaning |
|---|---|---|
| `code` | string | A language code from `i18n.LANGUAGES` (32 codes, e.g. `"pl"`, `"de"`, `"uk"`). Case is normalised by `config.from_user`; `"ru"` (Russian) is not in the list and is rejected. |

**Returns:** `false` immediately (no popup, no save) when
`i18n.is_supported(code)` is false; otherwise `true` on a successful
save, `false` with a popup (`bad_config` / `could_not_save`) when
validation or saving fails. The new language applies to the menu the
next time it is opened, and to the screensaver on the next update.

```lua
-- KOReader only.
plugin:setLanguage("de")  -- true; menus and screensaver become German
plugin:setLanguage("ru")  -- false; Russian is not supported
```

### `WeatherScreensaver:setDesign(design)`

```lua
function WeatherScreensaver:setDesign(design)
```

Changes the screensaver design and saves it.

| Parameter | Type | Meaning |
|---|---|---|
| `design` | string | One of `config.DESIGNS`: `"classic"` (full dashboard, default), `"minimal"` (huge temperature only), `"forecast"` (one big "today" + 4-day grid). Case is normalised by `config.from_user`. |

**Returns:** `true` on a successful save, `false` with a popup
(`bad_config` / `could_not_save`) when validation or saving fails.
The design takes effect on the next update.

```lua
-- KOReader only.
plugin:setDesign("minimal")   -- true
plugin:setDesign("dark")      -- false; not a valid design, popup shown
```

### `WeatherScreensaver:setCustomLocation()`

```lua
function WeatherScreensaver:setCustomLocation()
```

Opens the **Set location** dialog (`MultiInputDialog`) with four
fields — location name, latitude (number keyboard), longitude (number
keyboard) and timezone — pre-filled with the current config. The
**Save** button parses the fields with `locations.parse`; on invalid
input the dialog closes and a `bad_location` popup lists the errors;
on valid input it closes and calls `setLocation`.

**Parameters:** none. **Returns:** nothing.

**Errors / degraded mode:** if `ui/uimanager` or
`ui/widget/multiinputdialog` cannot be required (an older KOReader
version), shows the `custom_unavailable` popup instead of a dialog.
If the config is invalid, shows `bad_config` and returns. See
[Notes](#notes--caveats) for a quirk in which language that popup is
shown in.

```lua
-- KOReader only: wired to the menu item "Custom location…".
plugin:setCustomLocation()
-- User types e.g. Kraków / 50.06 / 19.94 / Europe/Warsaw and taps Save.
```

### `WeatherScreensaver:showSearchResults(results)`

```lua
function WeatherScreensaver:showSearchResults(results)
```

Shows the **Choose a city** dialog (`ButtonDialog`) with one button
per search result plus **Cancel**.

| Parameter | Type | Meaning |
|---|---|---|
| `results` | array of tables | Each entry has at least `display` (e.g. `"Gdynia, Pomerania, Poland"`), `location_name`, `latitude`, `longitude`, `timezone` — the shape returned by `locations.parse_search_results`. Must be non-empty; callers check `#results == 0` first. |

**Returns:** nothing. Tapping a result closes the dialog and calls
`setLocation(result)`; tapping **Cancel** just closes it.

**Errors / degraded mode:** if `ui/uimanager` or
`ui/widget/buttondialog` cannot be required, shows the
`results_unavailable` popup instead.

```lua
-- KOReader only. Normally called by runCitySearch, but the shape is:
plugin:showSearchResults({
    { display = "Gdynia, Pomerania, Poland", location_name = "Gdynia",
      latitude = 54.52, longitude = 18.55, timezone = "Europe/Warsaw" },
    { display = "Gdynia, …", location_name = "Gdynia",
      latitude = 54.50, longitude = 18.50, timezone = "Europe/Warsaw" },
})
```

### `WeatherScreensaver:runCitySearch(query)`

```lua
function WeatherScreensaver:runCitySearch(query)
```

Runs a city search against the Open-Meteo Geocoding API and shows the
results (or an error popup).

| Parameter | Type | Meaning |
|---|---|---|
| `query` | string | The city name typed by the user, e.g. `"Gdynia"`. Empty or whitespace-only queries are rejected by `locations.search_url` (returns `nil`). |

**Returns:** nothing. The fetch runs inside
`koreader_adapter.run_networked` (Wi-Fi gating). The response is
checked with `locations.handle_search_response` *before* decoding, so
a transport failure reports the network/HTTP error, not a JSON error:

- fetch/decoding fails → popup `search_failed` + the errors;
- no matches → popup `no_city_prefix` + query + `no_city_suffix`;
- matches → `showSearchResults(results)`.

A failed search leaves the current location unchanged.

```lua
-- KOReader only.
plugin:runCitySearch("Gdynia")  -- opens "Choose a city" on success
plugin:runCitySearch("   ")     -- popup: type a city name to search for
```

### `WeatherScreensaver:searchCity()`

```lua
function WeatherScreensaver:searchCity()
```

Opens the **Search city** dialog (`InputDialog`, hint e.g.
`"e.g. Gdynia"`). The **Search** button closes the dialog and calls
`runCitySearch` with the typed text.

**Parameters:** none. **Returns:** nothing.

**Errors / degraded mode:** if `ui/uimanager` or
`ui/widget/inputdialog` cannot be required, shows the
`search_unavailable` popup instead of a dialog.

```lua
-- KOReader only: wired to the menu item "Search city…".
plugin:searchCity()
```

### `WeatherScreensaver:setEventHandlers()`

```lua
function WeatherScreensaver:setEventHandlers()
```

(Un)registers the Resume/Suspend handlers and the daily timer,
following the AutoWarmth precedent. Called from `init()` and from
`setAutoUpdate()`. When auto-update is on, `self.onResume` /
`self.onSuspend` are set and the timer is scheduled; when it is off,
both are set to `nil` and the timer is unscheduled.

### `WeatherScreensaver:scheduleAutoUpdate()`

```lua
function WeatherScreensaver:scheduleAutoUpdate() --> boolean
```

Schedule the next automatic update via `UIManager:scheduleIn`: one
interval from now in interval mode (`auto_update_interval` > 0),
otherwise the next daily occurrence of `cfg.auto_update_time`.
Returns `false` when auto-update is off, the time is invalid, or
`UIManager` is unavailable. Any previously scheduled timer is
unscheduled first, so there is never more than one timer. On success
it logs the delay (`logger.info`, "next auto-update in N seconds"),
so the KOReader log proves the timer was armed.

### `WeatherScreensaver:unscheduleAutoUpdate()`

```lua
function WeatherScreensaver:unscheduleAutoUpdate()
```

Cancel the auto-update timer, if any (`UIManager:unschedule`). Safe to
call when nothing is scheduled or when `UIManager` is unavailable.

### `WeatherScreensaver:_onAutoUpdateTimer()`

```lua
function WeatherScreensaver:_onAutoUpdateTimer()
```

Timer callback: reschedules the next update **first** (so a
failure here never loses the next attempt), then calls
`maybeAutoUpdate()`.

### `WeatherScreensaver:_onResume()` / `_onSuspend()`

```lua
function WeatherScreensaver:_onResume()
function WeatherScreensaver:_onSuspend()
```

KOReader Resume/Suspend handlers (assigned to `self.onResume` /
`self.onSuspend` by `setEventHandlers()`). On resume the schedule is
rebuilt (the set time may have passed while suspended) and
`maybeAutoUpdate()` runs once. On suspend the timer is unscheduled —
timers do not fire while the device sleeps.

### `WeatherScreensaver:maybeAutoUpdate()`

```lua
function WeatherScreensaver:maybeAutoUpdate() --> boolean
```

One automatic update attempt. Silent: no popups, no Wi-Fi prompts,
no retries. Returns `true` only when the image was actually updated.
Skips (returns `false`) when auto-update is off, Wi-Fi is not
connected (`koreader_adapter.is_online()`), or the last automatic
update is younger than the schedule gap (the interval in interval
mode, otherwise `autoupdate.MIN_INTERVAL_S`, 1 hour). A skipped
attempt keeps the last good image. On success it records
`last_auto_update = os.time()` in the saved settings. Every outcome
is logged (`logger.info`: skip reason, attempt, succeeded, and on
failure the reason string from `performUpdate`, e.g. the network or
HTTP error), so the KOReader log proves whether a scheduled attempt
fired and why it failed.

### `WeatherScreensaver:performUpdate(cfg)`

```lua
function WeatherScreensaver:performUpdate(cfg) --> ok, info
```

Run one update and return its result, shared by manual
(`updateNow`, inside the Wi-Fi gating) and automatic
(`maybeAutoUpdate`, after the silent online check) updates. The
caller decides about gating and messages.

### `WeatherScreensaver:setAutoUpdate(enabled)`

```lua
function WeatherScreensaver:setAutoUpdate(enabled) --> boolean
```

Turn automatic updates on or off: saves `auto_update` in the
settings, then calls `setEventHandlers()` to (un)register the
handlers and timer. Returns `false` when the config is invalid or
cannot be saved.

### `WeatherScreensaver:setAutoUpdateInterval(hours)`

```lua
function WeatherScreensaver:setAutoUpdateInterval(hours) --> boolean
```

Set the automatic-update schedule: 0 = daily at `auto_update_time`,
otherwise an interval in hours (1, 6, 12 or 24). Saves
`auto_update_interval` in the settings and reschedules the timer.
Returns `false` when the value is rejected by config validation or
cannot be saved; the old schedule stays.

### `WeatherScreensaver:setAutoUpdateTimeDialog()`

```lua
function WeatherScreensaver:setAutoUpdateTimeDialog()
```

`InputDialog` to set the daily update time, prefilled with the
current time and hinted `"Time in HH:MM, e.g. 10:00"`. An invalid
time shows an error popup and keeps the old time; a valid time is
saved (normalised to `HH:MM`), the timer is rescheduled, and a
confirmation popup shows the new time.

### `WeatherScreensaver:addToMainMenu(menu_items)`

```lua
function WeatherScreensaver:addToMainMenu(menu_items)
```

Registers the plugin's menu entry. Called by KOReader's menu system.

| Parameter | Type | Meaning |
|---|---|---|
| `menu_items` | table | KOReader's main-menu table, mutated in place: `menu_items.weather_screensaver` is set. |

**Returns:** nothing.

The entry is `text = i18n.t(lang, "plugin_name")` with
`sorting_hint = "tools"`, so it appears directly in the Tools tab
(appended at the end of that section's list — on a Paperwhite 4 that
means Tools page 2, right after the “More tools” row), not under
“More tools”. Its `sub_item_table` is:

| Item | Behaviour |
|---|---|
| Update weather screensaver now | `updateNow()` |
| Set location: \<name\> (dynamic `text_func`) | Submenu: **Search city…**, separator, the 10 presets from `locations.list()` (each with a checkmark on the current coordinates), separator, **Custom location…** |
| Language… | Submenu with all 32 languages from `i18n.LANGUAGES` (`"Name (code)"`, checkmark on the current one) → `setLanguage(code)` |
| Design… | Submenu with the 3 designs from `config.DESIGNS` (translated names), checkmark on the current one → `setDesign(design)` |
| Auto-update… | Submenu: **Automatic updates** (toggle → `setAutoUpdate`), **Update schedule…** (submenu: Daily at a set time / Every hour / 6 / 12 / 24 hours, checkmark on the current one → `setAutoUpdateInterval`), **Update time…** (dialog → `setAutoUpdateTimeDialog`, daily mode only) |
| Show current settings | Popup with location, timezone, size, units, design (translated name), auto-update state, schedule, next and last automatic update, and output path |

The menu language is read once at build time from `getConfig()`
(`lang = menu_cfg.language`, `"en"` if the config is invalid); each
`checked_func` re-reads the config, so checkmarks always reflect the
saved setting.

```lua
-- KOReader only; called by the menu system, not by plugin code.
-- The shape it produces (simplified):
menu_items.weather_screensaver = {
    text = "Weather Screensaver", sorting_hint = "tools",
    sub_item_table = {
        { text = "Update weather screensaver now", callback = ... },
        { text_func = ..., sub_item_table = location_items },
        { text = "Language…", sub_item_table = language_items },
        { text = "Design…", sub_item_table = design_items },
        { text = "Auto-update…", sub_item_table = auto_update_items },
        { text = "Show current settings", callback = ... },
    },
}
```

## Examples

### Full flow: change city, language and design, then update

```lua
-- KOReader only (inside KOReader, e.g. from a menu callback).
-- 1. Pick a city by search (dialogs do this for the user):
plugin:searchCity()            -- type "Gdynia", tap Search, pick a result
-- 2. Switch the UI to German and the layout to Minimal:
plugin:setLanguage("de")
plugin:setDesign("minimal")
-- 3. Fetch weather and rewrite weather.png in the new language/design:
plugin:updateNow()
```

### Reading the current settings (for a new menu item)

```lua
-- KOReader only.
local cfg, err = plugin:getConfig()
if cfg then
    -- cfg.location_name, cfg.latitude, cfg.longitude, cfg.timezone,
    -- cfg.language, cfg.design, cfg.temperature_unit,
    -- cfg.screen_width, cfg.screen_height, cfg.output_path
    print(cfg.location_name, cfg.language, cfg.design)
else
    print("bad config: " .. err)
end
```

## Notes / Caveats

- **No KOReader gettext.** `main.lua` translates its strings with
  `i18n.t` (via the local `T` helper), *not* with KOReader's `_()`
  from `gettext`. The plugin's custom strings are not in KOReader's
  translation catalog, so `_()` would return English for all of them.
  (The exception is `_meta.lua`, whose `fullname`/`description` do use
  `_()` — see `docs/api/meta.md`.)
- **`settings.lua` overrides menu choices.** `getConfig` loads settings
  through `koreader_adapter.load_settings`, which applies an optional
  `weather_screensaver.koplugin/settings.lua` file on top of the saved
  menu settings *on every load*. If such a file exists with a
  `language`, `design` or location in it, picking a different value in
  the menu will not stick. Remove the file (or the key in it) for menu
  choices to take effect.
- **Popups in functions without a config use `self:lang()`.**
  `setCustomLocation`, `showSearchResults`, `runCitySearch` and
  `searchCity` have no `cfg` in scope, so their “dialog is
  unavailable” / search-failure popups call `T(self:lang(), …)`,
  where `lang()` reads the language from the saved settings.
  (An earlier version called `T(cfg, …)` there; Lua read the
  undefined global as `nil`, so those popups silently fell back to
  English. A regression test in `test_syntax.lua` guards this.) The
  `bad_location` popup in `setLocation` when validation fails uses
  `T(cfg, …)` with `cfg` nil by construction, so it is English —
  that one is intentional, since the config that failed validation
  has no trustworthy language.
- **Menu is built from the saved language, not KOReader's UI
  language.** `addToMainMenu` reads the plugin's own `cfg.language`.
  If the user changes the language in the menu, the new language shows
  the next time the menu is opened.
- **Only manual updates.** There is no automatic refresh on sleep;
  `updateNow` is the only trigger. A failed update never touches the
  existing `weather.png`.
- **Testing.** The KOReader-only glue here is not unit-testable
  off-device; the pure logic it calls (`locations`, `config`, `i18n`,
  `generate`, `render`) is covered by `tests/test_locations.lua`,
  `tests/test_i18n.lua`, `tests/test_design.lua` and friends, and the
  menu/dialogs were verified in the desktop KOReader emulator (see
  `WORKLOG.md`, emulator runs 3–5).
