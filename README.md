# KOReader Weather Screensaver

A KOReader plugin that fetches the current weather from
[Open-Meteo](https://open-meteo.com/) (**no API key, free for
non-commercial use**) and saves it as a grayscale PNG you can use as a
KOReader sleep-screen image.

- **Location (default):** Warsaw, Poland — 52.23, 21.01, `Europe/Warsaw`
- **Devices:** any KOReader device — Kindle, Kobo, PocketBook. The image
  size is read from the device itself (`Device.screen`, portrait native
  size), and the layout scales to it, so it works on a 600×800 Kindle
  as well as on a 1404×1872 Kobo Elipsa. 1072×1448 (Paperwhite 4) is
  only the fallback when KOReader cannot report a size.
- **Units (default):** °C, km/h
- **Language (default):** Polish (`pl`) — 32 European languages, Russian excluded
- **Design (default):** Classic — 3 layouts to choose from

The image shows the current temperature (big), condition, feels-like
temperature, humidity, wind (+ direction), pressure, cloud cover,
precipitation and wind gusts, plus a 3-day forecast strip
(max/min + precipitation probability). It is rendered with a built-in
5×7 bitmap font and simple geometric weather icons — no font files and
no image libraries needed on the device.

Everything is set from the KOReader menu — no file editing needed:
location (presets, city search or custom coordinates), language and
screensaver design. See [Configuration](#configuration).

## Screenshots

Sample sleep-screen image (test data — Warsaw, −3 °C, light snow):

![Sample weather screensaver: Warsaw, −3 °C, light snow, 3-day forecast](docs/screenshots/sample-screensaver.png)

More examples in the same Classic design, all in
[`docs/screenshots/`](docs/screenshots/):

- [English](docs/screenshots/screensaver-en.png)
- [Polish](docs/screenshots/screensaver-pl.png)
- [Greek](docs/screenshots/screensaver-el.png) — transliterated to Latin
- [Ukrainian](docs/screenshots/screensaver-uk.png) — native Cyrillic
- [Bulgarian](docs/screenshots/screensaver-bg.png) — native Cyrillic
- [Macedonian](docs/screenshots/screensaver-mk.png) — native Cyrillic

Where to find the plugin in the KOReader menu — it is **not** in the
top-level ≡ menu, it lives directly in the Tools tab (≡ → Tools →
Weather Screensaver). On a Paperwhite 4 the Tools list paginates, so
the entry is on page 2, right after the “More tools” row.

![Weather Screensaver submenu in the Tools tab](docs/screenshots/menu-submenu.png)

> **Status: v1.0, untested on a real device.** All pure logic is unit
> tested (see [Tests](#tests)); the menu, location picker, city-search
> dialog, language and design pickers were verified in the desktop
> KOReader emulator (see [WORKLOG.md](WORKLOG.md)), but the live weather
> fetch and the sleep screen on a real Paperwhite 4 still need a first
> run on the device.

## Designs

Three screensaver layouts, switchable from the menu
(≡ → Tools → Weather Screensaver → **Design…**):

- **Classic** — the full dashboard: big temperature, condition, details, 3-day forecast.
- **Minimal** — just the location, one big icon, a huge temperature, condition and feels-like.
- **Forecast** — one big "today" (icon, huge temperature, condition) and a 4-day grid below it, each day taking a quarter of the width.

The design is saved with the other settings; changing it takes effect on the next Update.
Design names are translated into all 32 supported languages.

## Automatic updates

The plugin can update the weather by itself — off by default. Turn it
on from the menu: ≡ → Tools → Weather Screensaver →
**Auto-update… → Automatic updates**. The schedule is set in the
same submenu (**Update schedule…**):

- **Daily at a set time** (default) — once a day at the time set in
  **Update time…** (default 10:00, local device time).
- **Every hour / 6 / 12 / 24 hours** — one attempt per interval.

It updates in exactly two situations, and never in a loop:

1. **On schedule** — but only if the reader is awake and Wi-Fi is
   connected at that moment. If Wi-Fi is off, or the reader is asleep
   when an attempt is due, that attempt is simply skipped: no retry,
   no queue, no catch-up, and the last good image is kept. The next
   attempt is one interval (or one day) later.
2. **When you wake the reader up** — if Wi-Fi is connected and the
   last automatic update is older than the schedule gap (the interval
   in interval mode, otherwise an hour), it updates once so you get
   fresh weather when you start reading.

A failed automatic update never shows a popup and never touches the
last good image — it just waits for the next trigger. Automatic
updates never turn Wi-Fi on or ask you anything; they only run when
Wi-Fi is already connected. **Show current settings** shows whether
auto-update is on, the schedule, the next scheduled update and the
last automatic update.

Note: while the reader sleeps, no code runs — so if it is asleep when
an update is due, the update happens on the next wake-up (if Wi-Fi is
up) or at the next scheduled attempt, not at the due time sharp.

## Language

The plugin speaks 32 European languages — every menu, dialog, popup
and the screensaver itself:

be, bg, bs, cs, da, de, el, en, es, et, fi, fr, ga, hr, hu, is, it, lt,
lv, mk, mt, nb, nl, pl, pt, ro, sk, sl, sq, sr, sv, uk.

Russian is deliberately not included. Change the language from the
menu: ≡ → Tools → Weather Screensaver → **Language…**, pick a language
(the checkmark shows the current one). It applies to the menu the next
time you open it, and to the screensaver on the next Update.

Note on the screensaver text: the 5×7 bitmap font has no glyphs for
accents or Greek, so those are transliterated on the image
(é → E, ü → U, Θ → TH) instead of showing “?”. Cyrillic
(Ukrainian, Bulgarian, Macedonian, Belarusian) has native glyphs in the font. Menus and
dialogs use KOReader's own font and show the native script. Polish
letters keep their proper glyphs.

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

These are all set from the KOReader menu, no file editing needed —
≡ → Tools → Weather Screensaver:

- **Set location…** — choose **Search city…**, type a city name, and
  pick one of the matches (searched through the Open-Meteo Geocoding
  API, no API key — e.g. typing “Gdynia” finds Gdynia, Poland with its
  coordinates and timezone). Or pick a preset city (Warszawa, Wrocław,
  Kraków, Gdańsk, Poznań, Łódź, Berlin, London, Paris, New York) or
  choose **Custom location…** and type a name, latitude, longitude and
  timezone. The choice is saved in KOReader settings and used by the
  next **Update weather screensaver now**. Invalid coordinates are
  rejected with a message and the previous location is kept.
- **Language…** — 32 languages, see [Language](#language).
- **Design…** — Classic / Minimal / Forecast, see
  [Designs](#designs).
- **Auto-update…** — turn **Automatic updates** on or off, and set
  the **Update time…** (default 10:00, local device time). See
  [Automatic updates](#automatic-updates).
- **Show current settings** — shows the current location, timezone,
  size, units, design, auto-update state and time, next and last
  automatic update, and output path.

Settings are stored in KOReader (`G_reader_settings`, key
`weather_screensaver`). Other settings can be edited in one of these
ways:

- **Advanced:** create `weather_screensaver.koplugin/settings.lua`
  next to the plugin returning a Lua table, e.g.:
  ```lua
  return {
      latitude = 52.23,
      longitude = 21.01,
      timezone = "Europe/Warsaw",
      location_name = "Warszawa",
      language = "pl",               -- one of 32 codes: be, bg, bs, cs, da, de, el, en, es, et, fi, fr, ga, hr, hu, is, it, lt, lv, mk, mt, nb, nl, pl, pt, ro, sk, sl, sq, sr, sv, uk (no Russian)
      design = "classic",            -- "classic", "minimal" or "forecast"
      temperature_unit = "celsius",  -- "celsius" or "fahrenheit"
      wind_speed_unit = "kmh",       -- "kmh", "ms", "mph" or "kn"
      screen_width = 0,              -- 0 = auto: read the device screen size
      screen_height = 0,             -- (explicit size wins if both are set;
                                      -- 1072x1448 is the fallback, not a default)
      output_path = "weather.png",   -- relative: <data dir>/screensaver/
                                      -- absolute paths are used as-is
      show_daily = true,
      auto_update = false,           -- automatic updates on/off
      auto_update_time = "10:00",    -- daily update time, HH:MM, local time
      auto_update_interval = 0,      -- 0 = daily at the time above;
                                      -- else every N hours: 1, 6, 12 or 24
  }
  ```
- Or change the defaults in `config.lua` before copying the plugin over.

Note: an advanced `settings.lua` file next to the plugin is applied on
top of the saved menu settings on every load, so it overrides a
location, language or design picked in the menu. Remove it if you want
the menu choices to stick.

Validation: latitude −90…90, longitude −180…180, screen 100…4000 px,
`output_path` must end in `.png`, `language` must be one of the 31
supported codes, `design` must be one of the three names above.
Invalid values are reported in a popup and no update is attempted.

## How it works

```
Open-Meteo API  ──►  http_adapter (socket.http/ssl.https + ltn12)
  (no key)           tries rapidjson, then json, then bundled json_min
                     │
                     ▼
               weather.lua  — builds the URL, parses the JSON table
                     │
                     ▼
               render.lua   — layout for the chosen design (auto-fits
                              text) + 5×7 bitmap font + geometric
                              icons → grayscale canvas
                     │
                     ▼
               png.lua      — pure-Lua PNG encoder (8-bit grayscale,
                              DEFLATE stored blocks, CRC32/Adler-32)
                     │
                     ▼
               output.lua   — atomic write: weather.png.tmp → rename
```

- **When it regenerates:** when you tap **Update weather
  screensaver now** in the menu, or automatically if automatic updates are
  on — once a day at the set time (only while the reader is awake and Wi-Fi
  is connected) or on wake-up, if the last automatic update is more than an
  hour old. See [Automatic updates](#automatic-updates). The resume/suspend
  hook itself is still unverified on a real device, see WORKLOG.md.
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
├── locations.lua        # preset cities + custom-location parsing + city search (pure Lua)
├── i18n.lua             # localisation: 32 languages, English fallback (pure Lua)
├── i18n_west.lua        # translations: de, fr, es, pt, it, nl, ga
├── i18n_north.lua       # translations: da, sv, fi, nb, is, et, lv, lt
├── i18n_central.lua     # translations: cs, sk, hu, ro, hr, sl, sq, bs, sr
├── i18n_east.lua        # translations: be, el, bg, mk, uk, mt
├── config.lua           # defaults + validation (pure Lua)
├── weather.lua          # Open-Meteo URL + response parsing (pure Lua)
├── weather_codes.lua    # WMO code → description/icon, 32 languages (pure Lua)
├── json_min.lua         # minimal pure-Lua JSON decoder (fallback)
├── png.lua             # pure-Lua grayscale PNG encoder (pure Lua)
├── font5x7.lua          # built-in 5×7 bitmap font + transliteration (pure Lua)
├── render.lua           # 3 designs: layout + icons + canvas → PNG (pure Lua)
├── output.lua           # atomic file write (pure Lua)
├── generate.lua         # update orchestration, injectable I/O (pure Lua)
├── autoupdate.lua       # automatic-update time logic (pure Lua)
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
lua5.4 tests/run_tests.lua        # 134 Lua tests, must all pass
python3 tests/test_png_python.py  # independent PNG validation (zlib/CRC)
```

Coverage: Open-Meteo parsing (valid / missing fields / API error
object), weather-code mapping (all 29 documented WMO codes, unknown
fallback, 32 languages), PNG encoder (signature, IHDR, grayscale, CRC32 /
Adler-32 against known values, stored-block round-trip incl. >64 KiB,
invalid arguments), layout (no text overflow at 1072×1448, with the
longest Polish descriptions, and at 320×240 — for every design, in every
language, for every WMO code), designs (all three layouts render and
differ structurally), localisation (every language has every UI string,
label and weather description; English fallback; font transliteration
of diacritics and Greek, native Cyrillic glyphs), config defaults + validation,
atomic output (write / overwrite / failed write preserves
the last good image), and the update flow (network failure, HTTP 500,
malformed JSON and missing fields all write nothing), and automatic
updates (time parsing, next-occurrence calculation, minimum interval,
config validation, menu wiring). No network calls
in tests — the fetcher is always mocked.

CI (`.github/workflows/test.yml`) runs both commands on every push/PR.
**Rule: no merge with failing tests.**

## Limitations

- Bitmap font: blocky, non-antialiased; ASCII + Polish letters + ° and
  Cyrillic have real glyphs, other accented/Greek letters are transliterated
  to Latin on the image (see [Language](#language)). Lowercase letters
  reuse the uppercase glyphs.
- PNGs use DEFLATE *stored* (uncompressed) blocks, so files are large
  (~1.5 MB at 1072×1448). Valid PNG, but not size-optimised.
- Automatic updates run only while the reader is awake; if it is asleep
  at the set time, the update waits for the next wake-up or the next day.
- Translations were written by AI, not native speakers — Irish in
  particular is best-effort and worth a native review.
- KOReader glue (`main.lua`, `http_adapter.lua`,
  `koreader_adapter.lua`) is **unverified on a real device** — the menu,
  location picker, city search, language and design pickers were
  verified in the desktop KOReader emulator; the live fetch on a
  Paperwhite 4 is still untested. See WORKLOG.md for exactly what was
  verified and what was not.

## Prior art

Developer documentation — architecture, API reference for every
module, and how-to recipes (adding a language, a design, a weather
code): [docs/README.md](docs/README.md).

[fiksr/dynamicscreensaver.koplugin](https://github.com/fiksr/dynamicscreensaver.koplugin)
— a public KOReader plugin with the same idea (dynamic weather
screensaver via Open-Meteo). Studied as prior art for plugin structure
(`_meta.lua` / `main.lua` / `settings.lua` / `weather.lua` / `view.lua`)
and screensaver handling; this plugin is an original implementation
(pure-Lua PNG encoder + bitmap font, fully unit-tested off-device) and
does not copy its code.

## License

MIT — see [LICENSE](LICENSE).
