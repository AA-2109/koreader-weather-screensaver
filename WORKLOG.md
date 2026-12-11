# WORKLOG — KOReader Weather Screensaver

## Decisions

- **Pure-Lua core, thin KOReader glue.** All weather parsing, layout,
  rendering and PNG encoding are pure Lua with no KOReader imports, so
  they run (and are tested) on plain Lua 5.4 / LuaJIT. Only `main.lua`,
  `http_adapter.lua` and `koreader_adapter.lua` touch KOReader APIs, and
  every call there is `pcall`-guarded.
- **Pure-Lua PNG encoder with DEFLATE stored blocks** (`png.lua`).
  No external binary, no FFI, no image library on the device. Stored
  blocks are valid PNG (RFC 1950/1951) and decodable everywhere, at the
  cost of file size (~1.5 MB at 1072×1448). Chosen over trying to find
  an unverified KOReader "save Blitbuffer as PNG" API.
- **Built-in 5×7 bitmap font** (`font5x7.lua`) instead of KOReader's
  Font/TextWidget: text widgets render to the screen's Blitbuffer and
  there is no verified public API to save a Blitbuffer as a PNG file.
  Trade-off: blocky, non-antialiased glyphs; ASCII + Polish letters + °
  only; lowercase reuses uppercase glyphs.
- **Atomic writes** (`output.lua`): write `weather.png.tmp`, then
  `os.rename` over `weather.png`. A failed update never touches the
  last good image (pinned by tests in `test_generate.lua`).
- **Manual refresh only in v0.1.** The update runs from the menu
  ("Update weather screensaver now"). No auto-refresh on sleep/start
  yet — see "Unverified" below.
- **Test runner is zero-dependency** (`tests/run_tests.lua`): a tiny
  harness instead of busted/luaunit, so tests run anywhere Lua 5.4
  exists (including CI with a single `apt-get install lua5.4`). The
  Python cross-check (`tests/test_png_python.py`) re-validates PNGs
  with an independent implementation (stdlib `zlib`/`struct`).
- **Lua 5.1 / LuaJIT compatibility:** the plugin code avoids Lua 5.2+
  syntax (`//`, `goto`, `string.pack`, native bitwise ops in source).
  Bit operations go through a shim (`png.lua`): LuaJIT `bit` → `bit32`
  → native operators via `load` (5.3+) → pure-arithmetic fallback.
- **Language default `pl`**, location Warsaw, units °C/km/h, size
  1072×1448 — confirmed by the user 2026-12-08.

## Assumptions

- Kindle Paperwhite 4 = 1072×1448, 300 ppi (per user + KOReader
  screensaver guides; e.g. Kobo Clara HD is also 1072×1448, Libra 2 is
  1264×1680 — the size is configurable, so a wrong assumption only
  costs a settings change).
- KOReader on the Paperwhite 4 is installed via jailbreak; the plugin
  does not and cannot help with jailbreaking. Firmware-specific
  jailbreak methods change over time — README points at MobileRead /
  KOReader wiki instead of naming a method that may be stale.
- Open-Meteo `current` + `daily` variables used here are stable API
  surface (docs at open-meteo.com/en/docs). `is_day` is 1/0.
- KOReader screensaver flow: user points Settings → Screen → Sleep
  screen → Wallpaper at the folder/file containing `weather.png`
  (verified from the KOReader user guide + `frontend/ui/screensaver.lua`
  — `screensaver_dir` setting, `DocumentRegistry:isImageFile`).

## Verified against KOReader source / docs (2026-12-08)

- Plugin shape: `_meta.lua` `{name, fullname, description}` +
  `main.lua` returning a `WidgetContainer:extend{}` class, `init()`
  calling `self.ui.menu:registerToMainMenu(self)`,
  `addToMainMenu(menu_items)` with `sorting_hint` —
  `plugins/hello.koplugin/main.lua` (raw GitHub, master).
- Screensaver settings keys (`screensaver_dir`, `screensaver_type`,
  `screensaver_message`, …), `G_reader_settings:readSetting /
  saveSetting / hasNot / makeFalse`, `Screen:getWidth()/getHeight()`,
  `RenderImage:renderImageFile`, `DocumentRegistry:isImageFile` —
  `frontend/ui/screensaver.lua` (raw GitHub, master).
- HTTP: LuaSocket bundled (`socket.http`, `ltn12`, `socketutil`
  timeouts); `ssl.https` for https; JSON via `rapidjson` (and
  `require("json")` in several third-party plugins) — KOReader plugin
  guides (Tome, KoManga CLAUDE.md), Booklore / LibGlimpse plugin
  sources.
- WMO weather codes: Open-Meteo docs table (all 29 codes in
  `weather_codes.lua`).
- Screensaver folder flow: KOReader user guide ("How can I change the
  screen displayed while sleeping?") + ebookscreensaver guide.

## Unverified on a real device — DO NOT claim otherwise

- `main.lua` / `http_adapter.lua` / `koreader_adapter.lua` have never
  run inside KOReader. They are syntax-checked (`test_syntax.lua`) only.
- Whether `ssl.https` (LuaSec) is present in the Paperwhite 4 KOReader
  build. If it is missing, https fetch fails and the plugin reports it
  (it does not silently fall back to http — Open-Meteo is https-only).
- Whether `rapidjson` or `json` is the correct module name in the
  installed KOReader version. The adapter tries rapidjson → json →
  bundled `json_min.lua`, so a wrong guess degrades gracefully.
- `NetworkMgr` / `Trapper` Wi-Fi gating call shape
  (`koreader_adapter.run_networked`): taken from third-party plugin
  docs, not verified in KOReader source; wrapped in `pcall` with a
  direct-call fallback.
- `DataStorage:getDataDir()` path on Kindle (`/mnt/us/koreader`?) —
  used only to resolve the default output path; absolute
  `output_path` values bypass it entirely.
- No `onSuspend` / auto-refresh hook is implemented: the prior-art
  plugin (below) claims an `onSuspend` hook, but we did not verify the
  event name in KOReader source, so v0.1 refreshes manually. Adding it
  is the first device-testing task.
- Actual rendering quality on e-ink (dithering, contrast of the 5×7
  font at 300 ppi) — needs a look at the real screen.

## Prior art

- `fiksr/dynamicscreensaver.koplugin` (public, MIT) — "Dynamic e-ink
  weather, reading pace, and book cover screensaver for KOReader".
  Studied 2026-12-08 for structure (`_meta.lua` / `main.lua` /
  `settings.lua` / `weather.lua` / `view.lua`) and the Open-Meteo
  no-key approach. Our implementation is original (pure-Lua PNG
  encoder + bitmap font + full off-device test suite) and does not
  copy its code. Notable differences: it renders via KOReader's
  compositor and claims an `onSuspend` hook + book-cover/reading-pace
  dashboard; ours is weather-only, file-based, and manually refreshed.

## Repo / publishing status (2026-12-08)

- Target: new **private** repo `AA-2109/koreader-weather-screensaver`.
- GitHub API creation failed earlier with `403 Resource not accessible
  by integration`; the repo later resolved via GitHub but returns
  **409 "Git Repository is empty"** — no `main` branch exists yet.
- **No push was attempted from here.** First push must create the
  initial `main` branch; the parent agent handles push/PR/merge once
  the user confirms the repo name and the Muse GitHub App is installed
  on it.

## Test results (2026-12-08, this machine)

- `lua5.4 tests/run_tests.lua` — **53 passed, 0 failed**
  (initial run: 51 passed, 2 failed — `weather_codes.describe`
  returned the UNKNOWN table instead of a string; fixed, re-ran green).
- `python3 tests/test_png_python.py` — **passed** (validates
  320×240 and 1072×1448 PNGs: signature, IHDR, chunk CRCs, zlib,
  Adler-32, scanline filters, dark-pixel presence).
  - Initial failure was a wrong test expectation (top-left pixel is
    the black frame bar by design); fixed the test, not the renderer.
- Full-size sample: `full.png` = 1,553,887 bytes at 1072×1448.

## Fixes — degree glyph + footer overlap (2026-12-08)

Two defects spotted on the sample `full.png` (1072×1448, Warsaw −3 °C,
light snow), both fixed locally (not pushed):

- **° rendered as a diamond.** The `°` glyph in `font5x7.lua` was a
  5-row diamond outline (`..#..` / `.#.#.` / `#...#` / `.#.#.` /
  `..#..`). Replaced with a small 4-row ring (`.###.` / `#...#` /
  `#...#` / `.###.`), so it reads as a small circle next to digits.
  Pinned by a test that checks the exact ring pixels (10 dark, hollow
  centre) and the ring inside a rendered `-3°C`.
- **"Open-Meteo" credit overlapped the middle day's temps.** The footer
  sat at a fixed `H-44`, which landed on the middle column's
  `2°C / -3°C` line at 1072×1448. The strip + footer are now anchored
  from the bottom: footer 8 px above the 6 px bottom frame, strip
  10 px above the footer (strip spans `strip_y .. strip_y+152`), and
  only when the strip divider still clears the detail rows by 20 px.
  At 1072×1448 the footer is now at y 1420–1434, 10 px below the last
  precip row (ends 1410). On screens too short for that (e.g. 320×240)
  the legacy positions are kept — the footer there (y 196–210) stays
  clear of the forecast boxes (first day label starts at y 213).
  Pinned by a test asserting the footer box intersects no forecast-day
  box at both 1072×1448 and 320×240, and stays above the bottom frame.
- Re-ran: `lua5.4 tests/run_tests.lua` — **55 passed, 0 failed**
  (53 before + 2 new tests); `python3 tests/test_png_python.py` —
  **passed**. Samples regenerated into `~/workspace/your_files/
  weather-sample/` (`full.png` 1072×1448, `small.png` 320×240, same
  test weather data) and visually checked: ° is a small circle in
  `-3°C`, `-7°C` and all day temps; OPEN-METEO sits below the strip
  with clear space. Note: the 320×240 layout is still cramped in
  general (pre-existing — temp, divider and detail rows overlap each
  other); only the footer-vs-forecast guarantee was in scope here.

## Fixes — LuaSec redirect bug (2026-12-10)

- **Cause:** `http_adapter.lua` passed `redirect = true` in the
  request table to `client.request`. For HTTPS the client is LuaSec
  `ssl.https`, which explicitly rejects that field, so every update
  failed before any network traffic with "Open-Meteo returned HTTP
  redirect not supported". Found in the emulator (KOReader v2026.07.1,
  desktop Linux): the plugin loaded and its menu entry appeared at
  ≡ → Tools → Page 2 → More tools → Weather Screensaver, "Show current
  settings" worked, but "Update weather screensaver now" showed that
  popup and wrote no `weather.png`.
