# `generate.lua` — Update orchestration

Pure-Lua orchestrator for one weather update. `generate.update`
runs the whole pipeline — fetch the Open-Meteo response, decode and
parse it, render the PNG with `render.lua`, write it to disk — with
**every side effect injected** as a function argument, so the module
has no network, filesystem or KOReader dependencies of its own and
is fully unit-testable off-device. On the device, `main.lua` wires
it to the real fetcher and writer; in tests, both are fakes.

The one invariant this module exists to enforce: **on any failure
before the write step, the write function is never called**, so the
last good screensaver image on disk is preserved. Network errors,
HTTP ≠ 200, malformed JSON and missing fields all abort the update
before anything is written.

## Dependencies

| Module | Used for |
|---|---|
| `weather` | `weather.build_url(cfg)` — Open-Meteo URL; `weather.parse_response(decoded)` — JSON table → weather table; `weather.format_temperature`, `weather.describe`, `weather.format_time` — the success `info` table |
| `render` | `render.render(w, cfg)` — weather table → `{ png, ... }` |
| `json_min` | `json_min.decode(body)` — the bundled pure-Lua JSON decoder, used as the default by `generate.decode_json` |

Load it with the plugin directory on `package.path` (as the test
suite does):

```lua
package.path = "weather_screensaver.koplugin/?.lua;" .. package.path
local generate = require("generate")
local config = require("config")
```

## API reference

### `generate.update(cfg, fetch_fn, write_fn)`

```lua
ok, info_or_err = generate.update(cfg, fetch_fn, write_fn)
```

Runs one complete update:

1. `url = weather.build_url(cfg)` — builds the Open-Meteo forecast
   URL from the config (location, units, timezone).
2. `body, code, err = fetch_fn(url)` — fetches the response.
3. `decoded, derr = generate.decode_json(body)` — decodes the JSON.
4. `w, perr = weather.parse_response(decoded)` — parses it into a
   weather table.
5. `rendered = render.render(w, cfg)` — renders the PNG.
6. `ok, werr = write_fn(cfg.output_path, rendered.png)` — writes it.

| Parameter | Type | Meaning |
|---|---|---|
| `cfg` | table | Validated config, as produced by `config.defaults()` / `config.from_user()`. Fields read: everything `weather.build_url` and `render.render` need — `latitude`, `longitude`, `timezone`, `location_name`, `language`, `temperature_unit`, `wind_speed_unit`, `screen_width`, `screen_height`, `design`, `show_daily` — plus `output_path`, the destination passed to `write_fn` |
| `fetch_fn` | function | `body, code, err = fetch_fn(url)`. `url` is a string. On success it must return the response body (string), the HTTP status code (number, `200` expected) and `nil` as the third value. On transport failure it must return `nil` as the body, the code (or `nil`), and an error string. On the device this is `function(url) return http_adapter.fetch(url) end` |
| `write_fn` | function | `ok, err = write_fn(path, png_bytes)`. `path` is `cfg.output_path`; `png_bytes` is the PNG string from `render.render`. Must return `true` on success, or `false` plus an error string on failure. On the device this is `output.write_png_atomic`, which creates the parent directory and writes atomically via a `.tmp` file + rename |

**Returns:** two values.

- On success: `true, info` where `info` is a table:
  - `info.path` (string) — `cfg.output_path`, where the PNG was written.
  - `info.temperature` (string) — formatted current temperature, e.g. `"3°C"` (`weather.format_temperature` with `cfg.temperature_unit`).
  - `info.condition` (string) — localised condition description, e.g. `"Light snow"` (`weather.describe` with `cfg.language`).
  - `info.updated_at` (string) — the weather timestamp formatted by `weather.format_time(w.time)` (the `HH:MM` part of the ISO time).
- On failure: `false, err` where `err` is a human-readable string
  (see the error table below). `write_fn` is **not** called.

**Errors** — `generate.update` never raises a Lua error for a bad
response; every failure is a `false, "message"` return:

| Failure | Returned `err` | `write_fn` called? |
|---|---|---|
| `fetch_fn` returns `nil` body (transport failure) | `"network error: <err>"` — the fetcher's error string, or `"HTTP <code>"` when the fetcher gave no error string | No |
| HTTP status `code ~= 200` (body present) | `"Open-Meteo returned HTTP <code>"`, e.g. `"Open-Meteo returned HTTP 500"` | No |
| `generate.decode_json` fails | `"invalid JSON from Open-Meteo: <decoder error>"` | No |
| `weather.parse_response` fails (missing fields, wrong shapes) | The parser's own error string, passed through unchanged | No |
| `write_fn` returns `false` | `"cannot save screensaver image: <write error>"` | Yes (it failed) |

Note the ordering: the transport check (`not body`) comes before
the status check, and the status check (`code ~= 200`) comes before
decoding — so a failed fetch with an empty body is reported as a
network/HTTP problem, never as a JSON problem. (The same
check-transport-first pattern is used by
`locations.handle_search_response` for city search.)

**Nil cases:** if `fetch_fn` returns `nil, nil, nil` (no body, no
code, no error string), the error is `"network error: HTTP nil"`.
If `cfg` is not a validated config, `weather.build_url` /
`render.render` may raise — validate with `config.from_user`
before calling, as `main.lua` does via `getConfig()`.

### `generate.decode_json(body)`

```lua
decoded, err = generate.decode_json(body)
```

Decodes a JSON string into a Lua table. This is a plain module
field (a function value on the `generate` table), **deliberately
overridable**: on the device, `main.lua` replaces it before
updating —

```lua
generate.decode_json = http_adapter.decode_json
```

— so the real decoder chain runs (`rapidjson`, then `json`, then
the bundled `json_min` fallback). The default, as shipped, is the
bundled pure-Lua decoder:

```lua
local json_min = require("json_min")
function generate.decode_json(body)
    return json_min.decode(body)
end
```

| Parameter | Type | Meaning |
|---|---|---|
| `body` | string | Raw JSON text from the Open-Meteo response |

