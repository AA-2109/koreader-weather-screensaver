# `koreader_adapter.lua` — KOReader-only adapter

`koreader_adapter.lua` (`weather_screensaver.koplugin/koreader_adapter.lua`)
isolates everything the plugin needs from KOReader itself: showing
messages, reading/saving settings, the real screen size, the data
directory, and Wi-Fi gating for network calls. Everything in this
module is `pcall`-guarded and returns `nil` + an error (or a sensible
fallback) when KOReader is absent, so the module can be `require`d
safely off-device — but it only *works* inside KOReader. The
KOReader APIs it uses were verified against KOReader source (master,
Dec 2026); the exact `NetworkMgr`/`Trapper` call shape in
`run_networked` was *not* verified in KOReader source and is wrapped
in `pcall` with a direct-call fallback (see below).

## Dependencies

| KOReader module / global | Used for |
|---|---|
| `ui/uimanager` (via `try_require`) | `UIManager:show` — displaying popups |
| `ui/widget/infomessage` (via `try_require`) | `InfoMessage:new{text=...}` |
| `device` (via `try_require`) | `Device.screen:getScreenWidth()` / `getScreenHeight()` (native size), falling back to `getWidth()` / `getHeight()` |
| `datastorage` (via `try_require`) | `DataStorage.getDataDir()` |
| `ui/trapper`, `ui/networkmgr` (via `try_require`) | Wi-Fi gating in `run_networked` |
| `G_reader_settings` (global) | `readSetting("weather_screensaver")` / `saveSetting("weather_screensaver", ...)` |
| `dofile("settings.lua")` (plain Lua) | Optional advanced override file next to the plugin |

No other plugin module is required by this file.

## API reference

The module returns one table, `adapter`, with the functions below.

### `try_require(name)` — local helper (not exported)

```lua
local function try_require(name)
```

`pcall`s `require(name)` and returns the module on success, `nil` on
failure. This is what makes the whole adapter safe to load outside
KOReader: a missing KOReader module is `nil`, never an error.

| Parameter | Type | Meaning |
|---|---|---|
| `name` | string | Module name, e.g. `"ui/uimanager"`. |

**Returns:** the module, or `nil` if it cannot be required.

### `adapter.available()`

```lua
function adapter.available()
```

Reports whether the KOReader UI is present.

**Parameters:** none.

**Returns:** `boolean` — `true` only when both `ui/uimanager` and
`ui/widget/infomessage` can be required; `false` anywhere else
(including plain Lua / LuaJIT off-device).

```lua
package.path = "weather_screensaver.koplugin/?.lua;" .. package.path
local adapter = require("koreader_adapter")
print(adapter.available())  -- false outside KOReader, true inside it
```

### `adapter.show_message(text)`

```lua
function adapter.show_message(text)
```

Shows a popup (`InfoMessage`) with the given text.