- **Fix (one line):** removed the `redirect` field from the request
  table in `http_adapter.lua`, with a comment noting LuaSec rejects it.
  Plain `socket.http` follows redirects by default, and Open-Meteo
  returns HTTP 200 with 0 redirects (live curl check 2026-12-10), so
  no redirect handling is needed.
- **Regression test:** `tests/test_http_adapter.lua` (4 tests) —
  https fetch passes no redirect field to mocked `ssl.https`, http
  fetch passes none either, mocked LuaSec guard rejecting a redirect
  field, and a source check that no redirect field remains. Registered
  in `tests/run_tests.lua`.
- **Tests:** `lua5.4 tests/run_tests.lua` — **59 passed, 0 failed**
  (55 before + 4 new); `python3 tests/test_png_python.py` — passed.
- **Emulator re-test (run 2, same v2026.07.1 setup, fresh data dir
  `ko-data2`):** the redirect error is GONE — the request now goes out
  — but the update still failed with a different popup, verbatim:
  "Weather update failed: Open-Meteo returned HTTP Broken pipe / Last
  good image was kept." (two attempts, identical). No `weather.png`
  was written. Diagnosis, proven with KOReader's own luajit + bundled
  LuaSec: all TLS from KOReader's stack fails in this VM ("Broken
  pipe", also to example.com), while plain HTTP works and curl reaches
  Open-Meteo with HTTP 200 — the VM routes egress through an
  authenticating HTTP proxy (`hatch-egress-proxy:3128`), which
  LuaSocket/LuaSec ignores, and direct TLS is reset by the sandbox.
  So the live fetch is **NOT verified end-to-end in this emulator**;
  it needs a network without the proxy (real Kindle, or a VM with
  direct internet). Menu entry and "Show current settings" still work
  in run 2. Full report: `emulator-test/TEST-REPORT-v2.md`.
- **No v2 ZIP was packaged** from this run, because the emulator
  re-test did not produce a successful update / `weather.png`.

## Fixes — missing screensaver folder (2026-12-10, real Kindle)

- **Bug reported by Artem on the real device:** "cannot save screensaver
  image, cannot open temp file ./screensaver/weather.png.tmp: No such
  file or directory". This is the first real-device failure after the
  redirect fix — the fetch now works, the render works, but the write
  fails.
- **Cause:** `output.write_png_atomic` opened `<path>.tmp` directly
  without ever creating its parent directory. On a fresh install the
  `screensaver/` folder under the KOReader data dir does not exist, so
  `io.open` fails with ENOENT. The old test suite even pinned this
  behaviour (a write to a missing directory was expected to fail).
- **Fix:** `output.lua` now creates the parent directory before
  opening the temp file (recursive `lfs.mkdir` when available, else
  `mkdir -p` via the shell, stderr silenced; best-effort — if creation
  is impossible the original open error is still reported).
- **Tests:** `test_output.lua` updated — the failed-write test now uses
  a regular file as the parent (creation genuinely impossible, last
  good image still preserved), plus 2 new tests: writing to a missing
  `screensaver/` folder creates it, and writing to several missing
  nested folders creates them. `lua5.4 tests/run_tests.lua` —
  **61 passed, 0 failed** (59 before + 2 new); Python PNG check passed.
- **Not verified end-to-end on a device:** the emulator cannot verify
  the live update (VM egress proxy blocks KOReader TLS, see above), so
  the real-device test is Artem running Update on the Paperwhite after
  installing this version.

## TODO (device testing, in order)

1. Copy `.koplugin` to a jailbroken Paperwhite 4, restart KOReader,
   run "Update weather screensaver now" with Wi-Fi on; check for
   Lua errors (KOReader crash log).
2. Confirm `ssl.https` / `rapidjson` / `json` availability; note which
   decoder actually ran.
3. Set the sleep-screen wallpaper to the output folder; sleep/wake and
   confirm the image shows, is correctly oriented, and readable.
4. Decide on the `onSuspend` hook (verify event name in KOReader
   source first) and/or an "update on start" option.
5. Settings UI for non-location settings (location now has a menu UI,
   see “Location configuration from the menu (2026-12-10)” below).

## Location configuration from the menu (2026-12-10)

- **Request:** configure the location from the KOReader menu (previously
  only `settings.lua` / `config.lua` editing).
- **What was added:** new pure-Lua module `locations.lua` — 10 preset
  cities (Warszawa, Wrocław, Kraków, Gdańsk, Poznań, Łódź, Berlin,
  London, Paris, New York) with coordinates + timezone, plus
  `parse()` for a custom location typed in a dialog (reuses
  `config.validate`, so the menu can never save an invalid location)
  and `apply()` which changes only the four location keys.
  `main.lua` gained a “Set location: <name>” submenu under Weather
  Screensaver: preset entries with a checkmark on the current one,
  and “Custom location…” opening a `MultiInputDialog` (name, latitude,
  longitude, timezone; lat/lon use the number keyboard). The choice is
  saved to `G_reader_settings` (`weather_screensaver` key); “Show
  current settings” now also shows the timezone. Pattern verified
  against KOReader source: `MultiInputDialog` (exporter plugin) and
  `checked_func` menu items (autowarmth plugin).
- **Bug found by a test, fixed:** `locations.parse` initially relied
  on `config.merge` for a non-numeric latitude — merging `nil` over
  the defaults silently kept the default, so `parse("X", "fifty", …)`
  validated. `parse` now rejects non-numeric lat/lon explicitly
  before merging.
- **Tests:** new `tests/test_locations.lua`, 8 tests (presets valid,
  Wrocław values, copy semantics, valid custom parse, out-of-range
  and non-numeric rejection, apply preserves other settings, apply
  rejects invalid). Also fixed the CRC32 test to compare unsigned
  (`% 4294967296`): on LuaJIT bit ops return signed 32-bit ints, so
  the raw value was negative there while the encoded PNG bytes were
  identical — the suite now passes on LuaJIT too, not just lua5.4.
  `luajit tests/run_tests.lua` — **69 passed, 0 failed** (61 before
  + 8 new); Python PNG check passed. lua5.4 was unavailable in this
  session (gone after a VM replacement; user previously declined an
  apt install), so the run used KOReader's bundled LuaJIT.
- **Emulator verification:** in progress (run 3, fresh ko-data3) —
  preset pick, custom dialog, and persistence to be confirmed there.
- **Pushed in 41470ce.** Caveat: a `settings.lua` file next to
  the plugin is applied on top of saved menu settings on every load,
  so it overrides a menu-picked location (noted in README).

## City search (2026-12-10)

- **Request:** search for a city instead of only picking from a list.
- **What was added:** `locations.lua` gained Open-Meteo Geocoding
  search support (same provider as the weather fetch, no API key):
  `search_url(name)` builds
  `https://geocoding-api.open-meteo.com/v1/search?name=…&count=6`,
  with percent-encoding for spaces and Polish letters, and
  `parse_search_results(data)` turns the response into locations
  with a `display` string ("City, Region, Country"). `apply()` was
  tightened to copy only the four location keys, so `display` and
  other search fields never leak into the saved config.
  `main.lua` gained a “Search city…” item at the top of the Set
  location submenu: an `InputDialog` for the city name, then the
  search runs under the same Wi-Fi gating as Update
  (`run_networked`), and matches are shown in a `ButtonDialog`
  (“Choose a city”) — tapping one saves it via `setLocation`.
  No matches and network/parse failures are reported in a popup and
  keep the previous location.
- **Verified live first:** the Geocoding API was checked with curl —
  "Wrocław" returns Wroclaw 51.10286, 17.03006, Europe/Warsaw,
  Poland / Lower Silesia (plus Wrocławki, Wrocławice), and a nonsense
  query returns no `results` key.
- **Tests:** 4 new tests in `test_locations.lua` (search URL
  encoding/count, result parsing with display names, no-matches and
  malformed responses, `apply` ignoring extra fields).
  `luajit tests/run_tests.lua` — **73 passed, 0 failed** (69 before
  + 4 new); Python PNG check passed.
- **Emulator verification:** not yet run for the search flow — the
  preset/custom emulator run was still in progress when search was
  added, and a second run must wait for the same Xvfb/KOReader
  setup to be free. Note: the emulator's VM proxy blocks KOReader
  TLS, so the live search on the emulator is expected to fail with
  the same "Broken pipe" as Update; the real-device test is Artem
  searching on the Paperwhite.
- **Pushed in 41470ce.**

## Menu placement: directly in Tools, not More tools (2026-12-10)

- **Request:** make the plugin appear higher in the menu in Tools,
  not in More tools.
- **What changed:** `sorting_hint` in `main.lua` from `"more_tools"`
  to `"tools"`. Verified against KOReader source
  (`frontend/ui/menusorter.lua`, `reader_menu_order.lua`): a
  `sorting_hint` names the menu section the entry is appended to —
  `"more_tools"` is the nested submenu at the bottom of the Tools
  tab, `"tools"` is the Tools tab's own list. KOReader appends
  hinted entries at the end of that list, so there is no way to pin
  it to the very top of Tools via `sorting_hint`; it now sits
  directly in Tools (after the "More tools ▸" row), one level up
  from before, instead of nested inside More tools.
