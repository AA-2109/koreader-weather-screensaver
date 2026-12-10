# `render.lua` — E-ink image renderer

Pure-Lua renderer that turns a parsed weather table and a validated
config into a grayscale PNG screensaver image. It has no KOReader
dependencies: it builds a pixel canvas with `render.new_canvas`,
computes a text layout with `render.layout` (one of four designs),
draws the layout with the built-in 5×7 bitmap font (`font5x7.lua`)
and simple geometric weather icons, and encodes the result with
`png.lua`. The top-level entry point is `render.render(w, cfg)`,
which returns the PNG bytes ready to write to disk.

The layout step is what makes this module safe to use on any screen
size: every text line is measured and its integer scale is shrunk
until it fits inside the margins, so `render.layout` never overflows
— `layout.overflow` is empty at every supported size (1072×1448
down to 320×240), for every design, in every language, for every
WMO weather code.

## Dependencies

| Module | Used for |
|---|---|
| `font5x7` | `font.draw` / `font.text_width` — the built-in 5×7 bitmap font (ASCII + Polish letters + °, with transliteration for other diacritics, Greek and Cyrillic) |
| `i18n` | `i18n.labels(lang)` — localised detail labels (`humidity`, `wind`, `pressure`, `cloud`, `precip`, `gusts`, `feels_like`) |
| `png` | `png.encode(width, height, pixels)` — pure-Lua grayscale PNG encoder |
| `weather` | `weather.format_temperature`, `weather.format_time`, `weather.format_day`, `weather.format_wind_speed`, `weather.wind_compass`, `weather.describe` |
| `weather_codes` | `weather_codes.icon_for(code)` — WMO code → icon key |

Load it with the plugin directory on `package.path` (as the test
suite does):

```lua
package.path = "weather_screensaver.koplugin/?.lua;" .. package.path
local render = require("render")
local config = require("config")
```

## Constants

| Name | Value | Meaning |
|---|---|---|
| `render.BLACK` | `0` | Black pixel (ink) |
| `render.WHITE` | `255` | White pixel (paper) |
| `render.GRAY` | `128` | Mid-gray (defined for callers; the renderer itself draws in black only) |

## API reference

### `render.new_canvas(width, height)`

```lua
canvas = render.new_canvas(width, height)
```

Creates a blank white canvas.

| Parameter | Type | Meaning |
|---|---|---|
| `width` | integer | Canvas width in pixels, ≥ 1 |
| `height` | integer | Canvas height in pixels, ≥ 1 |

**Returns:** a `canvas` table with fields `w`, `h` and `pixels`
(a flat 1-based table, row-major, `pixels[(y-1)*w + x]`, all `255`
initially), plus the drawing methods below. There is no error
return — a `width`/`height` of 0 produces an empty canvas.

#### `canvas:set(x, y, color)`

```lua
canvas:set(x, y, color)
```

Sets one pixel. `x`, `y` are floored to integers; `color` is a
number 0–255. **Out-of-bounds coordinates are silently ignored**
(no error, no clipping side effects), which is what lets icons and
text be drawn near the edges without bounds checks at every call
site. Returns nothing.

#### `canvas:get(x, y)`

```lua
value = canvas:get(x, y)
```

Reads one pixel. Returns the color (0–255), or `nil` when the
coordinates are outside the canvas. `x`, `y` are floored.

#### `canvas:fill_rect(x, y, w, h, color)`

```lua
canvas:fill_rect(x, y, w, h, color)
```

Fills the rectangle from `(x, y)` with width `w` and height `h`
with `color`. Pixels outside the canvas are skipped by `set`, so
partially off-canvas rectangles are safe. Returns nothing.

#### `canvas:hline(x, y, w, color)`

```lua
canvas:hline(x, y, w, color)
```

Draws a horizontal line of length `w` starting at `(x, y)`.
Returns nothing.

#### `canvas:vline(x, y, h, color)`

```lua
canvas:vline(x, y, h, color)
```

