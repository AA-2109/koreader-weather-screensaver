# `locations.lua` — Preset locations, custom locations, city search

`locations.lua` is the pure-Lua module behind the "Set location" menu.
It owns three things: the list of ten preset cities the user can pick
in one tap, parsing and validation of a custom location typed into the
menu dialog, and the Open-Meteo Geocoding city search ("Search city…").
It is pure Lua with no KOReader dependencies — the menu widgets live
in `main.lua`, the HTTP fetch lives in `http_adapter.lua`; this module
only builds the search URL, parses the search response, and turns
locations into validated configs.

A "location" in this module is always a plain table with exactly the
four location keys:

```lua
{ location_name = "Wrocław", latitude = 51.11, longitude = 17.04, timezone = "Europe/Warsaw" }
```

Search results add a fifth key, `display` (e.g. `"Wroclaw, Lower
Silesia, Poland"`), used only for the results dialog — it is stripped
before the location is saved (see `locations.apply`).

## Dependencies

- `config` (`config.lua`) — `locations.parse` and `locations.apply`
  validate through `config.from_user` / `config.validate`, so the menu
  can never save a location the rest of the plugin rejects. The
  validation rules (latitude −90…90, longitude −180…180, non-empty
  name/timezone) are `config`'s, not duplicated here.
- `locations.lua` is required by `main.lua` (menu, `setLocation`,
  `runCitySearch`, `showSearchResults`).

## Constants

### `locations.PRESETS`

An array of ten preset cities, in menu order:

| # | Name | Latitude | Longitude | Timezone |
|---|---|---|---|---|
| 1 | Warszawa | 52.23 | 21.01 | Europe/Warsaw |
| 2 | Wrocław | 51.11 | 17.04 | Europe/Warsaw |
| 3 | Kraków | 50.06 | 19.94 | Europe/Warsaw |
| 4 | Gdańsk | 54.35 | 18.65 | Europe/Warsaw |
| 5 | Poznań | 52.41 | 16.93 | Europe/Warsaw |
| 6 | Łódź | 51.76 | 19.46 | Europe/Warsaw |
| 7 | Berlin | 52.52 | 13.40 | Europe/Berlin |
| 8 | London | 51.50 | -0.12 | Europe/London |
| 9 | Paris | 48.85 | 2.35 | Europe/Paris |
| 10 | New York | 40.71 | -74.01 | America/New_York |

Every preset validates as a config via `config.from_user` (the test
suite checks this). Treat `PRESETS` as read-only data: `preset()` and
`list()` return fresh copies, so callers can never corrupt it by
accident — but nothing stops you from writing to the table directly,
so don't.

### `locations.GEOCODING_URL`

```lua
locations.GEOCODING_URL = "https://geocoding-api.open-meteo.com/v1/search"
```

The Open-Meteo Geocoding API endpoint — the same provider as the
weather fetch, also with no API key. `search_url` appends the query
parameters to it.

## API reference

### `locations.preset(name)`

```lua
local loc = locations.preset(name)
```

Returns a fresh copy of the preset with this name, or `nil` when there
is no such preset.

- **Parameters:**
  - `name` — `string`. The preset's `location_name`, e.g.
    `"Wrocław"`. Lookup is **case-sensitive**: `"wrocław"` returns
    `nil`.
- **Returns:** a location table with the four location keys, or `nil`.
  The returned table is a copy — mutating it does not affect
  `PRESETS`, and two calls return independent tables.
- **Errors:** none.

```lua
local w = locations.preset("Wrocław")
-- w.latitude == 51.11, w.longitude == 17.04, w.timezone == "Europe/Warsaw"
locations.preset("wrocław")  -- nil (case-sensitive)
locations.preset("Nowhere")  -- nil
```

### `locations.list()`

```lua
local list = locations.list()
```

Returns a fresh copy of the whole preset list, in menu order
(`PRESETS` order, Warszawa first, New York last).

- **Parameters:** none.
- **Returns:** an array of location tables (four keys each), one per
  preset. Every entry is a copy — mutating `list[1].latitude` does not
  change `PRESETS[1]`.
- **Errors:** none.

```lua
local list = locations.list()
assert(#list == 10 and list[1].location_name == "Warszawa")
```

### `locations.parse(name, lat_text, lon_text, timezone)`

```lua
local loc, errs = locations.parse(name, lat_text, lon_text, timezone)
```

Parses the four text fields of the custom-location dialog (all four
arrive as strings from the input widgets) into a location table.

