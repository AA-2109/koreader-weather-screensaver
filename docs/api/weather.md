# weather.lua — Open-Meteo client logic

`weather.lua` builds the Open-Meteo forecast URL for a validated
configuration and parses an already-decoded JSON response table into
the plain weather table the renderer consumes. It does **no network
I/O and uses no KOReader APIs**: the actual HTTP request lives in
`http_adapter.lua`, and JSON decoding lives in `json_min.lua` (or
KOReader's bundled libraries). That split makes this module fully
unit-testable on plain Lua 5.1 / LuaJIT and Lua 5.4.

The weather table it produces is the single data shape shared by
`generate.lua` and `render.lua`: if you change a field name here,
both of those modules need the same change.

## Dependencies

- `weather_codes` — `weather.describe()` delegates to
  `weather_codes.describe()` for the human-readable condition text
  (32 languages, English fallback).
- `config.lua` — only at the call site: `weather.build_url(cfg)`
  expects a **validated** config table (see `config.from_user()`).
  This module does not validate the config itself.

## API reference

### `weather.API_URL`

```lua
weather.API_URL -- "https://api.open-meteo.com/v1/forecast"
```

String constant. The Open-Meteo Forecast API endpoint. No API key is
needed or used.

### `weather.build_url(cfg)`

```lua
weather.build_url(cfg) --> string
```

Builds the forecast URL for a validated config table.

| Parameter | Type | Meaning |
|---|---|---|
| `cfg.latitude` | number, −90…90 | Location latitude in decimal degrees. |
| `cfg.longitude` | number, −180…180 | Location longitude in decimal degrees. |
| `cfg.timezone` | string, non-empty | IANA timezone, e.g. `"Europe/Warsaw"`. Percent-encoded in the URL (`/` becomes `%2F`). |
| `cfg.temperature_unit` | `"celsius"` or `"fahrenheit"` | Unit requested from the API. |
| `cfg.wind_speed_unit` | `"kmh"`, `"ms"`, `"mph"` or `"kn"` | Unit requested from the API. |

**Returns:** a URL string of the form

```
https://api.open-meteo.com/v1/forecast?latitude=52.23&longitude=21.01
  &current=temperature_2m,relative_humidity_2m,apparent_temperature,is_day,
  precipitation,weather_code,cloud_cover,pressure_msl,wind_speed_10m,
  wind_direction_10m,wind_gusts_10m
  &daily=weather_code,temperature_2m_max,temperature_2m_min,
  precipitation_probability_max
  &timezone=Europe%2FWarsaw&forecast_days=5
  &temperature_unit=celsius&wind_speed_unit=kmh
```

**Errors:** none — the function assumes the config was already
validated by `config.from_user()`. Passing an unvalidated table with
a missing field produces a malformed URL (e.g. `latitude=nil`)
instead of an error, so always validate first.

**Notes:**

- `forecast_days=5` is fixed: the classic renderer draws a 3-day strip and the forecast design draws a 4-day grid from the same data.
- The `current` and `daily` variable lists are fixed module constants
  (`CURRENT_VARS`, `DAILY_VARS`); adding a variable means adding it
  there, in `parse_response()`, and in the renderer.
- Only the timezone is percent-encoded (see `url_escape` below);
  latitude/longitude are inserted with `tostring()`.

### `weather.parse_response(data)`

```lua
weather.parse_response(data) --> weather_table|nil, err|nil
```

Parses a decoded Open-Meteo JSON table (a Lua table, not JSON text)
into a plain weather table.

| Parameter | Type | Meaning |
|---|---|---|
| `data` | table | Decoded JSON object from the Forecast API: a `current` object and an optional `daily` object. |

**Returns on success:** a weather table with these fields
(`nil` where the response omits an optional value):

| Field | Type | Source |
|---|---|---|
| `temperature` | number | `current.temperature_2m` (°C or °F, as requested) |
| `apparent_temperature` | number or nil | `current.apparent_temperature` (feels-like) |
| `humidity` | number or nil | `current.relative_humidity_2m` (%) |
| `is_day` | boolean | `current.is_day == 1` |
| `precipitation` | number or nil | `current.precipitation` (mm) |
| `weather_code` | number | `current.weather_code` (WMO code) |
| `cloud_cover` | number or nil | `current.cloud_cover` (%) |
| `pressure` | number or nil | `current.pressure_msl` (hPa) |
| `wind_speed` | number or nil | `current.wind_speed_10m` |
| `wind_direction` | number or nil | `current.wind_direction_10m` (degrees) |
| `wind_gusts` | number or nil | `current.wind_gusts_10m` |
| `time` | string or nil | `current.time` (ISO 8601, e.g. `"2026-12-08T14:30"`) |
| `daily` | table or nil | List of day tables, see below; `nil` when the response has no usable daily data |

Each `daily` entry is `{ date, weather_code, temp_max, temp_min,
precip_probability }`, taken positionally from the parallel
`daily.time`, `daily.weather_code`, `daily.temperature_2m_max`,
`daily.temperature_2m_min` and `daily.precipitation_probability_max`
arrays. A missing per-day array leaves that field `nil` for every
day; `daily` stays `nil` when `daily.time` is absent or empty.

**Returns on failure:** `nil, err` where `err` is one of:

| Condition | `err` |
|---|---|
| `data` is not a table | `"response is not a JSON object"` |
| `data.error` is set (API error object, e.g. daily rate limit) | `"Open-Meteo error: " .. tostring(data.error)` |
| `data.current` is not a table | `"response is missing 'current' weather"` |
| `current.temperature_2m` is not a number | `"response is missing 'current.temperature_2m'"` |
| `current.weather_code` is not a number | `"response is missing 'current.weather_code'"` |

Only `temperature_2m` and `weather_code` are required. Every other
field is optional, so a partial response still parses and renders
instead of failing the whole update.

### `weather.format_time(iso)`

```lua
weather.format_time(iso) --> string|nil
```

| Parameter | Type | Meaning |
|---|---|---|
| `iso` | string or anything | An ISO 8601 timestamp, e.g. `"2026-12-08T14:30"`. |

**Returns:** `"14:30"` for a timestamp containing `THH:MM`. A
non-string returns `nil`. Any other string passes through unchanged
(e.g. `"2026-12-08"` returns `"2026-12-08"`).

### `weather.format_day(date)`

```lua
weather.format_day(date) --> string
```

| Parameter | Type | Meaning |
|---|---|---|
| `date` | string or anything | An ISO date, e.g. `"2026-12-08"`. |

**Returns:** `"08.12"` (day.month, as used on the daily forecast
strip). A non-string returns `"?"`. A string that does not match
`YYYY-MM-DD` passes through unchanged.

### `weather.wind_compass(deg)`

```lua
weather.wind_compass(deg) --> string|nil
```

| Parameter | Type | Meaning |
|---|---|---|
| `deg` | number, 0–360 | Wind direction in degrees (0 = North, 90 = East). |

**Returns:** a 16-point compass label (`"N"`, `"NNE"`, `"NE"`,
`"ENE"`, `"E"`, `"ESE"`, `"SE"`, `"SSE"`, `"S"`, `"SSW"`, `"SW"`,
`"WSW"`, `"W"`, `"WNW"`, `"NW"`, `"NNW"`). Degrees are normalized
modulo 360 first, so `359` → `"N"` and `45` → `"NE"`. A non-number
returns `nil`.

### `weather.format_temperature(value, unit)`

```lua
weather.format_temperature(value, unit) --> string
```

| Parameter | Type | Meaning |
|---|---|---|
| `value` | number or nil | Temperature as returned by the API. |
| `unit` | `"celsius"` or `"fahrenheit"` | Unit to display. Any value other than `"fahrenheit"` displays °C. |

**Returns:** e.g. `-3.2` → `"-3°C"`, `21.6` → `"22°C"`,
`70` with `"fahrenheit"` → `"70°F"`. Values are rounded half-up
(`math.floor(value + 0.5)`); a small negative value such as `-0.2`
renders as `"0°C"`, never `"-0°C"`. A non-number returns `"—"`
(em dash), which the renderer shows for a missing temperature.

### `weather.format_wind_speed(value, unit)`

```lua
weather.format_wind_speed(value, unit) --> string
```

| Parameter | Type | Meaning |
|---|---|---|
| `value` | number or nil | Wind speed as returned by the API. |
| `unit` | `"kmh"`, `"ms"`, `"mph"` or `"kn"` | Unit to display. Any value other than `"ms"`, `"mph"` or `"kn"` displays km/h. |

**Returns:** e.g. `18.4, "kmh"` → `"18 km/h"`, `5, "ms"` →
`"5 m/s"`. Values are rounded half-up. A non-number returns `"—"`.

### `weather.describe(w, lang)`

```lua
weather.describe(w, lang) --> string
```

| Parameter | Type | Meaning |
|---|---|---|
| `w` | table or nil | A weather table (only `w.weather_code` is read). |
| `lang` | string | Language code, e.g. `"pl"`, `"de"`. Handled by `weather_codes`/`i18n`; unknown codes fall back to English. |

**Returns:** the human-readable condition for the weather code,
e.g. `weather.describe({ weather_code = 0 }, "pl")` →
`"Bezchmurnie"`. If `w` is `nil` or `w.weather_code` is not a
number, it returns the "unknown" description (`"Unknown"` in
English, `"Nieznana pogoda"` in Polish).

### Internal helpers

These are local to the module (not exported); they are listed here so
a contributor can find them.

- **`url_escape(s)`** — percent-encodes a string for a URL query
  value: every byte except `A–Z a–z 0–9 _ . - ~` becomes `%XX`
  (uppercase hex). Used only for `cfg.timezone` in `build_url`.
- **`is_num(v)`** — `type(v) == "number"`; the only type check used
  by the parser and the formatters.
- **`CURRENT_VARS`** — the 11 `current=` variables requested from
  the API (see `build_url` above).
- **`DAILY_VARS`** — the 4 `daily=` variables requested from the API.

## Examples

Run from the project root with the test suite's Lua (KOReader's
bundled LuaJIT works, as does `lua5.4`):

