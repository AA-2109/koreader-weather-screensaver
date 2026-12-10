# KOReader Weather Screensaver

A KOReader plugin that fetches the current weather from
[Open-Meteo](https://open-meteo.com/) (**no API key, free for
non-commercial use**) and saves it as a grayscale PNG you can use as a
KOReader sleep-screen image.

- **Location (default):** Warsaw, Poland — 52.23, 21.01, `Europe/Warsaw`
- **Target device (default):** Kindle Paperwhite 4 — **1072 × 1448**, 300 ppi, 6-inch e-ink
- **Units (default):** °C, km/h · **Language (default):** Polish (`pl`) — 31 European languages, Russian excluded

The image shows the current temperature (big), condition, feels-like
temperature, humidity, wind (+ direction), pressure, cloud cover,
precipitation and wind gusts, plus a 3-day forecast strip
(max/min + precipitation probability). It is rendered with a built-in
5×7 bitmap font and simple geometric weather icons — no font files and
no image libraries needed on the device.

## Screenshots

Sample sleep-screen image (test data — Warsaw, −3 °C, light snow):

![Sample weather screensaver: Warsaw, −3 °C, light snow, 3-day forecast](<img width="536" height="724" alt="4c20e4e0-3d17-4623-800e-b4c1f8d991d7" src="https://github.com/user-attachments/assets/f7b9e3ad-7f46-4f2b-a3b4-01be6de40688" />)

Where to find the plugin in the KOReader menu — it is **not** in the
top-level ≡ menu, it lives directly in the Tools tab:

The submenu screenshot is from desktop KOReader v2026.07.1; on a
Paperwhite 4 the menu paginates the same way. (The Tools-tab
screenshot showing the old “More tools” placement was removed — the
entry no longer lives there.)