Draws a vertical line of length `h` starting at `(x, y)`.
Returns nothing.

#### `canvas:line(x0, y0, x1, y1, color)`

```lua
canvas:line(x0, y0, x1, y1, color)
```

Draws a line from `(x0, y0)` to `(x1, y1)` with Bresenham's
algorithm. Used for the sun's rays, rain streaks and the lightning
bolt. Returns nothing.

#### `canvas:circle(cx, cy, r, color, filled)`

```lua
canvas:circle(cx, cy, r, color, filled)
```

Draws a circle centred at `(cx, cy)` with radius `r` (integer,
`r >= 0`). When `filled` is truthy the circle is filled (horizontal
spans); otherwise only the outline is drawn. Uses the midpoint
circle algorithm. Returns nothing.

### `render.draw_icon(canvas, icon, cx, cy, size, color)`

```lua
render.draw_icon(canvas, icon, cx, cy, size, color)
```

Draws a geometric weather icon centred at `(cx, cy)`; `size` is
the bounding-box size in pixels.

| Parameter | Type | Meaning |
|---|---|---|
| `canvas` | canvas | Target canvas from `render.new_canvas` |
| `icon` | string | Icon key: `"sun"`, `"partly"`, `"cloud"`, `"fog"`, `"drizzle"`, `"rain"`, `"snow"`, `"storm"`, `"unknown"` (the keys returned by `weather_codes.icon_for`) |
| `cx`, `cy` | number | Centre coordinates in pixels |
| `size` | number | Bounding-box size in pixels; must be large enough for the icon's details (the renderer uses 30–400) |
| `color` | number, optional | Ink color, defaults to `render.BLACK` (`0`) |

**Returns:** nothing. **Errors:** none — an unrecognised icon key
falls through to the `else` branch and draws a literal `"?"`
glyph at scale 5, so a new WMO code can never crash rendering.

Icon shapes: `sun` is a filled disc with 8 rays; `partly` is a
small sun plus a cloud; `cloud` is three overlapping filled circles
with a filled base; `fog` is a cloud with three horizontal lines
under it; `drizzle`/`rain` are a cloud with three slanted streaks;
`snow` is a cloud with three filled dots; `storm` is a cloud with a
zig-zag lightning bolt.

### `render.layout(w, cfg)`

```lua
layout = render.layout(w, cfg)
```

Computes the layout for a weather table `w` and a config `cfg`,
dispatching to one of the four designs by `cfg.design`
(`"classic"` when `cfg.design` is missing or unrecognised —
an unknown design name falls back to classic, it is not an error).

**Weather table `w`** (as produced by `weather.parse_response`;
all fields except `temperature`/`weather_code` are optional and
simply omitted from the image when `nil`):

| Field | Type | Meaning |
|---|---|---|
| `temperature` | number | Current temperature in °C |
| `apparent_temperature` | number, optional | Feels-like temperature in °C |
| `weather_code` | integer, optional | WMO code; unknown/`nil` → `"unknown"` icon and description |
| `humidity` | number, optional | Relative humidity in % |
| `wind_speed` | number, optional | Wind speed in km/h |
| `wind_direction` | number, optional | Wind direction in degrees (0–360) |
| `pressure` | number, optional | Pressure in hPa |
| `cloud_cover` | number, optional | Cloud cover in % |
| `precipitation` | number, optional | Precipitation in mm |
| `wind_gusts` | number, optional | Wind gusts in km/h |
| `time` | string, optional | ISO time, e.g. `"2026-12-08T14:30"`; the date part is shown, the time part via `weather.format_time` |
| `is_day` | boolean, optional | Accepted but not used by the layout |
| `daily` | table, optional | Up to 3 forecast days, each `{ date = "2026-12-09", weather_code = 3, temp_max = 2.0, temp_min = -3.0, precip_probability = 10 }` |

**Config `cfg`** (as produced by `config.defaults()` /
`config.from_user()`; only these fields are read):