```lua
package.path = "weather_screensaver.koplugin/?.lua;" .. package.path
local weather = require("weather")
local config = require("config")
local json_min = require("json_min")

-- 1. Build the request URL from a validated config.
local cfg = config.from_user({})  -- defaults: Warsaw, pl, celsius, kmh
print(weather.build_url(cfg))
-- https://api.open-meteo.com/v1/forecast?latitude=52.23&longitude=21.01
--   &current=temperature_2m,...&daily=weather_code,...
--   &timezone=Europe%2FWarsaw&forecast_days=5
--   &temperature_unit=celsius&wind_speed_unit=kmh

-- 2. Parse a decoded response (decode the JSON text first).
local data = json_min.decode([[
  {"current": {"time": "2026-12-08T14:30", "temperature_2m": -3.2,
               "relative_humidity_2m": 80, "apparent_temperature": -7.1,
               "is_day": 1, "precipitation": 0.2, "weather_code": 71,
               "cloud_cover": 90, "pressure_msl": 1015.5,
               "wind_speed_10m": 18.4, "wind_direction_10m": 270,
               "wind_gusts_10m": 32.0},
   "daily": {"time": ["2026-12-08", "2026-12-09"],
             "weather_code": [71, 3],
             "temperature_2m_max": [0.5, 2.0],
             "temperature_2m_min": [-5.0, -3.0],
             "precipitation_probability_max": [80, 10]}}]])
local w, err = weather.parse_response(data)
assert(w and not err)
print(w.temperature, w.weather_code, #w.daily)  --> -3.2  71  2
print(w.daily[2].date, w.daily[2].temp_max)     --> 2026-12-09  2.0

-- 3. Format helpers.
print(weather.format_time("2026-12-08T14:30"))     --> 14:30
print(weather.format_day("2026-12-08"))            --> 08.12
print(weather.format_temperature(-3.2, "celsius"))  --> -3°C
print(weather.format_temperature(70, "fahrenheit")) --> 70°F
print(weather.format_wind_speed(18.4, "kmh"))      --> 18 km/h
print(weather.wind_compass(270))                    --> W
print(weather.describe(w, "pl"))                    --> Lekkie opady śniegu
print(weather.describe(w, "de"))                    --> Leichter Schneefall

-- 4. Error handling: a partial or broken response never crashes.
local w2, e2 = weather.parse_response({ current = { weather_code = 0 } })
print(w2, e2)  --> nil  response is missing 'current.temperature_2m'
local w3, e3 = weather.parse_response({ error = "Daily API request limit exceeded" })
print(w3, e3)  --> nil  Open-Meteo error: Daily API request limit exceeded
```