> **Status: v0.1, untested on a real device.** All pure logic is unit
> tested (see [Tests](#tests)); the KOReader-only glue
> (`main.lua`, `http_adapter.lua`, `koreader_adapter.lua`) has only been
> syntax-checked and needs a first run on a Paperwhite 4. See
> [WORKLOG.md](WORKLOG.md).


## Designs

Four screensaver layouts, switchable from the menu
(≡ → Tools → Weather Screensaver → Design…):

- **Classic** — the full dashboard: big temperature, condition, details, 3-day forecast.
- **Minimal** — just the location, one big icon, a huge temperature, condition and feels-like.
- **Forecast** — current conditions as a compact header, the 3-day forecast as the main element.
- **Compact** — everything dense on one screen: icon + temperature side by side, detail rows in two columns, smaller forecast strip.

The design is saved with the other settings; changing it takes effect on the next Update.
Design names are translated into all 31 supported languages.

## Install

1. **KOReader on a Kindle Paperwhite 4 requires a jailbreak.**
   This plugin does not jailbreak anything. On a Paperwhite 4, KOReader
   is installed via the usual jailbreak route (see the
   [KOReader wiki / MobileRead forums](https://www.mobileread.com/forums/forumdisplay.php?f=247)
   for the current method for your firmware — methods change with
   firmware versions, so check before you start). After jailbreaking,
   install KOReader, then continue below. If you are not jailbroken,
   stop here: nothing in this repo can help with that step.
2. Copy the folder `weather_screensaver.koplugin/` into KOReader's
   plugins folder on the device, e.g.:
   - Kobo: `/.kobo/koreader/plugins/` (or `.adds/koreader/plugins/`)
   - Kindle: `/mnt/us/koreader/plugins/`
   - Desktop KOReader: `~/.config/koreader/plugins/`
3. Restart KOReader.
4. In KOReader: **≡ → Tools (wrench) →
   Weather Screensaver → Update weather screensaver now**
   (Wi-Fi must be on — KOReader turns it on when needed; if the update
   fails, the plugin tells you and keeps the last good image).
5. Point KOReader at the image: **Settings → Screen → Sleep screen →
   Wallpaper → Custom image / random image folder**, and select the
   folder containing `weather.png` (by default
   `<KOReader data dir>/screensaver/weather.png`; see
   [Configuration](#configuration)). Sleep the device to check.

## Configuration

Location can be changed from the KOReader menu, no file editing
needed: **≡ → Tools → Weather Screensaver →
Set location** — choose **Search city…**, type a city name, and pick
one of the matches (searched through the Open-Meteo Geocoding API,
no API key — e.g. typing “Gdynia” finds Gdynia, Poland with its
coordinates and timezone). Or pick a preset city (Warszawa, Wrocław,
Kraków, Gdańsk, Poznań, Łódź, Berlin, London, Paris, New York) or
choose **Custom location…** and type a name, latitude, longitude and
timezone. The choice is saved in KOReader settings and used by the
next **Update weather screensaver now**. Invalid coordinates are
rejected with a message and the previous location is kept.

Settings are stored in KOReader (`G_reader_settings`, key
`weather_screensaver`). The location is set from the menu (see above);
other settings can be edited in one of these ways:

- **Advanced:** create `weather_screensaver.koplugin/settings.lua`
  next to the plugin returning a Lua table, e.g.:
  ```lua
  return {
      latitude = 52.23,
      longitude = 21.01,
      timezone = "Europe/Warsaw",
      location_name = "Warszawa",
      language = "pl",               -- one of 31 codes: bg, bs, cs, da, de, el, en, es, et, fi, fr, ga, hr, hu, is, it, lt, lv, mk, mt, nb, nl, pl, pt, ro, sk, sl, sq, sr, sv, uk (no Russian)
      temperature_unit = "celsius",  -- "celsius" or "fahrenheit"
      wind_speed_unit = "kmh",       -- "kmh", "ms", "mph" or "kn"
      screen_width = 1072,           -- Paperwhite 4 default
      screen_height = 1448,
      output_path = "weather.png",   -- relative: <data dir>/screensaver/
                                      -- absolute paths are used as-is
      show_daily = true,
  }
  ```
- Or change the defaults in `config.lua` before copying the plugin over.

Note: an advanced `settings.lua` file next to the plugin (see below)
is applied on top of the saved menu settings on every load, so it
overrides a location picked in the menu. Remove it if you want the
menu choice to stick.

Validation: latitude −90…90, longitude −180…180, screen 100…4000 px,
`output_path` must end in `.png`. Invalid values are reported in a
popup and no update is attempted.

## How it works

```
Open-Meteo API  ──►  http_adapter (socket.http/ssl.https + ltn12)
  (no key)           tries rapidjson, then json, then bundled json_min
                     │
                     ▼
               weather.lua  — builds the URL, parses the JSON table
                     │
                     ▼
               render.lua   — layout (auto-fits text) + 5×7 bitmap font
                              + geometric icons → grayscale canvas
                     │
                     ▼
               png.lua      — pure-Lua PNG encoder (8-bit grayscale,
                              DEFLATE stored blocks, CRC32/Adler-32)
                     │
                     ▼
               output.lua   — atomic write: weather.png.tmp → rename
```

- **When it regenerates:** only when you tap **Update weather
  screensaver now** in the menu (v0.1). There is deliberately no
  automatic refresh on sleep yet — the suspend hook is unverified, see
  WORKLOG.md. Re-run the menu action whenever you want fresh weather
  (e.g. once a day, with Wi-Fi on).
- **On failure:** network error, HTTP ≠ 200, malformed JSON or missing
  fields → the update is aborted *before* writing, so the previous
  `weather.png` stays in place and remains a valid screensaver.
- **Privacy:** the request sends only latitude/longitude (+ units and
  timezone) to `api.open-meteo.com`. No API key, no account, no
  personal data.

## Project structure

```
weather_screensaver.koplugin/
├── _meta.lua            # plugin metadata (name/fullname/description)
├── main.lua             # KOReader entry point (menu only — thin glue)
├── locations.lua       # preset cities + custom-location parsing (pure Lua)
├── config.lua           # defaults + validation (pure Lua)
├── weather.lua          # Open-Meteo URL + response parsing (pure Lua)
├── weather_codes.lua    # WMO code → description/icon, en + pl (pure Lua)
├── json_min.lua         # minimal pure-Lua JSON decoder (fallback)
├── png.lua             # pure-Lua grayscale PNG encoder (pure Lua)
├── font5x7.lua          # built-in 5×7 bitmap font (pure Lua)
├── render.lua           # layout + icons + canvas → PNG (pure Lua)
├── output.lua           # atomic file write (pure Lua)
├── generate.lua         # update orchestration, injectable I/O (pure Lua)
├── http_adapter.lua     # KOReader-only HTTP/JSON (UNVERIFIED on device)
└── koreader_adapter.lua # KOReader-only UI/settings/screen (UNVERIFIED)
tests/
├── run_tests.lua        # zero-dependency Lua test runner
├── test_*.lua           # suites (see Tests)
├── gen_sample_png.lua   # renders sample PNGs for the Python check
└── test_png_python.py   # independent PNG validation (stdlib only)
.github/workflows/test.yml
```

## Tests

```sh
lua5.4 tests/run_tests.lua        # 89 Lua tests, must all pass
python3 tests/test_png_python.py  # independent PNG validation (zlib/CRC)
```

Coverage: Open-Meteo parsing (valid / missing fields / API error
object), weather-code mapping (all 29 documented WMO codes, unknown
fallback, 31 languages), PNG encoder (signature, IHDR, grayscale, CRC32 /
Adler-32 against known values, stored-block round-trip incl. >64 KiB,
invalid arguments), layout (no text overflow at 1072×1448, with the
longest Polish descriptions, and at 320×240), config defaults +
validation, atomic output (write / overwrite / failed write preserves
the last good image), and the update flow (network failure, HTTP 500,
malformed JSON and missing fields all write nothing). No network calls
in tests — the fetcher is always mocked.

CI (`.github/workflows/test.yml`) runs both commands on every push/PR.
**Rule: no merge with failing tests.**

## Limitations

- Bitmap font: blocky, non-antialiased; ASCII + Polish letters + ° only.
  Lowercase letters reuse the uppercase glyphs.
- PNGs use DEFLATE *stored* (uncompressed) blocks, so files are large
  (~1.5 MB at 1072×1448). Valid PNG, but not size-optimised.
- No automatic refresh yet (manual menu action only); the menu
  configures the location, other settings still need `settings.lua`
  (see [Configuration](#configuration)).
- KOReader glue (`main.lua`, `http_adapter.lua`,
  `koreader_adapter.lua`) is **unverified on a real device** — see
  WORKLOG.md for exactly what was verified against KOReader source and
  what was not.

## Prior art

[fiksr/dynamicscreensaver.koplugin](https://github.com/fiksr/dynamicscreensaver.koplugin)
— a public KOReader plugin with the same idea (dynamic weather
screensaver via Open-Meteo). Studied as prior art for plugin structure
(`_meta.lua` / `main.lua` / `settings.lua` / `weather.lua` / `view.lua`)
and screensaver handling; this plugin is an original implementation
(pure-Lua PNG encoder + bitmap font, fully unit-tested off-device) and
does not copy its code.

## License

MIT — see [LICENSE](LICENSE).
