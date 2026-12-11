# `font5x7.lua` — tiny 5×7 bitmap font

`font5x7.lua` is a self-contained bitmap font for drawing text onto a grayscale canvas (the kind `render.new_canvas` builds). Each glyph is 7 rows of 5 pixels (`"#"` = on, `"."` = off). It exists because rendering to a *PNG file* needs per-pixel drawing: KOReader's text widgets render to the screen's Blitbuffer, and there is no verified public API to save a Blitbuffer as PNG. A built-in bitmap font keeps the renderer self-contained and unit-testable off-device — at the cost of blocky, non-antialiased, all-caps glyphs.

The font covers ASCII, the Polish letters (Ą Ć Ę Ł Ń Ó Ś Ź Ż, upper- and lowercase), the Cyrillic alphabet (Ukrainian, Bulgarian, Macedonian, Belarusian — including Belarusian-only Ў, upper- and lowercase) and the degree sign `°`. Everything else is handled by transliteration (see `font.transliterate`): Latin diacritics lose the accent, Greek is romanised, and anything still unknown draws as `?`.

## Dependencies

None. The module is pure Lua and requires nothing.

**The canvas contract.** `font.draw` does not create a canvas and does not clip. It only calls `canvas:set(x, y, color)` for each "on" pixel. The canvas must provide:

- `canvas:set(x, y, color)` — set one pixel; it is the canvas's job to ignore out-of-bounds coordinates (the canvas from `render.new_canvas` does this, and also floors non-integer coordinates).
- `canvas:get(x, y)` — not used by the font, but the test suite uses it to check what was drawn.

## Constants

| Constant | Value | Meaning |
|---|---|---|
| `font.CHAR_W` | `5` | Glyph width in pixels at scale 1 |
| `font.CHAR_H` | `7` | Glyph height in pixels at scale 1 |
| `font.SPACING` | `1` | Pixels between characters at scale 1 (also scaled by `scale`) |

A string of `n` characters at scale `s` is `n * (5*s + 1*s) - 1*s` pixels wide — see `font.text_width`.

## API reference

### `font.chars(text)` — split a UTF-8 string into characters

```lua
font.chars(text) --> table  -- list of single-character strings
```

| Parameter | Type | Meaning | Valid range |
|---|---|---|---|
| `text` | string | UTF-8 text to split | Any string, including `""` |

**Returns:** a list of one-character strings, in order. The split follows UTF-8 lead-byte ranges: bytes `>= 0xF0` start a 4-byte character, `>= 0xE0` a 3-byte character, `>= 0xC0` a 2-byte character, anything else a 1-byte character. An empty string returns an empty table.

**Errors / edge cases:** no errors are raised. Invalid UTF-8 (a stray continuation byte, a truncated sequence) is not detected — each such byte is treated as its own 1-byte "character" and will draw as `?` via `glyph_for`.

```lua
package.path = "weather_screensaver.koplugin/?.lua;" .. package.path
local font = require("font5x7")

local chars = font.chars("Śnieg -3°C")
assert(#chars == 10) -- Ś n i e g " " - 3 ° C
assert(chars[1] == "Ś" and chars[9] == "°")
assert(#font.chars("") == 0)
```

### `font.transliterate(text)` — make text drawable by the font

```lua
font.transliterate(text) --> string
```

| Parameter | Type | Meaning | Valid range |
|---|---|---|---|
| `text` | string | Text in any of the 32 supported languages | Any string |

**Returns:** a string in which every character the font cannot draw has been replaced by its Latin transliteration. The rules, in order, per character:

1. **Kept as-is:** any character that has a glyph (ASCII, Polish letters, `°`, punctuation), and lowercase Polish letters (`ą ć ę ł ń ó ś ź ż`, which `glyph_for` maps to their uppercase glyph).
2. **Kept as-is:** ASCII lowercase letters (`a`–`z`), which `glyph_for` uppercases at draw time.
3. **Transliterated:** characters in the `TRANSLIT` table — Latin diacritics lose the accent (`é` → `E`, `ü` → `U`, `ñ` → `N`, `ß` → `SS`, `æ` → `AE`, `œ` → `OE`), Greek is romanised (`Θ` → `TH`, `Χ` → `CH`, `Ψ` → `PS`, `Ω` → `O`). A transliteration can be more than one letter (`Щ` used to become `SHCH` before Cyrillic got native glyphs), so the result can be longer than the input.
4. **Kept as-is (draws as `?`):** anything else — it falls through to `glyph_for`, which returns the `?` glyph.

Note the output is effectively uppercase Latin (plus untouched Polish letters): the font is all-caps, so `transliterate` does not try to preserve case.

```lua
package.path = "weather_screensaver.koplugin/?.lua;" .. package.path
local font = require("font5x7")

assert(font.transliterate("Café") == "CafE")
assert(font.transliterate("München") == "MUnchen")
assert(font.transliterate("Zürich") == "ZUrich")
assert(font.transliterate("Łódź") == "Łódź")       -- Polish glyphs kept
assert(font.transliterate("Bezchmurnie") == "Bezchmurnie")
assert(font.transliterate("Καθαρός") == "KATHAROS") -- Greek romanised
assert(font.transliterate("Ясно") == "Ясно")       -- Cyrillic kept native
assert(font.transliterate("São Paulo") == "SAo Paulo")
```

### `font.text_width(text, scale)` — measure text before drawing

```lua
font.text_width(text, scale) --> number  -- width in pixels
```

| Parameter | Type | Meaning | Valid range |
|---|---|---|---|
| `text` | string | Text to measure | Any string |
| `scale` | number | Integer scale factor (optional) | Integer `>= 1`; defaults to `1` |

**Returns:** the width in pixels the text will occupy when drawn at that scale: `n * (CHAR_W * scale + SPACING * scale) - SPACING * scale`, where `n` is the number of characters *after transliteration* (Greek still expands: `Θ` counts as 2, `TH`; Cyrillic counts 1:1 since it has native glyphs). An empty string returns `0`.

**Errors / edge cases:** no validation — a `scale` of `0` returns `0` for any text (each character contributes `0` pixels and the trailing spacing is `0`), and a negative scale returns a negative width. Callers must pass `scale >= 1`; `render.lua`'s `fit_text` only ever calls it with `scale >= 1`. A `nil` text raises an error (inside `font.chars`, via `string.byte`).

```lua
package.path = "weather_screensaver.koplugin/?.lua;" .. package.path
local font = require("font5x7")

assert(font.text_width("A", 1) == 5)              -- one char, no trailing gap
assert(font.text_width("AB", 1) == 11)             -- 5 + 1 + 5
assert(font.text_width("AB", 2) == 22)             -- everything doubles
assert(font.text_width("", 1) == 0)
assert(font.text_width("Zaśźółć ęń °C", 2) > 0)  -- Polish text measures fine
-- Transliteration changes the count: Щ is 4 letters wide.
assert(font.text_width("Щ", 1) == 4 * 5 + 3 * 1)
```

### `font.draw(canvas, text, x, y, scale, color)` — draw text on a canvas

```lua
font.draw(canvas, text, x, y, scale, color) --> number  -- x just past the last drawn pixel
```

| Parameter | Type | Meaning | Valid range |
|---|---|---|---|
| `canvas` | table | Canvas with a `set(x, y, color)` method | Must implement `set`; see the canvas contract above |
| `text` | string | Text to draw (any of the 32 supported languages) | Any string |
| `x`, `y` | number | Top-left corner of the first character cell | Any numbers; the canvas clips out-of-bounds pixels |
| `scale` | number | Integer scale factor (optional) | Integer `>= 1`; defaults to `1` |
| `color` | number | Gray value to draw with (optional) | `0..255`; defaults to `0` (black) |

**Returns:** the x coordinate just past the last drawn pixel: `x + text_width(text, scale)`. This is the "cursor" — pass it as the `x` of the next `draw` call to continue on the same line with no gap, or add spacing yourself.

**Behaviour:**