| Parameter | Type | Meaning |
|---|---|---|
| `text` | string | The message to display. Callers pass already-translated text (see `main.lua`'s `T` helper); this function does no translation. Multi-line text (`"\n"`) is supported. |

**Returns:**

- `true` on success (the popup was shown).
- `false, "KOReader UI unavailable"` when `ui/uimanager` or
  `ui/widget/infomessage` cannot be required.

**Errors:** none — it never raises.

```lua
-- KOReader only (returns false off-device, shows nothing):
local ok, err = adapter.show_message("Weather screensaver updated: -3°C")
if not ok then print(err) end  -- "KOReader UI unavailable" off-device
```

### `adapter.load_settings(defaults)`

```lua
function adapter.load_settings(defaults)
```

Loads the stored settings merged over the defaults. This is the
single place where the plugin's effective configuration comes from.

| Parameter | Type | Meaning |
|---|---|---|
| `defaults` | table | The default config (normally `config.DEFAULTS`). Keys are `latitude`, `longitude`, `timezone`, `location_name`, `language`, `design`, `temperature_unit`, `wind_speed_unit`, `screen_width`, `screen_height`, `output_path`, `show_daily`, `update_on_start`. |

**Returns:** a fresh table (a copy of `defaults` with overrides
applied). It never returns `nil`.

**Merge order (later wins):**

1. A copy of `defaults`.
2. `G_reader_settings:readSetting("weather_screensaver")`, if the
   global exists and the stored value is a table. Only keys that
   exist in `defaults` are copied — unknown stored keys are ignored.
3. An optional `settings.lua` file next to the plugin, loaded with
   `pcall(dofile, "settings.lua")`. If it returns a table, its keys
   (again, only keys present in `defaults`) are applied **on top of
   the menu-saved settings, on every load**.

That last step is the important caveat: a `settings.lua` containing
`language`, `design` or a location overrides whatever the user picked
in the menu. Remove the file (or the key) for menu choices to stick.

**Legacy screen-size migration:** a stored size of exactly 1072×1448
(the Paperwhite 4 default of pre-universal versions) is treated as
"auto" (`screen_width` / `screen_height` set to `0`) at the end of
this function, after both merges. On a Paperwhite 4 auto resolves to
exactly that size, so nothing changes there; on any other device the
old stored size would pin the image to the wrong size. An explicit
size in `settings.lua` must differ from 1072×1448 to survive.

```lua
package.path = "weather_screensaver.koplugin/?.lua;" .. package.path
local adapter = require("koreader_adapter")
local config = require("config")

-- Off-device: no G_reader_settings and no settings.lua, so this is
-- just a copy of the defaults:
local s = adapter.load_settings(config.DEFAULTS)
print(s.location_name, s.language, s.design)  -- Warszawa  pl  classic

-- Inside KOReader, after the user picked Wrocław + Minimal in the menu:
--   s.location_name == "Wrocław", s.design == "minimal"
```

### `adapter.save_settings(settings)`

```lua
function adapter.save_settings(settings)
```

Persists the whole settings table under the key
`"weather_screensaver"` in `G_reader_settings`. Note that
`G_reader_settings` only flushes to disk when KOReader exits cleanly,
so a setting saved here is visible to later reads in the same session
and survives a clean quit, but not a crash or a forced kill.

| Parameter | Type | Meaning |
|---|---|---|
| `settings` | table | The full config table to store (normally the validated result of `config.from_user`). It is stored as-is; callers are responsible for validating it first. |

**Returns:**

- `true` on success.
- `false, "G_reader_settings unavailable"` when the global does not
  exist (off-device).

```lua
-- KOReader only:
local ok, err = adapter.save_settings({ language = "de", design = "minimal" })
-- ok == true inside KOReader; off-device: false, "G_reader_settings unavailable"
```

### `adapter.screen_size(fallback_w, fallback_h)`

```lua
function adapter.screen_size(fallback_w, fallback_h)
```

Returns the native screen size in pixels, normalised to portrait,
when KOReader can report it, otherwise the given fallbacks. KOReader
forces portrait for image screensavers (`ui/screensaver.lua`:
`modeExpectsPortrait()` is true for cover/random_image, and `show()`
switches to portrait when in landscape), so the image must be portrait
in native orientation whatever the current rotation is.

| Parameter | Type | Meaning |
|---|---|---|
| `fallback_w` | integer | Width to return when the device screen is unavailable (normally `cfg.screen_width`, `0` = auto). |
| `fallback_h` | integer | Height to return when the device screen is unavailable (normally `cfg.screen_height`, `0` = auto). |

**Returns:** `w, h` — two numbers. Inside KOReader these come from
`Device.screen:getScreenWidth()` / `getScreenHeight()` (native,
rotation-independent; each `pcall`-guarded, both must succeed and be
positive numbers), falling back to the rotation-aware
`getWidth()` / `getHeight()`. Both paths are normalised to portrait
(`w = min`, `h = max`) before returning.

```lua
local w, h = adapter.screen_size(0, 0)
print(w, h)  -- 0  0 off-device (fallbacks);
             -- e.g. 800  1280 in the desktop KOReader emulator
             -- (1280x800 landscape window, normalised to portrait)
```

### `adapter.resolve_output_path(output_path)`

```lua
function adapter.resolve_output_path(output_path)
```

Turns the configured `output_path` into the absolute path the PNG is
written to.

| Parameter | Type | Meaning |
|---|---|---|
| `output_path` | string | As configured. A leading `"/"` means “absolute, use as-is”; anything else is a file name inside the screensaver folder. Must end in `.png` (enforced by `config.validate`, not here). |

**Returns:** `string`.

- Absolute paths (`string.sub(output_path, 1, 1) == "/"`) are
  returned unchanged.
- Otherwise, when `DataStorage.getDataDir()` works, returns
  `<data dir>/screensaver/<output_path>` — e.g.
  `/mnt/us/koreader/screensaver/weather.png` on a Kindle.
- When `DataStorage` is unavailable (off-device), the input is
  returned unchanged.

```lua
print(adapter.resolve_output_path("/tmp/out/weather.png"))
-- "/tmp/out/weather.png" (unchanged, absolute)

print(adapter.resolve_output_path("weather.png"))
-- off-device: "weather.png"
-- on a Kindle: "/mnt/us/koreader/screensaver/weather.png"
```

### `adapter.is_online()`

```lua
function adapter.is_online() --> boolean
```

Silent Wi-Fi check for automatic updates: `true` only when Wi-Fi is
already on and connected. Never turns Wi-Fi on, never prompts — a
scheduled update that finds no Wi-Fi is simply skipped. Requires
`NetworkMgr` from `"ui/network/manager"` (the path every KOReader
plugin uses); returns `false` when the module is missing or the
check errors. On platforms without a Wi-Fi toggle, `isWifiOn()` is
`true` by definition, so this degrades to the connection check.

### `adapter.run_networked(fn)`

```lua
function adapter.run_networked(fn)
```

Runs `fn()` with Wi-Fi gating when KOReader's network modules exist,
otherwise calls it directly.

| Parameter | Type | Meaning |
|---|---|---|
| `fn` | function | A no-argument function performing the network work (e.g. the `do_update` / `do_search` closures in `main.lua`). |

**Returns:**

- `true` when `fn()` ran (or was handed to the Wi-Fi machinery).
- `false, err` when the direct-call fallback raised an error.

**Behaviour:** if both `ui/trapper` (`Trapper:wrap`) and
`ui/networkmgr` (`NetworkMgr:isWifiOn` / `turnOnWifi`) can be
required, `fn` is wrapped in `Trapper:wrap(...)`: if Wi-Fi is off,
`NetworkMgr:turnOnWifi(function() fn() end)` is called, otherwise
`fn()` runs directly. **The exact `NetworkMgr`/`Trapper` call shape is
unverified** — it comes from the KoManga plugin docs, not from
KOReader source read by us — so the whole block is inside `pcall`,
and any error falls through to a plain `pcall(fn)` call. When either
module is missing (off-device), `fn` is simply called directly.

```lua
-- KOReader only in spirit; off-device it just calls fn():
local ok, err = adapter.run_networked(function()
    print("fetching weather…")
end)
print(ok)  -- true (fn ran)

-- Inside KOReader with Wi-Fi off, the same call first turns Wi-Fi on
-- and only then runs the function.
```

## Examples

### Loading, changing and saving settings (the `main.lua` pattern)

```lua
-- KOReader only.
local adapter = require("koreader_adapter")
local config = require("config")

local stored = adapter.load_settings(config.DEFAULTS)
stored.language = "fr"
local cfg, errs = config.from_user(stored)
if not cfg then
    adapter.show_message("bad config: " .. table.concat(errs, "; "))
    return
end
local ok, save_err = adapter.save_settings(cfg)
if not ok then adapter.show_message("could not save: " .. tostring(save_err)) end
```

### Resolving where the PNG will land

```lua
-- KOReader only for the real path; off-device it echoes the input.
local adapter = require("koreader_adapter")
local cfg, _ = require("config").from_user(
    require("koreader_adapter").load_settings(require("config").DEFAULTS))
cfg.output_path = adapter.resolve_output_path(cfg.output_path)
print(cfg.output_path)  -- e.g. /mnt/us/koreader/screensaver/weather.png
```

### Probing the adapter off-device

```lua
package.path = "weather_screensaver.koplugin/?.lua;" .. package.path
local adapter = require("koreader_adapter")
assert(adapter.available() == false)                 -- no KOReader here
assert(adapter.show_message("hi") == false)          -- nothing to show on
local w, h = adapter.screen_size(1072, 1448)
assert(w == 1072 and h == 1448)                      -- fallbacks
assert(adapter.resolve_output_path("weather.png") == "weather.png")
```

## Notes / Caveats

- **Unverified on a real device.** The adapter's KOReader calls were
  checked against KOReader source, but the module has only run inside
  the desktop KOReader emulator so far; the `NetworkMgr`/`Trapper`
  interaction in `run_networked` is the least-verified part and is
  deliberately wrapped in `pcall` with a direct-call fallback.
- **`settings.lua` overrides menu choices on every load.** See
  `load_settings` — an advanced override file wins over
  `G_reader_settings` every time the config is loaded. This is the
  most common cause of “my menu choice didn't stick”.
- **`save_settings` is not flushed immediately.** `G_reader_settings`
  writes to disk on a clean KOReader exit. The emulator tests confirm
  a saved setting appears in `settings.reader.lua` after a clean quit;
  a crash or forced kill can lose it.
- **No validation here.** `load_settings` and `save_settings` do not
  validate; callers must run `config.from_user` (as `main.lua` does)
  before trusting or saving a table.
- **Off-device behaviour is defined, not accidental.** Every function
  degrades gracefully outside KOReader (`available()` → `false`,
  `show_message` → `false, …`, `screen_size` → fallbacks,
  `resolve_output_path` → input unchanged, `run_networked` → direct
  call), which is what lets the test suite `require` this module
  without KOReader.