- **Tests:** new test in `test_syntax.lua` asserting
  `sorting_hint = "tools"` and no `"more_tools"` hint; `locations.lua`
  was also added to the syntax-test file list (it had been missed).
  `luajit tests/run_tests.lua` — **74 passed, 0 failed** (73 before
  + 1 new); Python PNG check passed.
- **README:** Install/Configuration paths updated to
  ≡ → Tools → Weather Screensaver; the Tools-tab screenshot showing
  the old More-tools placement was removed from the Screenshots
  section (submenu screenshot kept).
- **Emulator verification:** run 4 in progress (fresh ko-data4) —
  Tools-tab placement and the city-search flow to be confirmed there.
  Run 3 (below) used the old placement, so its preset/custom
  results stand but the new placement was not verified there.

## Emulator run 3 — location config (2026-12-10)

- Setup: KOReader v2026.07.1 desktop, Xvfb, fresh ko-data3, plugin
  copied and `diff -r` identical at copy time (14 files). Report:
  `emulator-test/TEST-REPORT-v3.md`.
- **Preset pick persists — YES.** All 10 presets listed; picking
  Wrocław showed "Location set to Wrocław (51.11, 17.04)" and
  "Show current settings" showed Wrocław (51.11, 17.04),
  Europe/Warsaw; checkmark moved and submenu label updated to
  "Set location: Wrocław ▸".
- **Custom dialog saves — YES.** MultiInputDialog pre-filled with
  the current location; saving Kraków (50.06, 19.94, Europe/Warsaw)
  showed the confirmation and settings reflected it.
- **Persistence to disk — YES.** After a clean exit,
  `ko-data3/settings.reader.lua` contains `weather_screensaver`
  with latitude 50.06, location_name "Kraków", longitude 19.94,
  timezone "Europe/Warsaw" (settings only flush on clean exit).
- **Update unchanged:** with Kraków set, Update failed with the
  known VM proxy "Broken pipe", no `weather.png` written — not a
  location-feature failure.
- **Scope:** this run tested presets + custom only; the city-search
  feature was added mid-run and not re-copied, and the run used the
  old `more_tools` placement.
- **Pushed in 41470ce.**

## Emulator run 4 — Tools placement + city search (2026-12-10)

- Setup: KOReader v2026.07.1 desktop, Xvfb, fresh ko-data4, plugin
  copied and `diff -r` identical (14 files). Report:
  `emulator-test/TEST-REPORT-v4.md`.
- **Tools-tab placement — CONFIRMED.** New path is ≡ → Tools →
  Page 2 of 2 → "Weather Screensaver ▸", directly in the Tools
  list immediately after the "More tools ▸" row, not under More
  tools. It is on page 2, not page 1, because `sorting_hint =
  "tools"` appends the entry at the end of the Tools section and
  the list paginates — as expected from the KOReader source.
- **Search dialog — opens and accepts input.** "Search city" title,
  "e.g. Gdynia" hint, Cancel/Search buttons; "Gdynia" typed in
  correctly.
- **Real bug found — misleading search error (FIXED).** Tapping
  Search in the emulator showed "City search failed: search
  response was not a JSON object". The cause was the known VM-proxy
  TLS block, but the popup blamed the JSON: `http_adapter.fetch()`
  returns a non-nil (empty) body even on a non-200 response, and
  `runCitySearch` decoded before checking `code`/`err`, while
  `generate.update` checks the transport result first. Fix: new
  pure function `locations.handle_search_response(body, code, err,
  decode_fn)` that checks `not body` and `code ~= 200` before
  decoding, used by `runCitySearch`; regression test added (fetch
  failure now reports "network error: Broken pipe", HTTP 500
  reports "Open-Meteo returned HTTP 500"). The search flow
  end-to-end (picking a result) still needs a real Kindle; the
  Geocoding API itself was verified live via curl.
- **Failed search leaves the location unchanged — YES.** Settings
  afterwards still showed Warszawa (52.23, 21.01), Europe/Warsaw.
- **No errors or crashes:** only the known cosmetic PluginLoader
  warning; clean exit, no `crash.log`.
- **Pushed in 41470ce.**

## Localisation — 31 European languages, no Russian (2026-12-10, pushed in d7471a0)

- Artem asked to localise the plugin to all European languages except Russian.
- New `i18n.lua` module + 4 group files (`i18n_west.lua`: de, fr, es, pt, it, nl, ga;
  `i18n_north.lua`: da, sv, fi, nb, is, et, lv, lt; `i18n_central.lua`: cs, sk, hu, ro,
  hr, sl, sq, bs, sr (Latin script); `i18n_east.lua`: el, bg, mk, uk, mt). English and
  Polish are bundled in `i18n.lua` itself. Every language provides the same 39 UI
  strings, 7 screensaver labels and 29 WMO weather descriptions + "unknown"; English
  is the fallback for any missing string.