| Field | Type | Meaning |
|---|---|---|
| `screen_width`, `screen_height` | integer | Image size in pixels, 100–4000 (default 1072×1448) |
| `location_name` | string | Location shown at the top |
| `language` | string | Language code for condition text and labels, e.g. `"pl"`, `"de"` |
| `temperature_unit` | string | `"celsius"` or `"fahrenheit"` |
| `wind_speed_unit` | string | `"kmh"`, `"ms"`, `"mph"` or `"kn"` |
| `design` | string | `"classic"`, `"minimal"`, `"forecast"` or `"compact"` |
| `show_daily` | boolean | Whether the 3-day strip is drawn at all |

**Returns:** a table `{ width, height, elements, overflow }`.

- `width`, `height` — the image size (`cfg.screen_width`,
  `cfg.screen_height`).
- `elements` — an ordered list of element tables. Text elements:
  `{ kind, text, scale, x, y, width }` where `kind` is one of
  `"location"`, `"datetime"`, `"temp"`, `"condition"`, `"feels"`,
  `"detail_label"`, `"detail_value"`, `"day_date"`, `"day_temps"`,
  `"day_precip"`, `"footer"`; `scale` is the integer font scale
  actually used (already shrunk to fit); `x`, `y` are the top-left
  pixel; `width` is the measured text width at that scale. Icon
  elements: `{ kind = "icon" | "day_icon", icon, cx, cy, size }`.
  Divider elements: `{ kind = "divider", y, x1, x2 }`.
- `overflow` — a list of text strings that still did not fit even
  at scale 1. **This is empty at every supported size** (the tests
  assert `#layout.overflow == 0` for every design × language × WMO
  code at 1072×1448 and at 320×240). A non-empty list means a new
  design or a new language broke the fit guarantee — treat it as a
  bug, not as data to display.

**Errors:** none returned; a `cfg` missing `screen_width` /
`screen_height` will raise a Lua error (arithmetic on `nil`), so
always pass a validated config.

### `render.render(w, cfg)`

```lua
out = render.render(w, cfg)
```

Renders a weather table + config into a complete PNG.

**Returns:** `{ width, height, pixels, png, layout }` — `width` /
`height` in pixels, `pixels` the flat canvas pixel table,
`png` the encoded PNG bytes (a string starting with the PNG
signature `\137PNG\r\n\26\n`), and `layout` the table returned by
`render.layout(w, cfg)`. The image always has a 6 px black frame
at the top and bottom edges. Icon elements are drawn with
`render.draw_icon`, dividers as two 1 px horizontal lines, and text
elements with `font.draw` at their fitted scale, all in
`render.BLACK`.

## The four designs (internal layout functions)

`render.layout` dispatches on `cfg.design`. The four layouts are
local functions, not exported — use them through `render.layout`
with `config.from_user({ design = ... })`. They share the helpers
`new_ctx` (layout context: `ctx.add`, `ctx.header`, `ctx.footer`,
`ctx.detail_rows`), `detail_rows_for` (builds the label/value rows
from `w`, skipping `nil` fields) and `daily_strip` (the 3-day
forecast columns).

### `layout_classic(w, cfg)` — design `"classic"` (default)

The full dashboard. Top: location (scale 4) and date/time
(scale 2). Centre: weather icon (30% of the width) at 20% height,
huge temperature (scale 12) at 36%, condition (scale 4) and
feels-like (scale 3). A divider at 58% height, then up to six
detail rows (humidity, wind + compass direction, pressure, cloud
cover, precipitation, wind gusts; label left, value right, scale 3).
The 3-day strip is anchored from the bottom — footer 8 px above
the 6 px bottom frame, strip 10 px above the footer — so the
“Open-Meteo” credit can never sit on top of the forecast; on very
short screens (e.g. 320×240) it falls back to legacy positions
(strip at `H - H*0.115`, footer at `H - 44`).

### `layout_minimal(w, cfg)` — design `"minimal"`