- **Parameters:** all four are `string` (or `nil`, which is treated as
  empty):
  - `name` — location name, e.g. `"Kraków"`. Leading/trailing
    whitespace is trimmed. Must be non-empty after trimming.
  - `lat_text` — latitude as text, e.g. `"50.06"`. Trimmed, then
    converted with `tonumber`.
  - `lon_text` — longitude as text, e.g. `"19.94"`. Same handling.
  - `timezone` — IANA timezone, e.g. `"Europe/Warsaw"`. Trimmed.
    Must be non-empty after trimming. The value is **not** checked
    against a timezone database — any non-empty string passes here
    (the Open-Meteo API will reject a bogus one at fetch time).
- **Returns:** on success, a location table (only the four location
  keys), `nil`. On failure, `nil` plus an array of error strings.
- **Failure cases:**
  - **Non-numeric coordinates are rejected explicitly.** `"fifty"`
    or `""` for latitude/longitude returns `nil, { "latitude must be
    a number" }` (or the longitude equivalent). This check exists
    because `tonumber` returns `nil` for bad input, and merging `nil`
    over the defaults would silently keep the default coordinate —
    the bug the explicit check was written to prevent. Never remove
    it.
  - **Out-of-range coordinates** (latitude 91, longitude 181) fail
    in `config.validate` and return its error list.
  - **Empty name or timezone** (after trimming) fail in
    `config.validate`.
- **Errors:** none raised — failures are reported via return values.

```lua
local loc, errs = locations.parse("  Wrocław ", "51.11", "17.04", " Europe/Warsaw ")
-- loc.location_name == "Wrocław", loc.latitude == 51.11 (whitespace trimmed)

local bad, e = locations.parse("X", "fifty", "17", "Europe/Warsaw")
-- bad == nil, e == { "latitude must be a number" }

local bad2, e2 = locations.parse("", "51", "17", "Europe/Warsaw")
-- bad2 == nil (empty name rejected)
```

### `locations.apply(cfg, location)`

```lua
local cfg, errs = locations.apply(cfg, location)
```

Applies a location (a preset, a parsed custom location, or a search
result) to a config table and validates the result. Only the four
location keys change; **everything else is preserved** — language,
units, screen size, design, output path, and so on.

- **Parameters:**
  - `cfg` — `table`. A config table (usually `config.defaults()` or
    the stored settings). It is **not mutated**: `apply` copies it
    first and validates the copy.
  - `location` — `table`. A location table. Only the four location
    keys are read; any extra fields (`display`, `country`, …) are
    ignored and do **not** end up in the returned config. A key that
    is `nil` in `location` leaves the existing value untouched.
- **Returns:** on success, the new validated config table, `nil`. On
  failure, `nil` plus an array of error strings from
  `config.validate`, and the input `cfg` is unchanged.
- **Errors:** none raised.

```lua
local updated, errs = locations.apply(config.defaults(), locations.preset("Wrocław"))
-- updated.location_name == "Wrocław", updated.latitude == 51.11
-- updated.language == "pl", updated.screen_width == 1072 (untouched)

-- a search result carries extra fields; they are dropped:
local updated2 = locations.apply(config.defaults(), {
    location_name = "Wroclaw", latitude = 51.1, longitude = 17.03,
    timezone = "Europe/Warsaw",
    display = "Wroclaw, Lower Silesia, Poland", country = "Poland",
})
-- updated2.display == nil, updated2.country == nil

-- an invalid location fails and leaves the old config alone:
local bad, e = locations.apply(config.defaults(),
    { location_name = "X", latitude = 200, longitude = 0, timezone = "Europe/Warsaw" })
-- bad == nil, e ~= nil
```

### `locations.search_url(name, count)`

```lua
local url = locations.search_url(name, count)
```

Builds the Geocoding API URL for a city-name query.

- **Parameters:**
  - `name` — `string`. The city name as typed by the user, e.g.
    `"Wrocław"` or `"New York"`. Leading/trailing whitespace is
    trimmed. The name is percent-encoded before it goes into the
    URL, so non-ASCII letters are never sent raw (`"ł"` becomes
    `%C5%82`, a space becomes `%20`).
  - `count` — `number|nil`, optional. Maximum number of results,
    default `6`. Passed through as `count=<n>`; it is not
    range-checked here, so keep it small (the results dialog shows
    one button per result).
- **Returns:** `string` — the full URL, always with
  `language=en&format=json` (the results are matched by coordinates,
  so the API language only affects the returned display names), or
  `nil` when the trimmed name is empty (`""` or `"   "`).
- **Errors:** none.

```lua
locations.search_url("Wrocław")
-- "https://geocoding-api.open-meteo.com/v1/search?name=Wroc%C5%82aw&count=6&language=en&format=json"
locations.search_url("New York", 3)
-- "...?name=New%20York&count=3&language=en&format=json"
locations.search_url("")     -- nil
locations.search_url("   ")  -- nil
```

