# Architecture

## The one-sentence version

The plugin fetches current weather from Open-Meteo, renders it with a
built-in bitmap font into a grayscale PNG, and writes that PNG
atomically to the folder KOReader uses for sleep-screen images.

## The two layers

The codebase is split in two on purpose, and the split is the most
important thing to understand before changing anything:

1. **Pure-Lua core** — everything that can be tested off-device:
   `config`, `locations`, `i18n`, `weather`, `weather_codes`,
   `json_min`, `png`, `font5x7`, `render`, `output`, `generate`.
   These modules require nothing from KOReader. They run under
   `lua5.4` or LuaJIT, and the whole test suite exercises them
   without a device, without a network, and without KOReader.

2. **KOReader-only glue** — `main`, `http_adapter`,
   `koreader_adapter` (plus `_meta.lua`, which KOReader reads).
   These touch KOReader APIs: the menu, `UIManager`, `G_reader_settings`,
   `NetworkMgr`, `socket.http` / `ssl.https`. They are only
   syntax-checked by the test suite; they are verified in the desktop
   KOReader emulator instead (see `emulator-test/TEST-REPORT*.md`).

The rule that follows from the split: **put logic in the core, keep
the glue thin.** If a change needs a test, it belongs in the core.
`main.lua` is deliberately just menu wiring and calls into the core.

## Data flow

```
Open-Meteo forecast API                Open-Meteo geocoding API
  (weather)                              (city search)
       │                                      │
       ▼                                      ▼
http_adapter.fetch(url)              locations.search_url / parse_search_results
       │                                      │
       ▼                                      ▼
generate.update(cfg, fetch, write)   main.runCitySearch → setLocation
  ├─ weather.build_url(cfg)               (location saved in G_reader_settings)
  ├─ fetch → body, code, err
  ├─ decode_json (rapidjson → json → json_min)
  ├─ weather.parse(body) → w
  ├─ render.render(w, cfg) → { png, layout }
  └─ output.write_png_atomic(path, png)   ← creates parent dirs,
                                             writes .tmp then renames,
                                             keeps last good image on failure
```

The weather table `w` is the central data structure. It is built by
`weather.parse` and consumed by `render` and `generate`:

```lua
w = {
    temperature = -3.2,            -- °C as returned by the API
    apparent_temperature = -7.1,   -- feels-like, may be nil
    humidity = 80,                 -- percent
    wind_speed = 18.4,             -- km/h as returned by the API
    wind_direction = 270,          -- degrees, may be nil
    wind_gusts = 32.0,             -- may be nil
    pressure = 1015.5,             -- hPa, may be nil
    cloud_cover = 90,              -- percent, may be nil
    precipitation = 0.2,           -- mm, may be nil
    weather_code = 71,             -- WMO code
    time = "2026-12-08T14:30",     -- ISO 8601, may be nil
    daily = {                      -- up to 3 days, may be nil/empty
        { date = "2026-12-08", weather_code = 71,
          temp_max = 0.5, temp_min = -5.0, precip_probability = 80 },
        -- ...
    },
}
```

The config table `cfg` is the other central structure, built by
`config.from_user` (defaults + user overrides, validated). It carries
location, language, design, units, screen size and output path. See
[config](api/config.md).

## Why a bitmap font and a hand-rolled PNG encoder?

Rendering to a PNG *file* needs per-pixel drawing. KOReader's text
widgets render to the screen's Blitbuffer, and there is no verified
public API to save a Blitbuffer as PNG. So the renderer draws with its
own 5×7 bitmap font (`font5x7.lua`) onto a plain pixel table, and its
own PNG encoder (`png.lua`) turns that table into bytes. The trade-off
is deliberate and documented: blocky, non-antialiased glyphs, and
large PNGs (DEFLATE *stored* blocks, ~1.5 MB at 1072×1448) — in
exchange for zero dependencies and full testability off-device.

## Localisation design

All user-visible strings live in `i18n.lua` (English + Polish, the
reference) and four group files (`i18n_west.lua`, `i18n_north.lua`,
`i18n_central.lua`, `i18n_east.lua`), each a pure table keyed by
language code with three sections: `ui`, `labels`, `codes`. English
is the fallback for any missing string, so a partial translation can
never crash or blank the UI. `main.lua` translates through
`i18n.t(lang, key)` — it does **not** use KOReader's gettext `_()`,
because the plugin's custom strings are not in KOReader's translation
catalog and `_()` would return English for all of them. The rendered
screensaver text goes through `font.transliterate`, which strips
accents (é → E) and romanises Greek/Cyrillic (Θ → TH, Ж → ZH), because
the bitmap font has no glyphs for them. See [i18n](api/i18n.md) and
[font5x7](api/font5x7.md).

## Designs

`render.layout(w, cfg)` dispatches on `cfg.design` to one of four
layout functions — `classic` (the original dashboard), `minimal`
(huge temperature, nothing else), `forecast` (the 3-day strip as the
main element), `compact` (dense, two-column details). Each layout
returns the same shape: `{ width, height, elements, overflow }`, and
`render.render` draws whatever elements the layout produced. Adding a
design means adding one layout function + one entry in
`config.DESIGNS` + one name in `i18n` — see
[development](development.md#adding-a-design).

## Failure model

The plugin is written around one promise: **a failed update never
destroys the last good screensaver.** `generate.update` checks the
transport result before decoding, checks the decode before parsing,
checks the parse before rendering, and only writes at the very end —
and the write itself is atomic (`.tmp` + rename) with parent-directory
creation. Every failure path is covered by a test that asserts nothing
was written. Error messages distinguish the stages (network error vs
HTTP status vs bad JSON) so a failure on the device is diagnosable
from the popup alone.