Location + date header, one big centred icon (38% of the width),
a huge temperature (scale 16) at 47% height, condition (scale 5)
and feels-like (scale 3). No detail rows, no forecast strip —
even when `w.daily` is present. Best when the screensaver only
needs to answer “how cold is it?” at a glance.

### `layout_forecast(w, cfg)` — design `"forecast"`

Current conditions as a compact header: location + date, then the
icon on the left (22% of the width) with the temperature (scale 8)
and condition (scale 3) to its right, feels-like (scale 2) below.
The 3-day strip is the main element (icons 110 px, date scale 3,
temps scale 4, precipitation scale 3), with detail rows (scale 2)
underneath — but only as many rows as fit above the footer; extra
rows are dropped rather than overflowing.

### `layout_compact(w, cfg)` — design `"compact"`

Everything dense on one screen: header, then icon (20% of the
width) + temperature (scale 9) side by side with the condition
(scale 3) to the right, detail rows in **two columns** (rows 1, 3, 5
left; 2, 4, 6 right; scale 2), and a smaller daily strip (icons
64 px, date scale 2, temps scale 3, precipitation scale 2).

## Internal helpers

### `fit_text(text, scale, max_width)` (local)

```lua
scale, width = fit_text(text, scale, max_width)
```

Shrinks `scale` by 1 at a time (never below 1) while
`font.text_width(text, scale) > max_width`. Returns the fitted
scale and the text width at that scale. This is the whole overflow
guarantee: every layout routes its text through `fit_text`.

### `draw_cloud(canvas, cx, cy, size, color)` (local)

Draws the shared cloud shape (three overlapping filled circles
plus a filled rectangular base) used by the `cloud`, `partly`,
`fog`, `drizzle`/`rain`, `snow` and `storm` icons.

### `new_ctx(w, cfg)` (local)

Builds the shared layout context for the minimal/forecast/compact
designs: `{ W, H, margin, inner, lang, L, overflow }` plus methods
`ctx.add(kind, text, scale, y, align)` (fitted text element;
`align` is `"left"`, `"center"` or `"right"`; appends to
`ctx.overflow` when the text still does not fit at scale 1),
`ctx.header()` (location + datetime, returns the y below them),
`ctx.footer()` (centred “Open-Meteo” credit, scale 2) and
`ctx.detail_rows(rows, y, scale, row_h)` (label/value rows,
returns the y below them).

### `detail_rows_for(w, cfg)` (local)

Returns the detail rows as `{ {label, value}, ... }` in a fixed
order — humidity, wind (value + compass direction), pressure,
cloud cover, precipitation, wind gusts — skipping any field that
is `nil` in `w`. Labels come from `i18n.labels(cfg.language)`;
values are formatted with `weather.format_wind_speed` /
`string.format("%.1f mm", ...)` / `" hPa"` / `"%"` as appropriate.

### `daily_strip(ctx, w, cfg, y, icon_size, date_scale, temp_scale, precip_scale)` (local)

Draws a divider at `y - 26`, then up to 3 daily columns
(`day_date`, `day_icon`, `day_temps` as `"max / min"`, `day_precip`
as `"80%"`). Returns the y just below the strip. When
`cfg.show_daily` is false or `w.daily` is `nil`, only the divider
is drawn and `y` is returned unchanged.

## Examples

### Render a weather table to a PNG file

