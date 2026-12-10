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
5. Settings UI (currently `settings.lua` file only).