- `config.lua` now accepts all 31 codes and rejects `ru`/`xx`. `weather_codes.describe`
  and `render.lua` labels use `i18n`; `main.lua` no longer uses KOReader gettext `_()`
  (plugin strings are not in KOReader's catalog) — all menu/dialog/message strings go
  through `i18n.t(cfg.language, key)`.
- New menu item **Language…** under Weather Screensaver lists all 31 languages with
  a checkmark on the current one; picking one saves it via `G_reader_settings`.
- Font: `font5x7.lua` gained `font.transliterate()` — Latin diacritics lose the accent
  (é → E), Greek and Cyrillic are romanised (Θ → TH, Ж → ZH, Щ → SHCH), Polish glyphs
  are kept. Without it, French/German/Greek/etc. screensaver text would render as "?".
  UI strings in menus/dialogs stay in native script (KOReader's UI font renders them).
- Caveats: translations were written by AI translators (4 parallel subagents), not
  native speakers — Irish (ga) weather vocabulary in particular is best-effort and
  should be reviewed by a native speaker. Serbian uses Latin script.
- Tests: new `tests/test_i18n.lua` (completeness for all 31 languages, fallback,
  config acceptance/rejection, transliteration, layout no-overflow for every language
  × every WMO code). **83 passed, 0 failed** on KOReader LuaJIT; Python PNG check
  passed. A German sample PNG was rendered and checked visually: "LEICHTER SCHNEEFALL",
  "GEFUHLT -7°C", labels LUFTFEUCHTIGKEIT / LUFTDRUCK / BEWOLKUNG / NIEDERSCHLAG /
  WINDBOEN — no "?" glyphs.
- Pushed in d7471a0; not yet verified in the emulator menu (Language submenu)
  or on a real Paperwhite.

## Screensaver designs (2026-12-10, pushed in 7a52fc6)

- Artem asked for a way to choose a screensaver design.
- Four designs, `config.design` (default `classic`): classic (the existing dashboard,
  unchanged), minimal (location + date, big icon, huge temperature, condition, feels-like;
  no details, no forecast), forecast (current conditions as a compact header, the 3-day
  strip as the main element, detail rows below), compact (icon + temperature side by
  side, detail rows in two columns, smaller daily strip).
- Menu: ≡ → Tools → Weather Screensaver → Design… with a checkmark on the current
  design; `setDesign()` saves via `G_reader_settings` like `setLanguage()`. "Show
  current settings" now also shows the design. Design names are localised: 5 new i18n
  keys (design_menu + 4 names) added to EN/pl in `i18n.lua` and to all 31 languages
  by 4 translator subagents.
- Tests: new `tests/test_design.lua` — config validation, all design names translated,
  no overflow at 1072x1448 and 320x240, layouts differ structurally, no overflow for
  every design × every language × every WMO code. **89 passed, 0 failed** on KOReader
  LuaJIT; Python PNG check passed (via LUA=luajit, since lua5.4 is gone after a VM
  replacement). Sample PNGs for all four designs rendered and checked visually:
  minimal is clean and huge, forecast puts the 3-day strip in the middle, compact fits
  everything densely — no "?" glyphs, no overflow.
- Emulator run 5 (TEST-REPORT-v5.md) — Design submenu VERIFIED on desktop KOReader
  v2026.07.1, fresh ko-data5. Plugin loaded cleanly (only the known PluginLoader
  warning, no crash.log). Menu path ≡ → Tools → Page 2 → "Pogoda na wygaszaczu ▸"
  (Polish plugin title, KOReader UI itself English). Design submenu shows
  "Wygląd… ▸" with ☑ Klasyczny, ☐ Minimalny, ☐ Prognoza, ☐ Kompaktowy.
  Picking Minimalny moved the checkmark and "Show current settings" showed
  "Wygląd: Minimalny". Picking Prognoza then persisted to disk:
  ko-data5/settings.reader.lua contains ["design"] = "forecast" after a clean
  exit. No live Update attempted (known VM proxy TLS block). Pushed in 7a52fc6
  to GitHub.

## README rewrite (2026-12-10, pushed in d27514a)

- Artem asked for a full README update to reflect all new features.
- README.md rewritten: header bullets now list language (31, no Russian) and design
  (Classic default, 4 layouts); new Language section (full language list, how to
  change, transliteration note for the bitmap font); Designs section kept and linked
  from Configuration; Configuration rewritten around the menu (Set location…, Language…,
  Design…, Show current settings) with `design` added to the settings.lua example and
  validation; How it works notes the design layout step; Project structure lists
  i18n.lua / i18n_*.lua, test_i18n.lua and test_design.lua; Tests section updated to
  89 tests with design/localisation/transliteration coverage; Limitations updated
  (transliteration, AI-written translations, emulator vs real-device verification).
  Artem's user-attachments sample image link was kept as-is. Tests still 89/0.

## Developer documentation (2026-12-10, pushed in 5996301)

- Artem asked for full documentation for every file and method, in docs/, with
  examples for other developers.
- New `docs/`: `README.md` (index), `architecture.md` (two-layer design, data flow,
  failure model), `development.md` (tests, sample PNGs, emulator, recipes for adding
  a language/design/weather code/menu item), and `docs/api/` with one page per
  module: main, koreader-adapter, meta, config, locations, i18n, weather,
  weather-codes, json-min, http-adapter, render, font5x7, png, output, generate
  (15 pages, ~4,800 lines). Written by 5 subagents in parallel, each verifying its
  examples against the code with LuaJIT. Main README now links to docs/README.md.
- Verification by the main agent: 102 documented function headings cross-checked
  against the source — all exist; 41 runnable Lua examples in the Examples sections
  all parse with LuaJIT; the 37 other ```lua blocks that failed a naive parse check
  are signature/value fragments by design (e.g. `weather.build_url(cfg) --> string`),
  not runnable code. Docs index links all resolve.
- Real bug found while writing the docs: the "dialog unavailable" / search-failure
  popups in main.lua called T(cfg, ...) in functions that never define cfg, so they
  silently fell back to English. FIXED: T now also accepts a language-code string,
  new WeatherScreensaver:lang() method reads the language from saved settings, and
  the 6 affected calls use T(self:lang(), ...). Regression test added in
  test_syntax.lua. Tests now 90 passed, 0 failed. docs/api/main.md updated for the
  fix (T signature + lang() + corrected caveat).
- Pushed in 5996301.

## Automatic updates (2026-12-10, pushed in c0887fd5)

- Artem asked for a toggle that updates weather automatically, only if the reader
  is used or Wi-Fi is connected, with no endless retry loop, and — when Wi-Fi is
  up but the reader is not used — once a day at a configurable time (e.g. 10:00).
- Design, verified against KOReader source (not guessed):
  * Resume/Suspend handlers follow plugins/autowarmth.koplugin (self.onResume /
    self.onSuspend assigned in init, nilled when disabled).
  * Daily timer via UIManager:scheduleIn / unschedule, following
    plugins/autosuspend.koplugin; on suspend the timer is unscheduled, on resume
    the schedule is rebuilt (the set time may have passed while asleep).
  * Wi-Fi gate is NetworkMgr:isWifiOn() + isConnected() from require("ui/network/manager")
    (the path autosuspend/newsdownloader/calibre use) — silent, never turns Wi-Fi
    on or prompts. Found while doing this that koreader_adapter.run_networked used
    the wrong require path "ui/networkmgr" and always fell back to a direct call;
    fixed to "ui/network/manager".
  * isOnline() does a DNS probe (canResolveHostnames), so the gate uses isConnected()
    instead and lets the fetch itself fail gracefully.
- New pure module autoupdate.lua: parse_time / format_time / seconds_until_next /
  next_update_at / should_update (MIN_INTERVAL_S = 3600, DEFAULT_TIME = "10:00").
  Triggers: (1) daily timer at auto_update_time — if Wi-Fi is off or the device is
  asleep, that day is skipped, no retry, no catch-up; (2) on resume, if Wi-Fi is up
  and last_auto_update is > 1 h old. Timer is rescheduled BEFORE the update attempt,
  so a failure never loses tomorrow's update. maybeAutoUpdate is silent (no popups).
- config: auto_update (default false), auto_update_time ("10:00", normalised to HH:MM),
  last_auto_update (unix ts, default 0).
- main.lua: setEventHandlers / scheduleAutoUpdate / unscheduleAutoUpdate /
  _onAutoUpdateTimer / _onResume / _onSuspend / maybeAutoUpdate / performUpdate
  (shared by manual + auto updates; updateNow refactored onto it) / setAutoUpdate /
  setAutoUpdateTimeDialog (InputDialog, prefilled, validates HH:MM). Menu: Auto-update…
  submenu (Automatic updates toggle + Update time…). Show current settings now shows
  auto-update on/off, time, next update and last automatic update.
- i18n: 14 new UI keys (auto_update_*), translated into all 31 languages by 4
  translator subagents (west/north/central/east), each verified against LuaJIT;
  UI_KEYS now 58. Irish best-effort as before.
- Bug found by tests, fixed: config.validate read parse_time's second return as the
  error — but on success the second return is the minute (0 is truthy in Lua), so
  every config was rejected with error "0". Same two-value-return trap in the time
  dialog (error message would have been nil). Both fixed to check the first return.
- Also fixed the same T(cfg, ...) English-fallback bug class in showSearchResults /
  searchCity dialog titles and buttons (cfg undefined there too); regression test
  extended to cover choose_city / search_city_title / search_hint.
- Tests: new tests/test_autoupdate.lua (10 tests) + syntax tests for the wiring;
  101 passed, 0 failed; Python PNG check passed.
- Emulator run 6 (2026-12-10, TEST-REPORT-v6.md): auto-update verified in the desktop
  emulator, fresh ko-data6, 20 plugin files (autoupdate.lua added). All 7 steps passed:
  loads cleanly (only the cosmetic PluginLoader warning); menu shows
  "Aktualizacja automatyczna…" with unchecked "Aktualizacje automatyczne" and
  "Godzina aktualizacji… 10:00"; toggle on + time set to 19:42 (2 min ahead) with
  confirmation popup; settings show auto-update on, time 19:42, next update
  2026-12-10 19:42, last update "—"; scheduled time passed with no Wi-Fi — no popup,
  no weather.png written, next update moved to 2026-12-11 19:42 (silent skip, no loop);
  bad time "25:00" shows an error and keeps 19:42; toggle off persists to disk
  (auto_update = false, auto_update_time = "19:42", last_auto_update = 0).
  Two cosmetic notes fixed after the run: the bad-time popup repeated the format
  instruction twice (Polish key + raw English parse error) — now shows the key only;
  the time hint was an invisible placeholder under the prefilled value — now also a
  visible description above the field. Not testable in the emulator: a successful
  scheduled update with Wi-Fi on, and the on-resume trigger (no suspend/resume on
  desktop) — both need a real device. Harness note: click.py synthetic clicks are
  ignored by KOReader/SDL, use xdotool; Ctrl+A does not select-all in InputDialog.
- PUSHED 2026-12-10 in commit c0887fd570d4b0ca58d3c34e819115cb8b520473
  ("Add automatic updates: daily timer + on-resume, Wi-Fi only, silent (101
  passed)", 61 files, verified head). Tests re-verified before push: 101
  passed, 0 failed, Python PNG check passed. Remote head before push was
  5996301, matching the sync record — no remote divergence.

## Universal screen size (2026-12-10, pushed in 9787999)

- Artem asked to make the screensaver universal across devices (Kobo,
  Kindle, any model) and whether KOReader has an API for the screen
  size — yes: `Device.screen:getScreenWidth()/getScreenHeight()`
  (native, rotation-independent, `ffi/framebuffer.lua`) and the
  rotation-aware `getWidth()/getHeight()`. Verified against the bundled
  KOReader v2026.07.1 source. KOReader also forces portrait for image
  screensavers (`ui/screensaver.lua`: `modeExpectsPortrait()` is true
  for cover/random_image, `show()` calls
  `setRotationMode(DEVICE_ROTATED_UPRIGHT)` when in landscape), so the
  PNG must be portrait in native orientation. `Device.screen:getDPI()`
  exists too, but a pixel-matched PNG needs pixel size, not DPI;
  KOReader's own `scaleBySize()` scales by `min(w,h)/600`, the same
  proportional idea used here.
- What was already universal, and what was not: `getConfig()` already
  overrode the stored size with `Device.screen:getWidth()/getHeight()`
  at update time, but the *layout* used fixed pixel gaps and font
  scales (classic forecast strip fell below the fold on small screens,
  everything looked sparse on big ones), and an explicit size in
  `settings.lua` was silently ignored (unconditional override).
- Changes:
  * `config.lua`: defaults are now `screen_width = 0, screen_height = 0`
    (0 = auto); validation accepts 0 or 100..4000, and rejects exactly
    one of them being 0. New `config.resolve_screen_size(cfg, dev_w,
    dev_h)`: explicit size wins, else device size, else the 1072x1448
    fallback. `LEGACY_DEFAULT_WIDTH/HEIGHT = 1072/1448`.
  * `koreader_adapter.lua`: `screen_size()` now prefers
    `getScreenWidth()/getScreenHeight()`, falls back to
    `getWidth()/getHeight()`, normalises both to portrait
    (w = min, h = max), validates positive numbers, else the fallbacks.
    `load_settings()` migrates a stored 1072x1448 (the pre-universal
    default) to auto (0,0) after both merges; an explicit size must
    differ from 1072x1448 to survive. `main.lua getConfig()` now
    resolves via `config.resolve_screen_size()`.
  * `render.lua`: new `render.unit(cfg)` = smaller screen side / 1072,
    clamped to [0.25, 2] (1 at 1072x1448, ~0.56 at 600x800, ~1.31 at
    1404x1872); fixed gaps and font scales go through `px(n, u)` /
    `sc(s, u)` in classic, minimal, forecast, compact, daily strip and
    the frame (6 px at u == 1). The classic 320x240 fallback keeps the
    absolute `H - 44` footer: scaling that value pushed the footer into
    the strip's icons (found by the footer-overlap test, fixed before
    the run).
  * `Show current settings` already shows the resolved size, no change.
- Tests: **111 passed, 0 failed** (was 101; +10: 2 config, 2 design,
  6 universal), Python PNG check passed. New
  `tests/test_universal.lua` (mocked `device` via `package.loaded`):
  native portrait wins over current rotation, landscape native is
  normalised to portrait, rotation-aware getters as fallback, no
  device / erroring getters / zero sizes fall back, stored 1072x1448
  migrates to auto while explicit sizes stay, getConfig wiring.
  `tests/test_design.lua` gained a real-device matrix: 600x800,
  758x1024, 1072x1448, 1264x1680, 1404x1872 × all 4 designs — no
  overflow, every element inside the canvas, classic forecast strip
  fully on screen — plus a scale-growth test (classic temp scale 7 at
  600x800, 12 at 1072x1448, 16 at 1404x1872). Existing tests updated
  for the 0,0 defaults (explicit sizes where a concrete size is
  needed; `test_i18n` no-overflow loop now uses 1072x1448).
- Sample PNGs rendered and checked visually: classic 600x800 and
  1404x1872, compact + forecast 600x800, minimal 1072x1448, compact
  1404x1872 — all clean, no overflow, no clipped values (the compact
  right-column "18 KM/H W" that looked clipped in the viewer was
  verified numerically: values end at x = 569, the 31 px right margin).
  All 12 renders (4 designs × 600x800, 1072x1448, 1404x1872) were sent
  to Artem in chat and saved to `~/workspace/your_files/screensaver-examples/`.
  Note: compact leaves the bottom half of tall screens empty — content
  is dense at the top by design; Artem was offered a vertical stretch.
- Emulator run 7 (TEST-REPORT-v7.md) VERIFIED on desktop KOReader
  v2026.07.1, fresh ko-data7: loads cleanly (only the known
  PluginLoader warning, no crash.log, exit 0). Settings showed
  `Rozmiar: 600x800` at the default window — correct, because the
  KOReader SDL window is 600x800 centred in the 1280x800 Xvfb screen
  (framebuffer log + xdotool geometry prove it; the brief's 800x1280
  expectation assumed the window was 1280x800). After resizing the
  window to 1280x800 landscape, settings showed `Rozmiar: 800x1280`
  — landscape native size portrait-normalised, exactly as specified.
  Never showed un-normalised 1280x800 or the old 1072x1448 default.
  Design pick (Minimalny) moved the checkmark, settings showed
  `Wygląd: Minimalny`, size unchanged. After a clean exit,
  `settings.reader.lua` has `screen_width = 0, screen_height = 0`
  (auto) and `design = "minimal"`. Not tested in the emulator: a live
  Update producing a real weather.png at the detected size (VM proxy
  blocks KOReader TLS) — the size value in settings is verified, the
  render at that size is covered by unit tests + sample PNGs.
- Docs updated: README (Devices bullet, settings.lua example 0/auto,
  tests 111), docs/api/config.md (0/auto, resolve_screen_size),
  koreader-adapter.md (screen_size, legacy migration),
  render.md (render.unit, device-size matrix), main.md (getConfig).
- Pushed in 9787999.

## Forecast and compact redesign (2026-12-10, pushed in 9787999)

- Artem said the 3rd (forecast) and 4th (compact) designs look bad.
  Both packed all content into the top half and left the bottom ~40%
  of the screen empty: forecast had an orphaned feels-like line
  floating under the hero and a small strip in the middle; compact
  split the details into two columns, which halved their height, and
  its small strip ended mid-screen. He offered: delete them or fix
  them — fixed, not deleted.
- Forecast (new): hero is bigger (icon 28% of width, temp scale 10,
  condition 4, feels-like 3 directly under the condition, inside the
  hero block); the 3-day strip is now really the main element (icons
  160 px, date 4, temps 5, precip 4); detail rows are scale 3,
  spread over the band between the strip and the footer.
- Compact (new): hero is bigger (icon 28%, temp scale 11, condition
  4, feels-like 3 added — it had none); the details are now ONE
  column of 6 rows (scale 3) spread down the screen; the strip is
  anchored at the bottom (icons 110 px, date 3, temps 4, precip 3).
  The two-column detail layout was the flaw — it halved the details'
  height and created the void.
- Shared helper `spread_detail_rows(ctx, rows, band_top, band_bottom,
  scale, max_pitch)` in render.lua: even pitch across the band,
  capped so a few rows do not stretch absurdly on tall screens,
  block centred in the band, rows that still do not fit on short
  screens are dropped (never drawn past the band).
- Tests: **112 passed, 0 failed** (was 111; +1 new regression test in
  test_design.lua: forecast/compact content must end in the bottom
  quarter of the screen at 1072x1448, forecast strip icons bigger
  than compact's and >= 140 px, compact detail labels share one x).
  Python PNG check passed. Existing matrix test (5 sizes x 4
  designs, no overflow, all elements in canvas) still passes.
- Sample PNGs re-rendered at Kindle size 1072x1448 and checked
  visually: forecast fills the screen (hero, big strip, details to
  the footer); compact fills the screen (hero, spread details, strip
  at the bottom). All 4 designs re-sent to Artem in chat at Kindle
  size only, per his request.
- Docs updated: docs/api/render.md (layout_forecast, layout_compact);
  README test count 111 -> 112.
- Pushed in 9787999.

## Forecast grid + compact deleted (2026-12-10, pushed in 9787999)

- Artem still did not like the 3rd design and told me to delete the
  4th entirely: forecast becomes a 5-day icon grid — one big "today"
  plus 4 days below, each taking 1/4 of the width; compact is gone.
- Forecast (rewritten): header, then today big and centred (icon
  34% of the width, temperature scale 14, condition 5, feels-like
  3), then a divider and the 4-day grid anchored at the bottom
  (date scale 4, icons 140 px, temps scale 4, precip scale 3).
  The hero is positioned relative to the band between the header and
  the grid (icon at 30% of the band, temperature at 60%, icon size
  capped at 45% of the band height), so a short screen cannot push
  the hero into the grid; the feels-like line is dropped when it
  would not fit. `daily_strip` gained optional `first, count`
  arguments — the forecast grid calls it with (2, 4), classic keeps
  the defaults (1, 3).
- The forecast now needs 5 daily entries, so `weather.build_url`
  asks Open-Meteo for `forecast_days=5` (was 3). `parse_response`
  already takes all returned days, no cap. Classic still draws its
  3-day strip from the same data.
- Compact deleted everywhere: `config.DESIGNS`/`VALID_DESIGNS`,
  `render.layout_compact` + dispatch, `design_compact` from
  `i18n.UI_KEYS` and from all 31 languages (base + 4 group files),
  tests, README, docs/api/{config,render,main,i18n,weather} and
  docs/architecture.md. The Design menu is built from
  `config.DESIGNS`, so it now shows 3 items automatically. A stored
  `design = "compact"` from an earlier version is migrated to
  classic in `koreader_adapter.load_settings` (same place as the
  screen-size migration), so an upgrade does not break every Update
  with a bad-config error.
- Grid-collision fix found while checking the render visually: the
  4 temp strings ran the full cell width and touched each other
  ("2°C / -3°C4°C / -1°C"), and the sun's top ray touched the date
  above it. `daily_strip` now fits every cell text to
  `col_w - 16 px` (temps shrink to scale 3 in the quarter columns)
  and the date-to-icon gap grew from 30 to 38 px. New regression
  test asserts >= 8 px between neighbouring temp cells and between
  each icon and the date above it.
- Tests: **114 passed, 0 failed** (was 112; +1 grid-collision test, +1 compact-migration test),
  Python PNG check passed. Sample weather in test_design.lua now
  has 5 daily entries; the structural test asserts the forecast grid
  shows exactly the next 4 days (09.12–12.12) and no detail rows.
- Sample PNGs re-rendered (3 designs × 1072x1448, plus forecast at
  600x800 and 1404x1872) and checked visually: the grid is clean,
  temps separated, sun ray clear of the date. Old compact PNGs
  removed from ~/workspace/your_files/screensaver-examples/.
- Pushed in 9787999.

## Weather icons redrawn (2026-12-10, pushed in 9787999)

- Artem asked how the icons are rendered (pure-Lua vector shapes,
  no image files: WMO code -> 9 keys in weather_codes.lua ->
  render.draw_icon draws circles/lines/rects in black) and then
  said to fix them.
- Fixes, all in `render.draw_icon`:
  * Drizzle and rain are different icons now: drizzle is three short
    vertical dashes, rain is three long slanted streaks. They used to
    share one branch and draw identical lines.
  * Everything scales with `size` now (no fixed pixels): snow dots
    are r = size/24 (were a fixed r = 4, nearly invisible at 365 px),
    the storm bolt is built from size/20 and size/9 offsets (were
    fixed 8/18/38), the sun ray gaps, the fog line spacing and the
    "?" glyph scale too. Partly's little sun now has rays.
  * The cloud itself is unchanged (three overlapping circles + base
    — already fully proportional).
- Tests: **116 passed, 0 failed** (was 114; +2 in test_render.lua:
  drizzle vs rain canvases differ and rain's lines are longer;
  snow-dot and storm-bolt vertical extents grow with size).
  Python PNG check passed (dark pixel count moved slightly, as
  expected — the icons changed).
- Icon catalog re-rendered (icon-catalog.png in
  ~/workspace/your_files/screensaver-examples/) and checked
  visually: drizzle/rain distinct, snow dots visible, bolt bigger,
  partly has rays. All screensaver samples re-rendered with the new
  icons.
- Docs updated: docs/api/render.md (draw_icon).
- Pushed in 9787999.

## Smaller sun (2026-12-10, pushed in 9787999)

- Artem: "Słońce może być trochę mniejsze". The sun disc went from
  radius size/4 (half the icon box wide) to size/5 (40% of the box).
  The 8 rays still reach near the box edge, so only the black disc
  shrank, not the whole icon. The little sun in "partly" was left
  alone (already size/8).
- New regression test pins it: a point at size/4 from the centre,
  between two rays, is white now (was inside the old disc); a point
  inside the new disc is still dark.
- Tests: **117 passed, 0 failed** (was 116). Python PNG check
  passed. Sunny minimal + classic samples rendered to check the hero
  sun visually; catalog and all samples re-rendered.
- Pushed in 9787999.

## Short sun rays (2026-12-10, pushed in 9787999)

- Artem: "Promienie też zmniejsz tak samo jak symbol pomiędzy 25 a C"
  — shorten the rays too, like the small ° ring next to the digits.
- The old rays reached r + half - gap from the centre, sticking out
  past the icon's own bounding box (at hero size the span was ~1.5x
  the nominal size). Rays are now short stubs of length size/10.
  The little sun in "partly" was left alone — its rays were already
  short stubs of the same proportions.
- New regression test pins it: the ray reaches its tip but is gone
  before the box edge.
- Tests: **118 passed, 0 failed** (was 117). Python PNG check
  passed. Catalog, sunny samples and all standard samples
  re-rendered and checked visually.
- Pushed in 9787999.

## Smaller degree sign (2026-12-10, pushed in 9787999)

- Artem: "Symbol stopni Celsius jest za duży". The ° glyph in
  font5x7.lua was a 5x4 ring (10 dark pixels) — as wide as a digit
  and more than half a digit tall at hero scale. It is now a 3x3
  ring (8 dark pixels) at the top of the cell, the smallest ring
  with a visible hole. It shrinks everywhere ° appears (hero
  temperature, feels-like, strip temps) because it is the font
  glyph itself; the character cell width is unchanged, so spacing
  between the digits and C is the same.
- The ° test in test_render.lua was updated to pin the new exact
  pattern (8 dark pixels, 3x3 ring, rows 4-7 empty); the pixel
  checks inside a real "-3°C" string still pass unchanged.
- Tests: **118 passed, 0 failed** (no count change). Python PNG
  check passed (dark pixels 83498 -> 82592, as expected — fewer
  dark pixels from the smaller rings).
- Docs updated: docs/api/font5x7.md.
- Sunny minimal/classic samples re-rendered and checked visually:
  the ° in "25°C" is now a small ring with a visible hole.
- Pushed in 9787999.

## Sun rays slightly longer (2026-12-10, pushed in 9787999)

- Artem: "Trochę zwiększ promienie". Ray length went from size/10
  to size/8 (at hero size 365 px: 36 -> 45 px) — a small bump, the
  rays are still short stubs ending well inside the icon box.
- The ray-length test was updated to the new tip position
  (r + gap + size/8 = 75 at size 200).
- Tests: **118 passed, 0 failed** (no count change). Sunny samples
  and catalog re-rendered and checked visually.
- Pushed in 9787999.

## Documentation cleanup — 3 designs, no compact (2026-12-10, pushed in cbf1010f)

- Artem asked to update the docs and README. After the 9787999
  push, seven stale references were left: README listed Compact in
  the Design menu and "4 designs" in the file tree; docs/api/main.md
  said "the 4 designs"; docs/api/render.md said "one of four
  designs" in two places and had a "The four designs" heading;
  docs/README.md said "Layouts (4 designs)". All fixed to 3
  designs / Classic / Minimal / Forecast. WORKLOG.md history was
  left untouched (it is a log).
- Verified the rest is already current: the README Designs section
  already describes the 5-day grid, docs/api/render.md already
  describes the grid + the new icons (drizzle vs rain, scaling),
  docs/api/weather.md already says forecast_days=5, the Tests
  section already says 118, docs/api/font5x7.md already describes
  the 3x3 ° ring, and docs/architecture.md already says "one of
  three".
- Tests re-run after the edit: **118 passed, 0 failed** (docs-only
  change, no code touched).
- Pushed in cbf1010f.

## End-to-end tests (2026-12-10, pushed in 8b0c67e)

- Artem asked for more tests, including e2e. New file
  `tests/test_e2e.lua` (4 tests), registered in run_tests.lua.
- What it covers, with real components end to end (not stubs):
  canned full Open-Meteo JSON (current + 5 daily days) ->
  generate.update with the real json_min decoder, real
  weather.parse_response, real render.render and the real
  output.write_png_atomic into a real temp directory -> the file is
  read back from disk and verified: PNG signature, IHDR
  width/height, byte-equality with the in-process render, no .tmp
  left behind.
- Tests: (1) full update writes a valid 1072x1448 PNG, info
  temperature "-3°C" and condition "Lekkie opady śniegu"; (2) all 3
  designs x 2 sizes (1072x1448, 600x800) produce correct PNGs;
  (3) failed updates preserve the last good image byte-identical on
  disk (HTTP 500, malformed JSON, network error, API error field),
  then a sunny update recovers and replaces the file; (4) update
  creates a missing nested screensaver folder.
- Device-only parts (KOReader menu, real network, e-ink display)
  are still covered by the emulator runs, not by these tests — the
  file header and docs/development.md say so.
- Docs: docs/development.md (test count 89 -> 122, new e2e
  paragraph) and docs/api/generate.md (e2e pointer in the
  never-writes-on-failure note); README test count 118 -> 122.
- Tests: **122 passed, 0 failed** (was 118; +4 e2e). Python PNG
  check passed.
- Pushed in 8b0c67e.

## README: three more "4 designs" mentions (2026-12-11, pushed in a702d7d)

- Artem spotted that the README still mentioned 4 designs — the
  docs cleanup (cbf1010f) had fixed 7 references but missed three
  differently-worded ones: the header line "Classic — 4 layouts to
  choose from", "design must be one of the four names above" and
  "designs (all four layouts render and differ structurally)".
- All three fixed to 3 / three. A wider sweep (compact, four,
  "4 layouts", "4 designs") now finds nothing in README.md; the
  remaining "four" hits in docs/ are unrelated (four location keys,
  four config string fields, four bit functions).
- Docs-only change, no code touched; tests re-run before the push
  (lua5.4 was back after the overnight reinstall): **122 passed,
  0 failed**, Python PNG check passed.
- Pushed in a702d7d.

## Release v0.2.0 (2026-12-11, preparing)

- Artem asked for a GitHub release of the screensaver: zip + md5sum + sha256sum.
- Version bumped: README status v0.1 -> v0.2.0 (only other v0.1 mentions are
  historical WORKLOG lines, left untouched).
- Note: no create_release tool exists in the GitHub MCP catalog (only
  get_latest_release / get_release_by_tag / list_releases, all read-only), so
  the release object itself cannot be created through the API tools — the zip,
  checksums and release notes are prepared here, and the release is created in
  the GitHub web UI (or via a browser task once logged in).

- Release v0.2.0 prepared 2026-12-11: README status bumped to v0.2.0 and pushed in
  2da8e6bb ("Bump version to v0.2.0 for release (122 passed)", verified head).
  Zip built from the pushed tree: ~/workspace/your_files/koreader-weather-screensaver-v0.2.0.zip
  (61 files, 224,014 bytes; plugin + README + LICENSE + docs text + tests + CI workflow;
  no emulator-test, no screenshot PNGs; integrity verified with testzip).
  MD5 cf078c53552ea059a856ebda744f3ec2,
  SHA256 18fbd51bc2d5f35905e0b3983787c5d23b18d1d6ed669c4d542385ea8f8aea0c.
  Release notes: ~/workspace/your_files/RELEASE-NOTES-v0.2.0.md.
  The GitHub release object itself was NOT created: the GitHub MCP catalog has no
  create_release tool (only read-only get_latest_release / get_release_by_tag /
  list_releases), so it must be created in the GitHub web UI (tag v0.2.0, target main
  @ 2da8e6bb, attach the zip) or via a browser task once logged in.

- Correction 2026-12-11: the "Release v0.2.0" section above was premature — Artem's
  release is v0.1 (tag v0.1, target main @ a702d7d, plugin-only zip + checksum files,
  prepared earlier in ~/workspace/your_files/koreader-release-v0.1/, release to be
  created by Artem himself). The v0.2.0 README status bump was reverted to v0.1 and
  the stray v0.2.0 zip/release-notes files were removed. The v0.1 zip was re-verified
  after the revert: checksums still OK, all 20 plugin files byte-identical to the
  current plugin on disk.

## Native Cyrillic support in the bitmap font (2026-12-11, not yet pushed)

- Artem asked to add Cyrillic support ("add support for Cyrillic, come on") —
  Ukrainian was rendering transliterated ("NEVELIKIY SNIG") instead of native.
- font5x7.lua gained native 5x7 glyphs for the full Cyrillic alphabet used by
  uk / bg / mk (upper- and lowercase; homoglyphs А В Е К М Н О Р С Т Х У І Ј
  reuse the Latin bitmaps, the rest — Б Г Ґ Д Є Ж З И Й Ї Л Љ П Ф Ц Ч Ш Щ Ъ Ы
  Ь Э Ю Я Ѓ Ѕ Њ Ќ Џ — are drawn for the grid). Lowercase maps to uppercase via
  glyph_for (Lua string.upper is ASCII-only). New font.has_glyph(char) helper
  for tests. font.transliterate now keeps anything glyph_for can draw, so
  Cyrillic passes through unchanged and only Greek still romanises; the
  Cyrillic TRANSLIT entries are dormant fallback. Each Cyrillic letter now
  counts as 1 character of width (Щ was 4 as "SHCH").
- Tests: new tests/test_cyrillic.lua (6 tests: every upper/lowercase letter has
  a glyph, transliteration keeps Cyrillic, 1:1 width, Greek still romanised,
  no overflow for uk/bg/mk x every WMO code) + the i18n transliteration test
  updated ("Ясно" stays "Ясно"). Suite: 128 passed, 0 failed (was 122).
- Verified visually: uk ("НЕВЕЛИКИЙ СНІГ", "ВІДЧУВАЄТЬСЯ ЯК -7°C"),
  bg ("СЛАБ СНЕГОВАЛЕЖ", "УСЕЩА СЕ -7°C") and mk ("СЛАБ СНЕГ",
  "СЕ ЧУВСТВУВА КАКО -7°C") samples at 1072x1448, no overflow, no "?" glyphs.
  Saved to ~/workspace/your_files/screensaver-examples/ (screensaver-{uk,bg,mk}-cyr.png)
  and to ~/workspace/your_files/screenshots-upload/ as screensaver-{uk,bg,mk}.png.
- Docs updated: docs/api/font5x7.md, README language note, docs/api/i18n.md.
- Pushed 2026-12-11 in b1385286 ("Add native Cyrillic glyphs to the bitmap font (128 passed)", 64 files, verified head).

## Screenshots folder on GitHub (2026-12-11, pushed in 6898261)

- Artem asked for the screenshots folder to be created in the GitHub repo.
  Git does not track empty folders, and the push tooling is text-only (no
  binary PNG upload), so the folder was created with a README.md inside it
  (docs/screenshots/README.md) listing the 8 screenshots and how to upload
  them. The PNG files themselves still need the web UI: open
  docs/screenshots on GitHub, Add file -> Upload files, drop the PNGs from
  ~/workspace/your_files/screenshots-upload/.
- Tests re-run before pushing: 128 passed, 0 failed.

## README screenshots point at docs/screenshots (2026-12-11, pushed in 0c2eaccd)

- Artem uploaded the 8 screenshot PNGs to docs/screenshots/ via the web UI
  (commit d7c0efde "Add files via upload", 2026-12-11). Verified in the repo:
  all 8 files present, sizes matching the local copies byte-for-byte sizes
  (menu-submenu 45,583; sample 17,184; each language sample 1,553,887).
- README Screenshots section updated: the sample image now uses
  docs/screenshots/sample-screensaver.png (replacing Artem's
  user-attachments link), the six language samples are linked from
  docs/screenshots/, and the menu-submenu image is back (its file now
  exists in the repo — the broken link Artem removed earlier is fixed by
  the upload, not by reintroducing a dead path).
- Tests re-run before pushing: 128 passed, 0 failed. Head before push was
  d7c0efde, matching the sync record.

## Release v0.1 rebuilt (2026-12-11, not yet created on GitHub)

- Artem asked to prepare the release again. The earlier v0.1 zip (built from
  a702d7d) was stale: font5x7.lua gained native Cyrillic glyphs since then.
- Rebuilt from current main (0c2eaccd, tests 128/0, Python PNG check passed):
  ~/workspace/your_files/koreader-release-v0.1/weather_screensaver.koplugin-v0.1.zip
  (20 Lua files, top-level folder weather_screensaver.koplugin only, 74,038 bytes).
  MD5 582a4dbde56ec0e87087a8f3ad8eee2d,
  SHA256 f76392196be4d7192ca954c72e2999fccd3862dcab0a073754b8dd56a28bd4f1.
  Both checksum files regenerated and self-verified OK; zip integrity verified;
  all 20 files byte-identical to the plugin on disk.
- Release details for Artem (he creates it himself; no password asked):
  tag v0.1, target main @ 0c2eaccd, title v0.1, assets: the zip + SHA256SUMS.txt
  + MD5SUMS.txt.

## Release v0.2 (2026-12-11, not yet created on GitHub)

- Artem corrected the version: the release is v0.2, not v0.1.
- README status bumped v0.1 -> v0.2 and pushed in 259ca6a6 ("Bump version to
  v0.2 for release (128 passed)", verified head; tests 128/0 before pushing).
- Release package rebuilt as v0.2 in ~/workspace/your_files/koreader-release-v0.2/:
  weather_screensaver.koplugin-v0.2.zip (20 Lua files, top-level folder
  weather_screensaver.koplugin only, 74,038 bytes). The plugin code is unchanged
  since the rebuilt v0.1 zip, so the checksums are identical:
  MD5 582a4dbde56ec0e87087a8f3ad8eee2d,
  SHA256 f76392196be4d7192ca954c72e2999fccd3862dcab0a073754b8dd56a28bd4f1.
  Both checksum files regenerated (with the v0.2 filename) and self-verified OK;
  zip integrity verified; all 20 files byte-identical to the plugin on disk.
- The superseded v0.1 release files were trashed (recoverable) to avoid confusion.
- Release details for Artem (he creates it himself; no password asked):
  tag v0.2, target main @ 259ca6a6, title v0.2, assets: the zip + SHA256SUMS.txt
  + MD5SUMS.txt.

## Belarusian language support (2026-12-11, pushed in 2f6b6e6f)

- Artem asked to add Belarusian. New `be` table in i18n_east.lua (full UI
  keys, labels, 29 WMO codes + unknown, AI-written like the other 31);
  registered in i18n.LANGUAGES (now 32 languages) and config
  VALID_LANGUAGES; Russian stays excluded.
- Font: Belarusian-only letter Ў/ў (U+040E/U+045E) had no glyph — added
  a 5x7 Ў (У with a breve on top), lowercase via lower_map, TRANSLIT
  fallback U. All other Belarusian letters were already covered (Ё, І, Й
  from the uk/ru sets). Verified visually: a "ЎСЁ" location header renders
  the breve correctly; the be sample shows native Cyrillic throughout.
- Tests: test_cyrillic.lua now covers Ў/ў glyphs, be transliteration
  ("Навальніца", "Лёгкая імжа" stay native) and be in the no-overflow
  matrix (all WMO codes); test_i18n.lua counts updated 31 -> 32.
  Suite: 128 passed, 0 failed; Python PNG check passed.
- Docs: all "31 languages" references updated to 32 (README incl. the
  code list and Limitations note, docs/api/i18n.md, main.md, weather.md,
  development.md, README.md index, weather_codes.lua comment);
  docs/api/font5x7.md and the i18n.lua header note now say Cyrillic is
  drawn natively (only Greek still transliterates).
- Sample: ~/workspace/your_files/screensaver-examples/screensaver-be.png
  (+ -small preview) and a copy in ~/workspace/your_files/screenshots-upload/
  for the next GitHub upload round; docs/screenshots/README.md lists it.

## Release v0.2 rebuilt with Belarusian (2026-12-11, not yet created on GitHub)

- After the Belarusian push (2f6b6e6f), Artem asked to rebuild the v0.2
  release so it includes Belarusian. Rebuilt from current main (2f6b6e6f,
  tests 128/0 re-verified): ~/workspace/your_files/koreader-release-v0.2/
  weather_screensaver.koplugin-v0.2.zip (20 Lua files, top-level folder
  weather_screensaver.koplugin only, 75,201 bytes).
  MD5 bf092e966d16267133a149f6cc02bb5e,
  SHA256 a8fef62657addd389573c66a17255e20e1eaef824f7be38bd1b0bb6cf592fdb5.
  Both checksum files regenerated and self-verified OK; zip integrity
  verified; all 20 files byte-identical to the plugin on disk.
- Release target is now main @ 2f6b6e6f (was 259ca6a6).

## Release v0.3 (2026-12-11, not yet created on GitHub)

- Artem corrected the version again: the release is v0.3, not v0.2.
- README status bumped v0.2 -> v0.3 and pushed in 1e0675f9 ("Bump version
  to v0.3 for release (128 passed)", verified head; tests 128/0 before
  pushing; head before push was 2f6b6e6f).
- Release package built as v0.3 in ~/workspace/your_files/koreader-release-v0.3/:
  weather_screensaver.koplugin-v0.3.zip (20 Lua files, top-level folder
  weather_screensaver.koplugin only, 75,201 bytes). The plugin code is
  unchanged since the rebuilt v0.2 zip, so the checksums are identical:
  MD5 bf092e966d16267133a149f6cc02bb5e,
  SHA256 a8fef62657addd389573c66a17255e20e1eaef824f7be38bd1b0bb6cf592fdb5.
  Both checksum files regenerated (with the v0.3 filename) and self-verified
  OK; zip integrity verified; all 20 files byte-identical to the plugin on
  disk.
- The superseded v0.2 release files were trashed (recoverable).
- Release details for Artem (he creates it himself; no password asked):
  tag v0.3, target main @ 1e0675f9, title v0.3, assets: the zip + SHA256SUMS.txt
  + MD5SUMS.txt.

## README/docs brought current (2026-12-11, pushed in 8c99ee28)

- Artem asked to update the README and docs to include the latest changes.
  Audit found these stale bits and fixed them:
  - Test count 122 -> 128 in README.md (Tests section) and
    docs/development.md (Running the tests).
  - README project tree: i18n_east.lua now lists be.
  - docs/api/i18n.md group-file table: i18n_east.lua now lists be
    Belarusian (Cyrillic).
  - docs/development.md "Adding a language" step 3 was pre-Cyrillic
    (said to add letters to TRANSLIT only): now says Cyrillic needs a
    real GLYPHS entry + lower_map + TRANSLIT fallback, Greek still
    transliterates, and to render a sample PNG in the new language.
- Already current from the Belarusian work, verified by sweep (no stale
  "31 languages", v0.1/v0.2 or uk/bg/mk-without-be left): README Language
  section and code list (32, incl. be), Limitations note (Cyrillic has
  real glyphs), i18n.lua/config.lua counts, docs/api/i18n.md (32 codes),
  main.md, weather.md, font5x7.md, weather_codes.lua, README status v0.3.
- NOT changed: the README Screenshots section still lists 6 language
  samples — the Belarusian PNG (screensaver-be.png) is in
  ~/workspace/your_files/screenshots-upload/ but has NOT been uploaded to
  docs/screenshots/ on GitHub yet, so linking it would be a broken link.
  Upload it first, then add the line.
- Tests re-run after the edits: 128 passed, 0 failed.

## Auto-update interval schedules (2026-12-11, pushed in edf1c906)

- Artem asked for an auto-update schedule toggle: every 1 hour or every
  24 hours, trying Wi-Fi and failing silently (keeping the old weather)
  when it is unavailable.
- Implemented: new config `auto_update_interval` (0 = daily at
  `auto_update_time`, the previous behaviour and default; else 1, 6, 12
  or 24 hours — validated in config). Pure logic in autoupdate.lua:
  `INTERVALS_H`, `is_interval`, `interval_seconds`, `next_interval_at`
  (one interval after the last update, or one interval from now when
  overdue/never). main.lua: `scheduleAutoUpdate` schedules one interval
  out in interval mode; `maybeAutoUpdate` uses the interval as the
  minimum gap; timer callback still reschedules first. A missed attempt
  (no Wi-Fi / asleep) is skipped silently with no retry, no queue, no
  catch-up — the next attempt is one interval later; the resume trigger
  still fires when the reader wakes with Wi-Fi and an overdue update.
- Menu: Auto-update… gained an "Update schedule…" submenu (Daily at a
  set time / Every hour / Every 6 hours / Every 12 hours / Every 24
  hours, checkmark on the current one) via new `setAutoUpdateInterval`.
  "Update time…" stays for daily mode. "Show current settings" now
  shows a Schedule line (translated interval name or daily) and the
  next update from `next_interval_at` in interval mode; the Update
  time line only appears in daily mode.
- i18n: 7 new UI keys (schedule, schedule_daily, interval_1h/6h/12h/24h,
  schedule_label) in all 32 languages (AI-written, same convention as
  before); UI_KEYS now 65. The i18n completeness test covers them.
- Tests: 6 new tests in test_autoupdate.lua (is_interval,
  interval_seconds, next_interval_at, interval gap in should_update,
  config accepts/rejects intervals, default 0). Suite: 134 passed,
  0 failed (was 128). Python PNG check passed.
- Docs: README Automatic updates section rewritten for schedules,
  config example gains auto_update_interval, docs/api/autoupdate.md
  (new functions + notes), docs/api/main.md (scheduleAutoUpdate /
  maybeAutoUpdate / setAutoUpdateInterval + the previously missing
  Auto-update… row in the menu table), plus 5 stale "31 supported"
  references fixed to 32 (config.md, weather-codes.md, font5x7.md).
- Emulator run 8 verified the schedule submenu (5 items, Daily checked by
  default), the "Every hour" pick + persistence across restart
  (`auto_update_interval = 1` in settings.reader.lua), the settings display
  in both modes (next update +1h in interval mode, today 10:00 in daily mode;
  "Update time:" correctly hidden in interval mode), the scheduled silent
  attempt at 10:00 (no popup, no crash, no weather.png, last_auto_update
  still 0 — with the caveat that the plugin has no logger calls, so the log
  cannot positively prove the timer fired), and no load errors.
  **Run 8 also found a critical bug: saving a valid time in
  "Update time…" crashed KOReader** (`main.lua:290: bad argument #3 to
  'format_time' (number expected, got nil)`). The dialog callback captured
  only the hour from `parse_time` (`local hour = ...`) and passed an
  undeclared `minute` (nil) to `format_time`. Run 6 missed it because it
  only tested the bad-time rejection ("25:00"), which exits before
  `format_time`. The bug is in the time dialog, which the interval change
  did not rewrite — most likely present since auto-update (c0887fd5).
  Fixed in the "Update time crash" entry below; the v1.0 package was
  rebuilt from the fixed code. See emulator-test/TEST-REPORT-v8.md.

## Release v1.0 (2026-12-11, not yet created on GitHub)

- Artem said the plugin is pretty much done and asked to prepare release 1.0.
- README status bumped v0.3 -> v1.0 and pushed in 7ac2257c ("Bump version
  to v1.0 for release (134 passed)", verified head; tests 134/0 + Python
  PNG check before pushing; head before push was edf1c906). Also fixed two
  stale "128 Lua tests" references to 134 (README Tests section,
  docs/development.md) in the same commit, and updated the interval-schedule
  WORKLOG entry with the run 8 emulator results.
- Emulator run 8 (report in emulator-test/TEST-REPORT-v8.md): schedule
  submenu, interval pick + persistence, settings display in both modes all
  verified; no load errors, no crashes, no bug found in the interval feature.
  The 10:00 daily-timer silent-attempt check was still pending when the
  report was written (session 3 was idle-waiting for the timer).
- Release package built as v1.0 in ~/workspace/your_files/koreader-release-v1.0/:
  weather_screensaver.koplugin-v1.0.zip (20 Lua files, top-level folder
  weather_screensaver.koplugin only, 79,069 bytes). First zip attempt stored
  bare filenames (wrong cwd); rebuilt from the project root so the top-level
  folder is correct, verified by unzip -l.
  MD5 21165e178ed788d7cd0ccfd214c08ccc,
  SHA256 1b11b15fe36b6a97f9e2ac879cd519b9f06a14dccb668b672ffb2f9f099e6b22.
  Both checksum files self-verified OK; zip integrity verified; all 20 files
  byte-identical to the plugin on disk. A RELEASE_NOTES.md draft is in the
  same folder for pasting into the GitHub release.
- The superseded v0.3 release files were NOT trashed this time (v0.3 was
  never created on GitHub either; the v1.0 package supersedes it).
- **Rebuilt 2026-12-11 after the Update time crash fix (70ea1bd0):** the
  v1.0 zip above contained the crashing code and must NOT be used for the
  release. New package in the same folder:
  weather_screensaver.koplugin-v1.0.zip (20 Lua files, top-level folder
  weather_screensaver.koplugin only, 79,350 bytes).
  MD5 4b473775a378be01285a3b64912f4d20,
  SHA256 ce5ab478f3d350df22eefbfd18c39fb5fef9b25502fba45df01c4a7a8ec4e287.
  Both checksum files regenerated and self-verified OK; zip integrity
  verified; all 20 files byte-identical to the plugin on disk.
  RELEASE_NOTES.md updated to 136 tests.
- **Rebuilt again 2026-12-11 after the dangling-colon + logging fix
  (b3357b7a):** the previous rebuilt zip contained the ": " leftover and
  no logging. New package in the same folder:
  weather_screensaver.koplugin-v1.0.zip (20 Lua files, top-level folder
  weather_screensaver.koplugin only, 79,453 bytes).
  MD5 9dc7df5750cd5c51a2cf7f60c625d378,
  SHA256 e8893772820ddef8f16563a4870a5dba94c5ed157c479961cee4cc03ea505c5d.
  Both checksum files regenerated and self-verified OK; zip integrity
  verified; all 20 files byte-identical to the plugin on disk.
  RELEASE_NOTES.md updated to 137 tests.
- Release details for Artem (he creates it himself; no password asked):
  tag v1.0, target main @ b3357b7a (NOT 70ea1bd0 / 6fff0ebd), title v1.0,
  assets: the rebuilt zip + SHA256SUMS.txt + MD5SUMS.txt. Emulator run 10
  smoke-checks the trimmed popup and the new log lines before the release
  is created.

## Update time crash fix (2026-12-11, pushed in 70ea1bd0)

- Emulator run 8 found a critical bug in the pushed v1.0 code: saving a
  valid time in "Update time…" crashed KOReader (black screen,
  `main.lua:290: bad argument #3 to 'format_time' (number expected,
  got nil)`). Root cause: the dialog Save callback did
  `local hour = autoupdate.parse_time(text)` — capturing only the first
  return value — and `minute` was never declared in that scope, so
  `format_time(hour, minute)` got nil. Only bad times ("25:00") were ever
  tested before (run 6), and those exit before `format_time`.
- Fix: new `autoupdate.normalize_time(text)` returning a single canonical
  "HH:MM" string (or nil + error); the dialog callback now uses it, so the
  (hour, minute) pair cannot be split by a caller. Same trap fixed in
  `next_update_at`, which captured `local hour, minute, err` and returned
  a nil error on bad input (error is the 2nd return, not the 3rd).
- Tests: 2 new tests in test_autoupdate.lua (normalize_time valid/bad,
  next_update_at returns the parse error). Suite: 136 passed, 0 failed
  (was 134). Python PNG check passed. docs/api/autoupdate.md documents
  normalize_time and the crash.
- The v1.0 release package was rebuilt from the fixed code (new zip +
  checksums below); the v1.0 release on GitHub must be created from the
  fixed head, not 7ac2257c.
- Emulator run 9 re-verified the time dialog with a valid time before the
  release: see emulator-test/TEST-REPORT-v9.md.

## Dangling colon + auto-update logging (2026-12-11, pushed in b3357b7a)

- Emulator run 9 (TEST-REPORT-v9.md) verified the crash fix: saving 11:30
  in "Update time…" works, KOReader stays alive, settings show 11:30 and
  it persists across restart, "25:00" is still rejected with no crash, no
  load errors, no crash.log. It also noted a cosmetic leftover: the
  bad-time popup ends with a dangling ": " in all 32 languages.
- Artem asked to fix all issues. Two fixes:
  1. `auto_update_time_bad` in all 32 languages trimmed: trailing ": "
     removed (French "…10:00 : " too). The message is shown standalone,
     so the colon was purely a leftover from when the raw parse error was
     appended. Other ": "-suffixed strings (labels, "bad_config: " etc.)
     are intentional prefixes and were left alone.
  2. The plugin had zero `logger.*` calls, so run 8 could not prove from
     the log whether a scheduled attempt fired. `main.lua` now requires
     KOReader's `logger` and logs: the scheduled delay in
     `scheduleAutoUpdate`, and in `maybeAutoUpdate` the Wi-Fi-off skip,
     the too-recent skip, the attempt, and succeeded/failed.
- Tests: 1 new test in test_i18n.lua (auto_update_time_bad has no
  trailing space/colon in any language, still contains the "10:00"
  example). Suite: 137 passed, 0 failed (was 136). Python PNG check
  passed. docs/api/main.md documents the logging.
- The v1.0 release package was rebuilt from the fixed code (new zip +
  checksums below). Emulator run 10 smoke-checks the trimmed popup and
  the new log lines before the release: see
  emulator-test/TEST-REPORT-v10.md.

## Log the auto-update failure reason (2026-12-11, pushed in <SHA>)

- Emulator run 10 (TEST-REPORT-v10.md) verified both b3357b7a changes:
  plugin loads cleanly (new require("logger") is fine), the bad-time
  popup ends with "10:00" and no trailing ": ", and all five logger
  lines appear end-to-end (a real daily timer was fired by setting the
  time ~3 minutes ahead: scheduled 84112s, rescheduled 162s after a
  time save, timer rescheduled first then attempt, attempt, failed —
  silent, no popup, no weather.png, last_auto_update stayed 0).
  One caveat: the log proved the attempt failed but not why (0 "Broken
  pipe" lines) — the plugin logged only attempt/failed.
- Fix: maybeAutoUpdate now captures performUpdate's second return
  (the failure reason string: network/HTTP/JSON/save) and logs it:
  "auto-update failed: <reason>". No new unit test — the logging is
  in main.lua glue, not covered by the off-device harness; the suite
  stays 137 passed, 0 failed. docs/api/main.md updated.
- The v1.0 release package was rebuilt from the fixed code (new zip +
  checksums below). No further emulator run for this one-line log
  change: the log call sits in the code paths run 10 already exercised.