### `locations.parse_search_results(data)`

```lua
local list, errs = locations.parse_search_results(data)
```

Parses a decoded Geocoding API response (a Lua table produced by a
JSON decoder) into a list of locations for the results dialog.

- **Parameters:**
  - `data` — `table`. The decoded JSON object. Expected shape:
    `{ results = { { name = "...", latitude = ..., longitude = ...,
    timezone = "...", admin1 = "...", country = "..." }, ... } }`.
    `admin1` (region) and `country` are optional.
- **Returns:** on success, an array of location tables, `nil`. Each
  entry has the four location keys plus `display`, a string of the
  form `"City, Region, Country"` (parts are omitted when missing, so
  a result with no region is `"Gdansk, Poland"` and one with neither
  is just `"Gdansk"`). On failure, `nil` plus an array of error
  strings.
- **Failure / edge cases:**
  - `data` is not a table (e.g. `nil`, a string) →
    `nil, { "search response was not a JSON object" }`.
  - `data.results` exists but is not a table →
    `nil, { "search response has no results list" }`.
  - `data` has no `results` key at all (the API's no-match response,
    which only carries `generationtime_ms`) → an **empty list**, not
    an error. The caller shows "no city found" for this case.
  - An entry missing `name`, `latitude`, `longitude` or `timezone`
    (or with the wrong types) is **skipped silently** — one broken
    entry does not fail the whole search, and a response whose
    entries are all broken yields an empty list.

```lua
local list, errs = locations.parse_search_results({
    results = {
        { name = "Wroclaw", latitude = 51.10286, longitude = 17.03006,
          timezone = "Europe/Warsaw", country = "Poland", admin1 = "Lower Silesia" },
        { name = "Wrocławki", latitude = 53.25189, longitude = 18.60434,
          timezone = "Europe/Warsaw", country = "Poland", admin1 = "Kujawsko-Pomorskie" },
    },
})
-- #list == 2
-- list[1].display == "Wroclaw, Lower Silesia, Poland"
-- list[1].location_name == "Wroclaw", list[1].latitude == 51.10286

local empty = locations.parse_search_results({ generationtime_ms = 0.14 })
-- empty == {} (no matches, not an error)

local bad, e = locations.parse_search_results(nil)
-- bad == nil, e == { "search response was not a JSON object" }
```

### `locations.handle_search_response(body, code, err, decode_fn)`

```lua
local results, errs = locations.handle_search_response(body, code, err, decode_fn)
```

Handles a completed geocoding fetch end to end: checks the transport
result **before** decoding, then decodes and parses. This is the
function `main.lua`'s `runCitySearch` calls, and the one place where
the search flow's error messages are decided.

- **Parameters:**
  - `body` — `string|nil`. The raw HTTP response body, as returned by
    `http_adapter.fetch`. Note that `fetch` returns a non-nil
    (possibly empty) body even on a non-200 response — that is exactly
    why the transport check comes first.
  - `code` — `number|nil`. The HTTP status code.
  - `err` — `string|nil`. The transport error, e.g. `"Broken pipe"`.
  - `decode_fn` — `function`. A JSON decoder taking the body string
    and returning a table. On the device this is
    `http_adapter.decode_json`; in tests it is `json_min.decode` or a
    stub.
- **Returns:** on success, an array of locations (as in
  `parse_search_results`, possibly empty), `nil`. On failure, `nil`
  plus an array of error strings.
- **Failure cases, in check order:**
  1. `body` is `nil` → `nil, { "network error: <err>" }` (or
     `"network error: HTTP <code>"` when `err` is also nil). The
     network is blamed, not the JSON — this is the regression fix
     from emulator run 4, where a failed fetch had produced the
     misleading "search response was not a JSON object".
  2. `code ~= 200` → `nil, { "Open-Meteo returned HTTP <code>" }`
     (e.g. `"Open-Meteo returned HTTP 500"`).
  3. `decode_fn` raises (wrapped in `pcall`) →
     `nil, { "could not read the search results" }`.
  4. Otherwise the decoded table is passed to
     `parse_search_results`, whose failures are returned as-is.
- **Errors:** none raised — a decoder that throws is caught by the
  `pcall` and reported as case 3.

```lua
local function fake_decode(body) return { results = {} } end

local r1, e1 = locations.handle_search_response(nil, nil, "Broken pipe", fake_decode)
-- r1 == nil, e1 == { "network error: Broken pipe" }

local r2, e2 = locations.handle_search_response("", 500, "HTTP 500", fake_decode)
-- r2 == nil, e2 == { "Open-Meteo returned HTTP 500" }

local r3 = locations.handle_search_response("{}", 200, nil, function(_)
    return { results = {
        { name = "Gdynia", latitude = 54.52, longitude = 18.55,
          timezone = "Europe/Warsaw", country = "Poland" } } }
end)
-- #r3 == 1, r3[1].location_name == "Gdynia"

local r4, e4 = locations.handle_search_response("not json", 200, nil,
    function(_) error("bad json") end)
-- r4 == nil, e4 == { "could not read the search results" }
```

