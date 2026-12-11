# Development

## Running the tests

```sh
# from the project root
lua5.4 tests/run_tests.lua        # 128 Lua tests, must all pass
python3 tests/test_png_python.py  # independent PNG validation (zlib/CRC)
```

If `lua5.4` is not installed, KOReader's bundled LuaJIT works too:

```sh
./emulator-test/lib/koreader/luajit tests/run_tests.lua
LUA=./emulator-test/lib/koreader/luajit python3 tests/test_png_python.py
```

Run one suite only by passing its file:

```sh
lua5.4 tests/run_tests.lua tests/test_design.lua
```

**Rule: no merge with failing tests.** Add a test for every new
behaviour before (or with) the code — the test files in `tests/` show
the pattern: `run("name", function() ... end)` with `assert_eq`,
`assert_true`, `assert_nil`, `assert_not_nil`, `assert_contains`,
`assert_error`. Pure-Lua modules are required with the harness path
set in `run_tests.lua`; KOReader-only modules are never required by
tests, only syntax-checked by `test_syntax.lua`.

**End-to-end tests** live in `tests/test_e2e.lua` and drive the whole
update pipeline with real components: a canned Open-Meteo response
goes through `generate.update` (real JSON decode, real parse, real
render, real atomic write to a temp directory) and the file is read
back from disk and verified — PNG signature, IHDR size, and
byte-equality with the in-process render. They cover all 3 designs ×
2 screen sizes, the "failed update preserves the last good image"
guarantee (HTTP 500, malformed JSON, network error, API error field),
and writing into a missing nested screensaver folder. Device-only
parts (the KOReader menu, the real network stack, the e-ink display)
are not covered here; they are verified in the emulator runs
(`emulator-test/`, see [WORKLOG.md](../WORKLOG.md)).

## Rendering a sample PNG

```sh
# renders tests/gen_sample_png.lua output into <dir>
lua5.4 tests/gen_sample_png.lua /tmp/kws_sample
```

That renders the default (Polish, classic) sample. For another
language or design, use a one-off script — the pattern is the same
one the tests use:

```lua
-- /tmp/render_sample.lua — run from the project root
package.path = "weather_screensaver.koplugin/?.lua;" .. package.path
local render = require("render")
local config = require("config")

local w = {
    temperature = -3.2, apparent_temperature = -7.1, humidity = 80,
    is_day = true, precipitation = 0.2, weather_code = 71,
    cloud_cover = 90, pressure = 1015.5, wind_speed = 18.4,
    wind_direction = 270, wind_gusts = 32.0, time = "2026-12-08T14:30",
    daily = {
        { date = "2026-12-08", weather_code = 71, temp_max = 0.5, temp_min = -5.0, precip_probability = 80 },
        { date = "2026-12-09", weather_code = 3, temp_max = 2.0, temp_min = -3.0, precip_probability = 10 },
        { date = "2026-12-10", weather_code = 0, temp_max = 4.0, temp_min = -1.0, precip_probability = 0 },
    },
}
local cfg = config.from_user({ language = "de", design = "minimal" })
local out = render.render(w, cfg)
local f = assert(io.open("/tmp/kws-de-minimal.png", "wb"))
f:write(out.png)
f:close()
print("wrote", #out.png, "bytes; overflow:", #out.layout.overflow)
```

## Verifying in the emulator

The desktop KOReader build lives in `emulator-test/` (KOReader
v2026.07.1 under Xvfb). The previous runs are documented in
`emulator-test/TEST-REPORT*.md` — read the latest one before starting
a new run, it records the exact commands and the gotchas (fresh data
dir per run, the Quickstart Guide auto-opening, the menu pager at the
bottom, the magnifier tab next to the wrench).