## Notes / Caveats

- **URL building and Open-Meteo parameters.** The module asks for
  exactly the variables the renderer needs — nothing more. If the
  renderer grows a new field (say, `uv_index`), add the variable to
  `CURRENT_VARS`, read it in `parse_response()`, and use it in
  `render.lua`; the URL follows automatically. The API is free with
  no key, but it has a daily request limit per IP; a limit response
  arrives as a normal JSON object with an `error` field, which
  `parse_response()` turns into an error (see the last example
  above) instead of a crash. `generate.lua` then keeps the last good
  image.
- **No validation here.** `build_url()` trusts its config table.
  Callers must run `config.from_user()` first; `generate.update()`
  does exactly that. Passing raw user input straight to `build_url()`
  can produce a malformed URL rather than an error.
- **Temperatures are unit-dependent.** `parse_response()` stores
  whatever unit the API returned (`temperature_unit` in the URL);
  `format_temperature()` only appends the unit suffix — it does not
  convert. The config and the URL must agree, which `config.lua`
  guarantees when the same `cfg` is used for both.
- **`is_day` is a boolean, not 0/1.** The API returns `is_day` as
  `0` or `1`; the parser converts it with `cur.is_day == 1`, so a
  missing `is_day` becomes `false`, not `nil`. Every other optional
  field stays `nil` when absent.
- **Daily arrays are positional.** The parser trusts that
  `daily.time[i]` lines up with `daily.weather_code[i]` etc. If the
  API ever returned ragged arrays, the shorter ones simply yield
  `nil` fields for the trailing days (see the local `at()` helper).
- **Rounding is half-up, not banker's rounding.** `21.5` → `22`,
  `-3.5` → `-3` (because `math.floor(-3.5 + 0.5)` is `-3`).