## Internal helpers

These are local to the module (not exported); they are documented here
because you will meet them if you read the source.

### `trim(s)` (local)

Returns `s` with leading and trailing whitespace removed
(`string.gsub(s, "^%s*(.-)%s*$", "%1")`). A non-string argument
(including `nil`) returns `""` instead of erroring, which is what
lets `parse` and `search_url` treat missing fields as empty.

### `url_encode(s)` (local)

Percent-encodes every byte that is not an unreserved character
(`A–Z a–z 0–9 - _ . ~`), as `%XX` with uppercase hex. Used by
`search_url` for the city name. Note it operates on bytes, so a
multi-byte UTF-8 letter such as `ł` is encoded byte by byte
(`%C5%82`) — correct for a URL query.

## Examples

### Pick a preset and apply it to the stored config

```lua
package.path = "weather_screensaver.koplugin/?.lua;" .. package.path
local config = require("config")
local locations = require("locations")

local cfg, errs = locations.apply(config.defaults(), locations.preset("Kraków"))
assert(cfg, table.concat(errs or {}, "; "))
print(cfg.location_name, cfg.latitude, cfg.longitude)
-- Kraków  50.06  19.94
```

### Full search flow (as main.lua does it, with a stubbed fetch)

```lua
package.path = "weather_screensaver.koplugin/?.lua;" .. package.path
local config = require("config")
local locations = require("locations")
local json_min = require("json_min")

-- 1. Build the URL (nil when the user typed nothing).
local url = locations.search_url("Gdynia")
assert(url)

-- 2. Fetch it (on the device: http_adapter.fetch(url)).
--    Here we fake the response body:
local body = [[{"results":[{"name":"Gdynia","latitude":54.51889,"longitude":18.53054,
  "timezone":"Europe/Warsaw","country":"Poland","admin1":"Pomerania"}]}]]

-- 3. Handle the response (transport check, decode, parse).
local results, errs = locations.handle_search_response(
    body, 200, nil, json_min.decode)
assert(results, table.concat(errs or {}, "; "))
print(results[1].display)  -- "Gdynia, Pomerania, Poland"

-- 4. Apply the picked result.
local cfg = locations.apply(config.defaults(), results[1])
print(cfg.location_name, cfg.latitude)  -- Gdynia  54.51889
```

## Notes / Caveats

- **`parse` rejects non-numeric coordinates explicitly — do not
  "simplify" it away.** `tonumber("fifty")` is `nil`, and `config.merge`
  skips `nil` values, so without the explicit check a typo in the
  latitude field would silently keep the previous (default) latitude
  and the dialog would appear to accept garbage. The check is covered
  by a regression test (`test_locations.lua`, "parse rejects
  non-numeric coordinates and empty fields").
- **Preset lookup is case-sensitive.** `preset("wrocław")` is `nil`
  even though `preset("Wrocław")` works. The menu only ever passes
  exact preset names, so this is fine — but a search box must not use
  `preset()` for user-typed text; that is what `search_url` is for.
- **`apply` never mutates its input config.** It copies the table
  first. If you need the old config afterwards (e.g. to keep it on
  validation failure), the caller's copy is untouched — the test
  "apply rejects an invalid location and keeps the old config" pins
  this.
- **Search results are validated twice.** `parse_search_results`
  already drops entries without coordinates/timezone, and `apply`
  re-validates the picked result through `config.validate` before it
  is saved. A result that passes the first check cannot fail the
  second unless the API returns out-of-range coordinates.
- **The API returns names without Polish diacritics** when
  `language=en` is requested (`"Wroclaw"` instead of `"Wrocław"`).
  That is expected: the name is only a display label and the
  coordinates/timezone are what matter. The `display` string is built
  from the API's own `name`, `admin1` and `country` fields, so it
  inherits that spelling.
- **`handle_search_response` checks transport before decoding.**
  `http_adapter.fetch` returns a (possibly empty) body even when the
  request fails, so decoding first would blame the JSON for a network
  failure. Keep the order: `body == nil` → `code ~= 200` → decode →
  parse. The same rule applies to `generate.update`.
- **`search_url` does not validate `count`.** Passing `0`, a negative
  number or a huge number produces a URL the API will answer
  unpredictably (or reject). The menu always passes `nil` (default 6);
  keep it that way unless you add a check.
