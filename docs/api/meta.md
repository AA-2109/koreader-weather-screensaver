# `_meta.lua` — Plugin metadata

`_meta.lua` (`weather_screensaver.koplugin/_meta.lua`) is the plugin's
metadata file. It contains no functions and no logic at all — just a
single Lua table that KOReader reads when it discovers the plugin, to
learn its internal name and the human-readable name and description
shown in the plugin list. It is the only file in the plugin that uses
KOReader's gettext `_()` (see [Notes](#notes--caveats)).

## Dependencies

| Dependency | Used for |
|---|---|
| `gettext` | `_()` — marks `fullname` and `description` for translation by KOReader's own translation catalog. |

No other plugin module is required by this file, and no other module
requires it at runtime (KOReader's `PluginLoader` reads it directly).

## API reference

The file returns one table with exactly three fields. There are no
functions to call.

### `name`

```lua
name = "weather_screensaver"
```

| Field | Type | Value / meaning |
|---|---|---|
| `name` | string | `"weather_screensaver"` — the plugin's internal identifier. It must match the folder name without the `.koplugin` suffix (`weather_screensaver.koplugin/`). KOReader uses it to register the plugin; `main.lua`'s class sets the same value in its `WidgetContainer:extend{ name = ... }` table. |

### `fullname`

```lua
fullname = _("Weather Screensaver")
```

| Field | Type | Meaning |
|---|---|---|
| `fullname` | string | The display name shown in KOReader's plugin list: `"Weather Screensaver"`. Wrapped in `_()` so KOReader can translate it through its own catalog. |

### `description`

```lua
description = _([[Fetches the current weather from Open-Meteo (no API key) and saves it as a grayscale PNG you can use as a KOReader sleep-screen image. Default: Warsaw, Kindle Paperwhite 4 (1072x1448).]])
```

| Field | Type | Meaning |
|---|---|---|
| `description` | string | The one-paragraph description shown in KOReader's plugin list. It states the data source (Open-Meteo, no API key), the output (grayscale PNG for the sleep screen) and the defaults (Warsaw; Kindle Paperwhite 4, 1072×1448). Written as a long-bracket string (`[[...]]`) so it can contain parentheses and commas without escaping. Also wrapped in `_()` for KOReader's catalog. |

### Complete file

```lua
local _ = require("gettext")
return {
    name = "weather_screensaver",
    fullname = _("Weather Screensaver"),
    description = _([[Fetches the current weather from Open-Meteo (no API key) and saves it as a grayscale PNG you can use as a KOReader sleep-screen image. Default: Warsaw, Kindle Paperwhite 4 (1072x1448).]]),
}
```

## Examples

### Reading the metadata (pure Lua — runs anywhere)

```lua
package.path = "weather_screensaver.koplugin/?.lua;" .. package.path
-- Outside KOReader there is no gettext module, so stub it first:
package.preload["gettext"] = function() return function(s) return s end end

local meta = dofile("weather_screensaver.koplugin/_meta.lua")
print(meta.name)         -- weather_screensaver
print(meta.fullname)     -- Weather Screensaver
print(meta.description)  -- Fetches the current weather from Open-Meteo ...
```

### Adding a new plugin: copy the shape

```lua
-- _meta.lua for a hypothetical second plugin. Keep the same three
-- fields; `name` must match the folder name minus ".koplugin".
local _ = require("gettext")
return {
    name = "my_other_plugin",
    fullname = _("My Other Plugin"),
    description = _([[What the plugin does, in one sentence.]]),
}
```

### What *not* to put here

```lua
-- Do NOT put logic, requires of plugin modules, or settings in _meta.lua.
-- KOReader loads this file very early, before the plugin class exists.
-- This would be wrong:
return {
    name = "weather_screensaver",
    fullname = _("Weather Screensaver"),
    description = _("..."),
    -- no: config = require("config"),   -- _meta.lua must stay a plain table
    -- no: version = ...,                -- KOReader does not read it
}
```

## Notes / Caveats

- **The only gettext in the plugin.** `_meta.lua` is the single place
  where `_()` is used, because `fullname` and `description` are
  KOReader's own strings and *are* in its translation catalog. The
  plugin's own UI strings in `main.lua` deliberately do **not** use
  `_()` — they go through `i18n.t`, because custom plugin strings are
  not in KOReader's catalog and `_()` would return English for all of
  them. See `docs/api/i18n.md` and `docs/api/main.md`.
- **Keep the description in sync with the defaults.** The text names
  Warsaw and the Paperwhite 4 (1072×1448); if `config.DEFAULTS` ever
  changes, update this string too, or the plugin list will advertise
  the wrong defaults.
- **Cosmetic loader warning.** In the desktop KOReader emulator,
  loading the plugin prints `PluginLoader: weather_screensaver name in
  _meta.lua, is deprecated and will be ignored.` That warning is
  harmless — the plugin still loads and the menu entry still appears —
  but it means newer KOReader versions derive the plugin name from the
  folder name rather than from this field. Do not remove the field on
  account of the warning; older KOReader versions still read it.
- **No version field.** KOReader does not use a version from
  `_meta.lua`; the plugin's history lives in `WORKLOG.md` and the git
  history instead.