The short version: copy the plugin into the emulator's plugins
folder, verify with `diff -r`, launch KOReader under Xvfb, navigate
the menu with `xdotool` (see `emulator-test/click.py`), take
screenshots, quit cleanly so `settings.reader.lua` is flushed. Do not
expect a live weather Update to work in the emulator — the VM egress
proxy blocks KOReader's TLS, so it fails with "Broken pipe". That is
an environment limit, not a plugin bug; the live fetch can only be
verified on a real Kindle.

## Adding a language

1. Add the code to `i18n.LANGUAGES` in `i18n.lua` (keep the list
   alphabetical) and to `VALID_LANGUAGES` in `config.lua`.
2. Add the language to the right group file (`i18n_west.lua`,
   `i18n_north.lua`, `i18n_central.lua` or `i18n_east.lua`) with all
   three sections: `ui` (every key in `i18n.UI_KEYS`, including the
   `design_*` keys), `labels` (every key in `i18n.LABEL_KEYS`) and
   `codes` (every code in `i18n.CODES` plus `unknown`). Copy an
   existing language's block as a template; the English source strings
   are in `i18n.lua`.
3. If the language uses a non-Latin script, check the font: Cyrillic
   letters need a real 5×7 glyph in the `GLYPHS` table in `font5x7.lua`
   (drawn for the grid; lowercase maps to it via `lower_map`), plus a
   `TRANSLIT` fallback entry. Greek has no glyphs and is still
   transliterated to Latin (see [font5x7](api/font5x7.md)). A missing
   glyph renders as `?` — the Cyrillic tests in `test_cyrillic.lua`
   catch it.
4. Run the tests — `test_i18n.lua` checks every language for every
   key, and the layout test checks no-overflow for every language ×
   every WMO code. A missing key fails the suite. Render a sample PNG
   in the new language and check it visually before claiming it works.

## Adding a design

1. Add a `layout_<name>(w, cfg)` function in `render.lua` following
   the existing ones: build a context with `new_ctx(w, cfg)`, use
   `ctx.header()`, `ctx.add(...)`, `daily_strip(...)` and
   `ctx.footer()`, and return `{ width, height, elements, overflow }`.
   Keep every element inside the margins — `fit_text` shrinks text to
   fit, and anything that still overflows at scale 1 lands in
   `overflow` and fails the tests.
2. Add the name to `config.DESIGNS` in `config.lua` (validation
   follows automatically).
3. Add the `design_<name>` UI key to `i18n.lua` (English + Polish)
   and to every language in the four group files — `test_design.lua`
   requires a translated name in all 32 languages.
4. Add cases to `tests/test_design.lua` (render at 1072×1448 and
   320×240, structural differences from the other designs).
5. Render sample PNGs for the new design and check them visually
   before claiming it works.

## Adding a weather code

WMO codes are defined in `weather_codes.lua` (`MAP`, with `en`/`pl`
and an `icon`) and in every language's `codes` table in the i18n
group files. Add the code in all three places, add its icon key if it
needs a new one (see `render.draw_icon`), and add the code to
`i18n.CODES` and to the expected-code list in
`tests/test_weather_codes.lua`.

## Changing a menu item

Menu structure lives in `main.lua:addToMainMenu`. Text goes through
`i18n.t(lang, key)` with the config's language — never through
KOReader's gettext `_()`, and never as a hard-coded English string.
If the item needs a new string, add the key to `i18n.lua` (English +
Polish) and to all 32 languages in the group files, or the
completeness test in `test_i18n.lua` will fail. Verify menu changes
in the emulator and add a screenshot to the run report.

## Pushing to GitHub

The repo is `AA-2109/koreader-weather-screensaver`, branch `main`.
Pushes go through the GitHub snapshot tool, which is text-only: it
cannot push binary files, so `docs/screenshots/*.png` and
`emulator-test/` are always excluded from a push. Before pushing:
re-run the tests, check the repo head has not moved (someone may have
edited the README in the web UI — merge, don't overwrite), and verify
the new head by reading it back afterwards.
