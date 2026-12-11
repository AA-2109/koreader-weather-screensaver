# `weather_codes.lua` — WMO weather-code mapping

`weather_codes.lua` translates an Open-Meteo `weather_code` (a WMO
weather interpretation code) into two things the rest of the plugin
needs: a human-readable condition description in the user's language,
and a simple icon key that `render.lua` draws. It is pure Lua with no
KOReader dependencies. It never crashes on an unknown code — a code the
API invents tomorrow, a `nil`, or a string all fall back to the
`"unknown"` entry, so the screensaver degrades to "Unknown" instead of
erroring.

The source of the code table is the Open-Meteo documentation, "WMO
Weather interpretation codes (WW)" (https://open-meteo.com/en/docs).
Codes 96/99 are only produced by models with an explicit hail
forecast; 97 (heavy thunderstorm) is reported by some models.

## Dependencies

`weather_codes.lua` itself requires nothing at load time. At call time,
`codes.describe` lazily loads `i18n` with `pcall(require, "i18n")` —
if that fails (e.g. in a minimal test harness without `i18n.lua` on
`package.path`), it falls back to the English/Polish entries in
`codes.MAP`. It is required by `weather.lua` (for `describe`) and by
`render.lua` (for `describe` and `icon_for`).

## Data tables

### `codes.MAP`

A table keyed by WMO code (number) → `{ en, pl, icon }`. Every entry
has an English and a Polish description and an icon key. The full
table (29 codes):

| Code | en | pl | icon |
|---|---|---|---|
| 0 | Clear sky | Bezchmurnie | `sun` |
| 1 | Mainly clear | Przeważnie bezchmurnie | `sun` |
| 2 | Partly cloudy | Częściowe zachmurzenie | `partly` |
| 3 | Overcast | Zachmurzenie całkowite | `cloud` |
| 45 | Fog | Mgła | `fog` |
| 48 | Depositing rime fog | Mgła osadzająca szadź | `fog` |
| 51 | Light drizzle | Lekka mżawka | `drizzle` |
| 53 | Moderate drizzle | Umiarkowana mżawka | `drizzle` |
| 55 | Dense drizzle | Gęsta mżawka | `drizzle` |
| 56 | Light freezing drizzle | Lekka marznąca mżawka | `drizzle` |
| 57 | Dense freezing drizzle | Gęsta marznąca mżawka | `drizzle` |
| 61 | Slight rain | Lekki deszcz | `rain` |
| 63 | Moderate rain | Umiarkowany deszcz | `rain` |
| 65 | Heavy rain | Silny deszcz | `rain` |
| 66 | Light freezing rain | Lekki marznący deszcz | `rain` |
| 67 | Heavy freezing rain | Silny marznący deszcz | `rain` |
| 71 | Slight snowfall | Lekkie opady śniegu | `snow` |
| 73 | Moderate snowfall | Umiarkowane opady śniegu | `snow` |
| 75 | Heavy snowfall | Silne opady śniegu | `snow` |
| 77 | Snow grains | Ziarna śniegu | `snow` |
| 80 | Slight rain showers | Lekkie przelotne deszcze | `rain` |
| 81 | Moderate rain showers | Umiarkowane przelotne deszcze | `rain` |
| 82 | Violent rain showers | Gwałtowne przelotne deszcze | `rain` |
| 85 | Slight snow showers | Lekkie przelotne opady śniegu | `snow` |
| 86 | Heavy snow showers | Silne przelotne opady śniegu | `snow` |
| 95 | Thunderstorm | Burza | `storm` |
| 96 | Thunderstorm with slight hail | Burza z lekkim gradem | `storm` |
| 97 | Heavy thunderstorm | Silna burza | `storm` |
| 99 | Thunderstorm with heavy hail | Burza z silnym gradem | `storm` |

The `en`/`pl` entries are the reference texts and the fallback when
`i18n` is unavailable. The translations actually shown for the other
29 languages live in the `i18n_*.lua` group files and are reached
through `i18n.code_description`.

### `codes.UNKNOWN`

The fallback entry used for any code not in `MAP`:

```lua
codes.UNKNOWN = { en = "Unknown", pl = "Nieznana pogoda", icon = "unknown" }
```

### Icon keys

`icon_for` returns one of: `"sun"`, `"partly"`, `"cloud"`, `"fog"`,
`"drizzle"`, `"rain"`, `"snow"`, `"storm"`, `"unknown"`.
`render.draw_icon` knows how to draw each of these (plus `"unknown"`,
drawn as a `?`).

## API reference

### `codes.describe(code, lang)`

```lua
local text = codes.describe(code, lang)
```

Returns the human-readable description of a WMO code in the requested
language.

- **Parameters:**
  - `code` — `number|nil|any`. A WMO weather code, e.g. `71`. Any
    non-number (including `nil` and strings) is treated as unknown.
  - `lang` — `string|nil`. A language code from the 32 supported by
    `i18n` (e.g. `"pl"`, `"de"`, `"en"`). Any other value falls back
    to English.