- The text is transliterated first (`font.transliterate`), then drawn character by character, left to right. Each character cell is `5 * scale` pixels wide plus `1 * scale` pixels of spacing, except after the last character.
- Each "on" pixel of a glyph is drawn as a `scale × scale` filled block, so scale 2 text is exactly twice as large in both directions.
- Glyph lookup (`glyph_for`, internal): an exact glyph if one exists; lowercase Polish letters map to their uppercase glyph; ASCII lowercase maps to the uppercase glyph; anything else draws the `?` glyph. There is no kerning, no line wrapping, and no clipping inside the font — text that runs past the canvas edge is clipped only if the canvas's `set` clips (the render canvas does).
- Drawing an empty string draws nothing and returns `x - SPACING * scale` (i.e. one spacing to the left of `x`); callers should not rely on that value.

```lua
package.path = "weather_screensaver.koplugin/?.lua;" .. package.path
local font = require("font5x7")
local render = require("render") -- for render.new_canvas (see render.md)

local canvas = render.new_canvas(200, 100)
assert(canvas:get(10, 10) == 255) -- white before drawing

local end_x = font.draw(canvas, "A", 10, 10, 2, 0)
assert(end_x == 10 + font.text_width("A", 2)) -- cursor after the glyph

-- Polish text and the degree sign draw dark pixels.
font.draw(canvas, "Śnieg -3°C", 10, 30, 2, 0)
local dark = 0
for y = 30, 44 do
    for x = 10, 200 do
        if canvas:get(x, y) == 0 then dark = dark + 1 end
    end
end
assert(dark > 20, "Polish text should draw dark pixels")
```

## Internal helpers (not part of the public API)

### `g(...)` — define a glyph

```lua
local function g(...) --> table  -- 7 strings of 5 characters
```

Asserts the glyph has exactly 7 rows and returns the rows as a table. Every entry of the `GLYPHS` table is built with `g(".....", ...)`, where `"#"` is an "on" pixel and `"."` is "off".

### `GLYPHS` — the glyph table

A table keyed by a single character (string) to a 7-row glyph. It holds: space, punctuation (`! " # % ' ( ) + , - . / : ; < = > ? [ \ ] _`), digits `0`–`9`, uppercase `A`–`Z`, the degree sign `°` (a small 3x3 ring: rows `.###.` / `.#.#.` / `.###.` / empty — deliberately not a diamond, which read as `❖` next to digits, and smaller than the earlier 5x4 ring, which was as wide as a digit and looked too big next to the temperature), the Polish capitals `Ą Ć Ę Ł Ń Ó Ś Ź Ż`, and the em dash `—`.

**To add a glyph:** add one `["X"] = g(...)` line with 7 rows of exactly 5 characters each, and add the lowercase form to `lower_map` inside `glyph_for` if it has one. `g()` asserts the row count, so a malformed glyph fails loudly at load time. Note `Ź` and `Ż` currently share the same bitmap in the source — a known cosmetic wart, not a bug.

### `glyph_for(char)` — resolve a character to a glyph

```lua
local function glyph_for(char) --> table  -- 7-row glyph
```

Returns the glyph for one UTF-8 character: an exact `GLYPHS` hit; a lowercase Polish letter mapped to its capital; a single-byte character uppercased (`string.upper`) and looked up; otherwise the `?` glyph. It never returns `nil`, so `font.draw` can never crash on an unknown character — it draws `?` instead.

### `TRANSLIT` — the transliteration table

A table keyed by a single UTF-8 character to its Latin replacement string (1–4 letters, or `""` for the Cyrillic hard sign `Ъ`/`ъ`, which is dropped). It covers Latin diacritics (upper- and lowercase), Greek (upper-, lowercase and accented forms), and Cyrillic (Russian-style letters plus Ukrainian `Ї Є Ґ І` and Macedonian `Ѓ Ѕ Ќ Џ`). It is only consulted by `font.transliterate` for characters that have no glyph and are not ASCII lowercase. Its Cyrillic entries are now dormant — Cyrillic has native glyphs, so `transliterate` keeps those characters and never consults the table for them; they stay as a fallback if a glyph is ever removed.

