# Developer Documentation

Documentation for people who want to work on the KOReader Weather
Screensaver plugin — fix a bug, add a language, add a design, or just
understand how it fits together. The user-facing guide is
[../README.md](../README.md); this folder is for developers.

## Start here

- [Architecture](architecture.md) — how the plugin is put together,
  the data flow from Open-Meteo to `weather.png`, and the design
  decisions that shape the code (pure-Lua core, KOReader-only glue,
  tests for everything).
- [Development](development.md) — running the tests, rendering a
  sample PNG, verifying in the desktop KOReader emulator, and the
  step-by-step recipes for common changes: adding a language, adding
  a design, adding a weather code, changing a menu item.

## API reference — one page per module

| Module | What it does |
|---|---|
| [main](api/main.md) | KOReader entry point: menu, dialogs, language/design pickers |
| [koreader-adapter](api/koreader-adapter.md) | KOReader-only glue: settings, screen, network gating, popups |
| [meta](api/meta.md) | Plugin metadata (`_meta.lua`) |
| [config](api/config.md) | Defaults, merging, validation |
| [locations](api/locations.md) | Preset cities, custom location, city search |
| [i18n](api/i18n.md) | Localisation: 31 languages, English fallback |
| [weather](api/weather.md) | Open-Meteo URL building and response parsing |
| [weather-codes](api/weather-codes.md) | WMO code → description and icon |
| [json-min](api/json-min.md) | Minimal pure-Lua JSON decoder (fallback) |
| [http-adapter](api/http-adapter.md) | HTTP fetch + JSON decoding on the device |
| [render](api/render.md) | Layouts (3 designs), icons, canvas → PNG |
| [autoupdate](api/autoupdate.md) | Automatic-update time logic: daily schedule, resume trigger |
| [font5x7](api/font5x7.md) | Built-in 5×7 bitmap font + transliteration |
| [png](api/png.md) | Pure-Lua grayscale PNG encoder |
| [output](api/output.md) | Atomic file write, parent-dir creation |
| [generate](api/generate.md) | Update orchestration: fetch → render → write |

Translation tables live in `i18n_west.lua`, `i18n_north.lua`,
`i18n_central.lua` and `i18n_east.lua` (see [i18n](api/i18n.md));
they are data, not code, so they have no API page of their own.

## Conventions used in the API pages

- **Pure Lua** means the module has no KOReader dependencies and can
  be required and tested off-device with plain `lua5.4` or LuaJIT.
  **KOReader-only** means it can only run inside KOReader.
- Signatures are written as Lua: `module.fn(arg1, arg2) → result`.
- `cfg` is always a validated config table from `config.from_user`
  (see [config](api/config.md)). `w` is always a parsed weather
  table from `weather.parse` (see [weather](api/weather.md)).
- Examples are written to run with the test harness path:
  `package.path = "weather_screensaver.koplugin/?.lua;" .. package.path`
  run from the project root. KOReader-only examples are marked as
  such and show the call shape only.