```lua
package.path = "weather_screensaver.koplugin/?.lua;" .. package.path
local render = require("render")
local config = require("config")

-- Weather table in the shape weather.parse_response returns.
local w = {
    temperature = -3.2, apparent_temperature = -7.1, humidity = 80,
    is_day = true, precipitation = 0.2, weather_code = 71,
    cloud_cover = 90, pressure = 1015.5, wind_speed = 18.4,
    wind_direction = 270, wind_gusts = 32.0, time = "2026-12-08T14:30",
    daily = {
        { date = "2026-12-08", weather_code = 71, temp_max = 0.5,  temp_min = -5.0, precip_probability = 80 },
        { date = "2026-12-09", weather_code = 3,  temp_max = 2.0,  temp_min = -3.0, precip_probability = 10 },
        { date = "2026-12-10", weather_code = 0,  temp_max = 4.0,  temp_min = -1.0, precip_probability = 0 },
    },
}

local cfg = config.from_user({ design = "forecast" }) -- or "classic", "minimal", "compact"
local out = render.render(w, cfg)
assert(#out.layout.overflow == 0, "layout overflowed!")
local f = assert(io.open("weather.png", "wb"))
f:write(out.png)
f:close()
print("wrote weather.png, " .. #out.png .. " bytes, " .. out.width .. "x" .. out.height)
```

### Inspect a layout without rendering

```lua
package.path = "weather_screensaver.koplugin/?.lua;" .. package.path
local render = require("render")
local config = require("config")

local w = { temperature = 5, weather_code = 0 } -- minimal weather still lays out
local layout = render.layout(w, config.defaults())
print(layout.width, layout.height, "overflow:", #layout.overflow)
for _, el in ipairs(layout.elements) do
    if el.text then print(el.kind, el.text, "scale", el.scale) end
end
-- Compare the four designs the way tests/test_design.lua does:
for _, d in ipairs({ "classic", "minimal", "forecast", "compact" }) do
    local cfg = config.from_user({ design = d })
    local l = render.layout(w, cfg)
    print(d, "elements:", #l.elements, "overflow:", #l.overflow)
end
```

### Draw on a canvas and paint an icon by hand

```lua
package.path = "weather_screensaver.koplugin/?.lua;" .. package.path
local render = require("render")
local font = require("font5x7")

local canvas = render.new_canvas(200, 100)
assert(canvas:get(10, 10) == 255)          -- blank canvas is white
font.draw(canvas, "A", 10, 10, 2, 0)       -- text, scale 2, black
render.draw_icon(canvas, "sun", 150, 50, 40, 0)
assert(canvas:get(150, 50) == 0)           -- centre of the sun is inked
canvas:fill_rect(1, 1, 200, 6, render.BLACK) -- top frame, like render.render does
-- canvas.pixels is a flat table: pixels[(y - 1) * canvas.w + x]
```

## Notes / Caveats

- **Layout never overflows.** Text scale shrinks to fit (see
  `fit_text`); `layout.overflow` should always be empty. The test
  suite pins this down for every design × language × WMO code at
  1072×1448 and 320×240 (`tests/test_render.lua`,
  `tests/test_design.lua`, `tests/test_i18n.lua`).
- **Minimal weather is tolerated.** A weather table with only
  `temperature` and `weather_code` lays out fine — optional fields
  are skipped, and a missing `daily` table simply drops the
  forecast strip. `render.layout` does not validate the weather
  table; that is `weather.parse_response`'s job.
- **Vertical overlap is not checked.** The layouts position
  elements by fixed fractions of `H` and by running `y` counters.
  The classic design anchors the daily strip from the bottom so the
  footer cannot overlap it; the forecast design drops detail rows
  that would run into the footer. If you add a new design, keep
  that invariant: anchor the bottom elements from `H` upwards.
- **All drawing is black on white.** `render.GRAY` is defined but
  unused; e-ink has no need for anti-aliasing, and the 5×7 font has
  no gray glyphs. The PNG is 8-bit grayscale with DEFLATE *stored*
  (uncompressed) blocks, so it is large (~1.5 MB at 1072×1448).
- **Text is all-caps on the image.** Lowercase letters reuse the
  uppercase glyphs in `font5x7.lua`; accented, Greek and Cyrillic
  characters are transliterated to Latin by `font.transliterate`
  before drawing, so they never render as `?`.
- **Unknown icons draw `"?"`.** `render.draw_icon` never errors;
  an unknown icon key draws a question-mark glyph. Prefer mapping
  new WMO codes in `weather_codes.lua` instead of adding icon keys
  here.