## Examples

### Draw a temperature line and centre it

This is the pattern `render.lua` uses (via its `fit_text` + `add` helpers): measure first, then place so the text is centred.

```lua
package.path = "weather_screensaver.koplugin/?.lua;" .. package.path
local font = require("font5x7")
local render = require("render")

local canvas = render.new_canvas(1072, 1448)
local text, scale = "-3°C", 12
local w = font.text_width(text, scale)
local x = math.floor((1072 - w) / 2) -- centred
font.draw(canvas, text, x, 500, scale, 0)
print("drew", text, "at x =", x, "width =", w)
```

### Check that a label fits before drawing it

```lua
package.path = "weather_screensaver.koplugin/?.lua;" .. package.path
local font = require("font5x7")

local label, max_width = "LUFTFEUCHTIGKEIT", 200
local scale = 3
while scale > 1 and font.text_width(label, scale) > max_width do
    scale = scale - 1
end
print("label fits at scale", scale, "width", font.text_width(label, scale))
```

### Transliterate a multilingual string before measuring

Because transliteration can change the character count, always measure the transliterated text (which is exactly what `font.text_width` does internally — it transliterates before counting):

```lua
package.path = "weather_screensaver.koplugin/?.lua;" .. package.path
local font = require("font5x7")

-- Greek "Καθαρός" (7 chars) becomes "KATHAROS" (8 chars).
assert(font.transliterate("Καθαρός") == "KATHAROS")
assert(font.text_width("Καθαρός", 1) == 8 * 5 + 7 * 1)
-- Polish is untouched: Ł and ó have real glyphs.
assert(font.transliterate("Łódź") == "Łódź")
```

## Notes / Caveats

- **All-caps look.** Lowercase letters reuse the uppercase glyph, so `font.draw(canvas, "hello", ...)` renders as `HELLO`. This is a deliberate property of the font, not a bug — the screensaver is designed around it.
- **Blocky, non-antialiased.** Glyphs are hard 5×7 bitmaps scaled by integer factors. There is no anti-aliasing and no fractional scaling; scale 3 text is exactly 3× the pixels of scale 1.
- **Polish and Cyrillic glyphs are real; the rest is transliterated.** `Ą Ć Ę Ł Ń Ó Ś Ź Ż` (and lowercase) and the Cyrillic alphabet (Ukrainian, Bulgarian, Macedonian, Belarusian, upper- and lowercase) have dedicated glyphs and are never transliterated. Other diacritics and Greek are romanised by `font.transliterate` before drawing, so French `Prévisions` becomes `PREVISIONS` and Greek `Καθαρός` becomes `KATHAROS` on the image, while Ukrainian `Ясно` stays `Ясно`. Menus and dialogs are not affected — they use KOReader's own font and show native script.
- **Unknown characters become `?`.** If a character is in none of the tables (e.g. an emoji, CJK, Arabic), `glyph_for` draws the `?` glyph. `font.transliterate` cannot help with scripts it does not cover; if a new language needs one, extend `TRANSLIT` (or add glyphs to `GLYPHS`).
- **No wrapping, no clipping, no validation.** `font.draw` draws one line starting at `(x, y)`; it never wraps, and it trusts the canvas to clip. `scale` and `color` are not validated — pass `scale >= 1` and `color` in `0..255`. `text_width` transliterates internally, so measure and draw always agree; do not pre-transliterate and then measure the result a second time expecting a different width (the result is idempotent — transliterating already-Latin text is a no-op).
- **The `°` glyph is a small 3x3 ring, not a diamond.** An earlier version used a 5-row diamond that read as `❖` next to digits. The next version was a 5x4 hollow ring (10 dark pixels) that was as wide as a digit and looked too big next to the temperature. The current glyph is a 3x3 hollow ring at the top of the cell (8 dark pixels); rows 4–7 are empty. `tests/test_render.lua` pins this exact pattern, so do not "improve" the ring without updating that test.