- **Returns:** `string` — the description. Never `nil`, never raises.
- **Lookup order:**
  1. If `i18n` loads, `i18n.code_description(code, lang)` — the
     translation for that language, falling back to English inside
     `i18n` when the language has no entry for the code.
  2. If the code is unknown (no entry anywhere), the language's own
     `"unknown"` text from `i18n` (e.g. `"Nieznana pogoda"` for
     Polish, `"Unbekannt"` for German).
  3. If `i18n` cannot be loaded at all, the `en`/`pl` entry from
     `codes.MAP` (`pl` only when `lang == "pl"`, otherwise `en`),
     or `codes.UNKNOWN` for an unlisted code.
- **Errors:** none — this function is total by design.

```lua
codes.describe(0, "pl")   -- "Bezchmurnie"
codes.describe(0, "en")   -- "Clear sky"
codes.describe(71, "pl")  -- "Lekkie opady śniegu"
codes.describe(95, "en")  -- "Thunderstorm"
codes.describe(999, "pl") -- "Nieznana pogoda"
codes.describe(999, "en") -- "Unknown"
codes.describe(nil, "en") -- "Unknown"
codes.describe("x", "en") -- "Unknown"
```

### `codes.icon_for(code)`

```lua
local icon = codes.icon_for(code)
```

Returns the icon key for a WMO code, for `render.draw_icon`.

- **Parameters:**
  - `code` — `number|nil|any`. A WMO weather code.
- **Returns:** `string` — one of `"sun"`, `"partly"`, `"cloud"`,
  `"fog"`, `"drizzle"`, `"rain"`, `"snow"`, `"storm"`, or
  `"unknown"` for any code not in `MAP` (including `nil` and
  non-numbers).
- **Errors:** none.

```lua
codes.icon_for(0)   -- "sun"
codes.icon_for(2)   -- "partly"
codes.icon_for(3)   -- "cloud"
codes.icon_for(45)  -- "fog"
codes.icon_for(51)  -- "drizzle"
codes.icon_for(61)  -- "rain"
codes.icon_for(71)  -- "snow"
codes.icon_for(95)  -- "storm"
codes.icon_for(999) -- "unknown"
codes.icon_for(nil) -- "unknown"
```

## Examples

### Describe the current condition and pick an icon

```lua
package.path = "weather_screensaver.koplugin/?.lua;" .. package.path
local codes = require("weather_codes")

local code = 71  -- from the Open-Meteo response, w.weather_code
print(codes.describe(code, "de"))  -- "Leichter Schneefall" (German)
print(codes.describe(code, "pl"))  -- "Lekkie opady śniegu"
print(codes.icon_for(code))        -- "snow"
```

### Render every documented code (as the test suite does)

```lua
package.path = "weather_screensaver.koplugin/?.lua;" .. package.path
local codes = require("weather_codes")

local expected = { 0, 1, 2, 3, 45, 48, 51, 53, 55, 56, 57, 61, 63, 65,
                   66, 67, 71, 73, 75, 77, 80, 81, 82, 85, 86, 95, 96, 97, 99 }
for _, code in ipairs(expected) do
    assert(codes.MAP[code], "code " .. code .. " missing")
    assert(codes.MAP[code].en and codes.MAP[code].pl and codes.MAP[code].icon)
    assert(codes.describe(code, "en") ~= "Unknown")
end
print("all 29 documented codes mapped")
```

### Safe handling of a code the API invents tomorrow

```lua
package.path = "weather_screensaver.koplugin/?.lua;" .. package.path
local codes = require("weather_codes")

-- A future Open-Meteo code, a missing field, a corrupt value:
print(codes.describe(123, "en"))  -- "Unknown", no error
print(codes.icon_for(123))        -- "unknown", renders as "?"
```

## Notes / Caveats

- **Fallback behaviour is layered, not single.** `describe` prefers
  the `i18n` translation, then the language's own `"unknown"` text,
  then the `MAP` en/pl entry. That means an unknown code in Polish
  says `"Nieznana pogoda"` while the same code in German says
  `"Unbekannt"` — both are correct, and neither is a crash. If you
  change the fallback order, update `tests/test_weather_codes.lua`,
  which pins the Polish/English unknown strings.
- **`MAP` only carries `en` and `pl`.** Do not add a third language
  directly to `MAP` — translations for the other 29 languages live in
  `i18n_west.lua`, `i18n_north.lua`, `i18n_central.lua` and
  `i18n_east.lua`, and `describe` reaches them through `i18n`. Adding
  a field to a `MAP` entry is harmless but ignored by `describe`.
- **`icon_for` does not know about language.** Icons are language
  independent; only the description text is localised.
- **Codes are numbers, not strings.** Open-Meteo returns
  `weather_code` as a JSON number. If your decoder hands you the
  string `"71"`, `describe` treats it as unknown — convert with
  `tonumber` before calling, as `weather.lua` does when parsing.
- **Do not mutate `MAP` or `UNKNOWN` at runtime.** They are shared
  module state; changing an entry changes the description everywhere,
  including in tests.