**Returns:** `decoded, err` — the decoded Lua table on success
(`nil, err` on failure, with `err` the decoder's error string).
`generate.update` prefixes a decode failure with
`"invalid JSON from Open-Meteo: "`.

**Overriding it:** assign a new function to the field
(`generate.decode_json = my_decoder`) before calling
`generate.update`. The replacement must take one string argument
and return `table, nil` on success / `nil, err` on failure. The
tests use this to check the default: `generate.decode_json('{"a":1}')`
returns `{ a = 1 }`, and `generate.decode_json('{bad')` returns
`nil` plus an error. Restore the default by re-requiring the
module or re-assigning `json_min.decode` — there is no separate
“reset” function, so tests that override it should save and restore
the old value.

## Examples

### Happy path with injected fakes (as in `tests/test_generate.lua`)

```lua
package.path = "weather_screensaver.koplugin/?.lua;" .. package.path
local generate = require("generate")
local config = require("config")

local VALID_JSON = [[{"current":{"time":"2026-12-08T14:30","temperature_2m":2.5,
  "weather_code":2,"relative_humidity_2m":60,"wind_speed_10m":10},
  "daily":{"time":["2026-12-08"],"weather_code":[2],
  "temperature_2m_max":[4],"temperature_2m_min":[0],
  "precipitation_probability_max":[5]}}]]

local cfg = config.from_user({ screen_width = 320, screen_height = 240,
                               output_path = "/tmp/weather.png",
                               language = "en" }) -- so info.condition is English

local writes = {}
local function fake_writer(path, data)
    writes[#writes + 1] = { path = path, data = data }
    return true
end

local ok, info = generate.update(cfg,
    function(url)
        assert(string.find(url, "api.open-meteo.com", 1, true))
        return VALID_JSON, 200, nil
    end, fake_writer)

assert(ok, tostring(info))
assert(#writes == 1 and writes[1].path == "/tmp/weather.png")
assert(string.sub(writes[1].data, 1, 8) == string.char(137, 80, 78, 71, 13, 10, 26, 10)) -- PNG signature
print(info.temperature, info.condition, info.updated_at) -- e.g. "3°C", "Partly cloudy", "14:30"
```

### Every failure mode writes nothing

```lua
package.path = "weather_screensaver.koplugin/?.lua;" .. package.path
local generate = require("generate")
local config = require("config")

local cfg = config.from_user({ screen_width = 320, screen_height = 240,
                               output_path = "/tmp/weather.png" })
local writes = {}
local function counting_writer(path, data)
    writes[#writes + 1] = path
    return true
end

-- 1. Network failure: fetch returns nil body.
local ok, err = generate.update(cfg,
    function(url) return nil, nil, "no route to host" end, counting_writer)
print(ok, err) -- false, "network error: no route to host"

-- 2. HTTP 500: body present, status wrong.
ok, err = generate.update(cfg,
    function(url) return "server error", 500, nil end, counting_writer)
print(ok, err) -- false, "Open-Meteo returned HTTP 500"

-- 3. Malformed JSON with a 200 status.
ok, err = generate.update(cfg,
    function(url) return "{not json", 200, nil end, counting_writer)
print(ok, err) -- false, "invalid JSON from Open-Meteo: ..."

assert(#writes == 0, "nothing may be written on failure")
```

### Wiring the real fetcher and writer (as in `main.lua`)

```lua
-- main.lua: WeatherScreensaver:updateNow()
local generate = require("generate")
local http_adapter = require("http_adapter")
local output = require("output")

-- Plug the real JSON decoder chain in (rapidjson / json / json_min).
generate.decode_json = http_adapter.decode_json

local function do_update()
    local ok, info = generate.update(cfg,
        function(url) return http_adapter.fetch(url) end,
        output.write_png_atomic)
    if ok then
        -- info.path, info.temperature, info.condition, info.updated_at
        print("Weather screensaver updated: " .. info.temperature
              .. " — " .. info.condition .. "\n" .. info.path)
    else
        -- info is the error string here; the last good image was kept.
        print("Weather update failed: " .. tostring(info)
              .. "\nLast good image was kept.")
    end
end
-- On the device this runs under Wi-Fi gating:
-- koreader_adapter.run_networked(do_update)
```

## Notes / Caveats

- **Never writes on failure.** This is the module's core guarantee
  and the thing the tests pin down (`tests/test_generate.lua`:
  network failure, HTTP 500, malformed JSON and missing fields all
  assert zero writes; `tests/test_e2e.lua` proves the same guarantee
  on real files on disk — a failed update leaves the previous PNG
  byte-identical). The write is the *last* step, after fetch,
  decode, parse and render have all succeeded — so a half-rendered
  or stale image can never clobber the good one. `main.lua` relies
  on this when it reports “Last good image was kept.”
- **The write itself can still fail.** A `false` from `write_fn`
  (e.g. the destination directory is not writable) is reported as
  `"cannot save screensaver image: ..."`. On the device,
  `output.write_png_atomic` creates the parent directory first, so
  a missing `screensaver/` folder is not a failure — but a genuinely
  unwritable path still is.
- **No retries, no timeouts, no caching.** `generate.update` makes
  exactly one fetch attempt and returns. Retry policy, Wi-Fi
  gating and scheduling live in the caller (`main.lua` /
  `koreader_adapter.run_networked`).
- **The fetch contract is `body, code, err`.** A fetcher that
  returns only a body, or that raises on failure instead of
  returning `nil, code, err`, breaks the error reporting — the
  transport check in step 2 depends on `body == nil` meaning
  “the request never completed”. `http_adapter.fetch` follows
  this contract.
- **`decode_json` is global mutable state.** Replacing it affects
  every later `generate.update` call in the same process. On the
  device it is set once in `updateNow()` before the update runs;
  if you override it in a test, save and restore the previous
  value so other tests keep the bundled decoder.
- **No network calls in tests.** The fetcher is always mocked
  (`tests/test_generate.lua`), so this module's tests run offline
  and deterministically. A live end-to-end check still needs a
  real device: the desktop KOReader emulator cannot verify the
  fetch because the VM egress proxy blocks KOReader's TLS
  (“Broken pipe” — see `WORKLOG.md`).
