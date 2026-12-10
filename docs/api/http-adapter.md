# http_adapter.lua — KOReader-only HTTP + JSON adapter

`http_adapter.lua` is the plugin's only touchpoint with KOReader's
network stack. It performs a plain HTTP(S) GET and decodes the JSON
response, trying KOReader's bundled JSON libraries first and falling
back to the pure-Lua `json_min.lua`. Every `require` inside it is
`pcall`-guarded, so a missing library degrades to a clean error
string instead of a crash — important on a Kindle, where the exact
set of bundled libraries varies by KOReader build.

This module is deliberately **not loaded by the test suite** (it
needs KOReader's `socket.http` / `ssl.https` / `ltn12`). The tests in
`tests/test_http_adapter.lua` load it with mocked network modules
instead; see the mocking example below.

> **Status: unverified on a real device.** The code was verified
> against KOReader source and third-party plugins that use the same
> calls (LuaSocket is bundled in KOReader; `rapidjson` is bundled;
> several plugins also use `require("json")`), and against the
> desktop KOReader emulator — where the VM egress proxy blocks
> KOReader's TLS, so a live fetch there fails with "Broken pipe"
> before any of this code's logic is exercised. A first live fetch on
> a real Paperwhite is still pending.

## Dependencies

- `json_min` — fallback JSON decoder (see `json-min.md`).
- `socket.http` + `ltn12` (LuaSocket, bundled with KOReader) —
  required; without them `fetch()` fails with a clean error.
- `ssl.https` (LuaSec, bundled with KOReader) — used for `https://`
  URLs when available. If it is missing, an `https://` URL falls
  back to plain `socket.http`, which cannot do TLS, so the request
  fails and the error is reported honestly.
- `socketutil` (KOReader) — optional; if present, its
  `set_timeout`/`reset_timeout` wrap the request. Absence is fine.
- `koreader_adapter.lua` — not required by this module, but the
  plugin calls `fetch()` through `koreader_adapter.run_networked()`,
  which gates network access on Wi-Fi (NetworkMgr/Trapper) when
  available. This module itself does **no** Wi-Fi gating.

## API reference

### `http_adapter.decode_json(text)`

```lua
http_adapter.decode_json(text) --> value|nil, err|nil
```

Decodes JSON text, trying KOReader's libraries first.

| Parameter | Type | Meaning |
|---|---|---|
| `text` | string | The JSON text to decode (normally an HTTP response body). |

**Behaviour, in order:**

1. `pcall(require, "rapidjson")` — if it loads and has a `decode`
   function, `pcall(rapidjson.decode, text)` is tried. A successful
   decode returning a non-`nil` value is returned immediately.
2. `pcall(require, "json")` — same pattern with `json.decode`.
3. Otherwise, `json_min.decode(text)` — see `json-min.md`.

**Returns:** the decoded Lua value on success. On failure it returns
whatever `json_min.decode()` returns: `nil, err` (e.g.
`"JSON parse error at byte N: ..."` or `"JSON input must be a
string"`).

**Notes:**

- Failures in steps 1 and 2 are **swallowed silently** — a
  `rapidjson` that errors, or one that returns `nil`, simply falls
  through to the next decoder. Only the `json_min` error (if any)
  reaches the caller, so an error string from this function always
  comes from the fallback decoder.
- A top-level JSON `null` decodes to `json_min.null` (a truthy
  sentinel table) when the fallback runs, and to whatever
  `rapidjson`/`json` produce when they run. Callers that need to
  distinguish "null" from "missing" should compare against
  `json_min.null` after a fallback decode.
- This function never raises and never touches the network.

### `http_adapter.fetch(url, timeout_seconds)`

```lua
http_adapter.fetch(url, timeout_seconds) --> body|nil, code|nil, err|nil
```

Performs a synchronous HTTP(S) GET and returns the response body.

| Parameter | Type | Meaning |
|---|---|---|
| `url` | string | Full URL, `http://...` or `https://...`. |
| `timeout_seconds` | number, optional, default `15` | Per-request timeout in seconds, assigned to `socket.http.TIMEOUT`. |

**Returns:** three values, always in this order:

| Case | `body` | `code` | `err` |
|---|---|---|---|
| Success (HTTP 200) | response body (string, may be `""`) | `200` | `nil` |
| HTTP error status (e.g. 404, 500, 429) | body received so far (string, possibly `""`) | the status code | `"HTTP <code>"` |
| LuaSocket missing (`socket.http` or `ltn12` not loadable) | `nil` | `nil` | `"LuaSocket (socket.http/ltn12) is not available"` |
| Request itself failed (no network, Wi-Fi off, TLS failure, DNS failure) | `nil` | `nil` | `"HTTP request failed (no network? Wi-Fi off?)"` |

**Details:**

- **Client selection.** `https://` URLs use `ssl.https` when it
  loads; anything else uses `socket.http`. The choice is made from
  the URL prefix (`string.sub(url, 1, 8) == "https://"`).
- **Timeouts.** `http.TIMEOUT` is set to `timeout_seconds` before
  the request. When KOReader's `socketutil` is available, its
  `set_timeout(socketutil.LARGE_BLOCK_TIMEOUT,
  socketutil.LARGE_TOTAL_TIMEOUT)` is applied before the request and
  `reset_timeout()` after it (both `pcall`-guarded).
- **Request.** A single GET with headers `User-Agent:
  koreader-weather-screensaver/0.1` and `Accept: application/json`,
  and an `ltn12.sink.table` collecting the body into chunks that are
  concatenated on return. The call is synchronous and blocks until
  the response (or timeout) — call it from a network-gated context
  (`koreader_adapter.run_networked()`), not from a UI draw handler.
- **No redirect handling.** The request table contains only `url`,
  `method`, `headers` and `sink`. In particular, **do not add a
  `redirect` field**: LuaSec's `ssl.https.request` explicitly
  rejects it (`"redirect not supported"`), and the request then
  fails before any network traffic (this was a real bug, fixed
  2026-12-10 — see the regression tests). Plain `socket.http`
  follows redirects by default, and Open-Meteo returns HTTP 200
  with no redirects, so no redirect handling is needed here.
- **Non-200 bodies are returned, not discarded.** A 500 response
  with an error body still yields `body, 500, "HTTP 500"`, so the
  caller can log or display the body. Callers must check `code`
  before decoding: `generate.update()` and
  `locations.handle_search_response()` both check `code ~= 200`
  before calling `decode_json()`, because decoding an error page (or
  an empty body) would produce a misleading "not a JSON object"
  error.

## Examples

The module needs KOReader, so the runnable example below uses the
same mocking pattern as `tests/test_http_adapter.lua`: stub
`socket.http`, `ssl.https` and `ltn12` in `package.loaded`, then
`require("http_adapter")`. Run from the project root with the test
suite's Lua:

```lua
package.path = "weather_screensaver.koplugin/?.lua;" .. package.path

-- 1. Stub the network modules the adapter needs.
package.loaded["ltn12"] = {
  sink = { table = function(t)
    return function(chunk)
      if chunk then t[#t + 1] = chunk end
      return true
    end
  end },
}
package.loaded["socket.http"] = {
  TIMEOUT = 15,
  request = function(req)
    -- Plain HTTP client: captures the request table for inspection.
    assert(req.redirect == nil, "redirect field must never be passed")
    req.sink('{"ok":true}')
    return 1, 200
  end,
}
-- Faithful to LuaSec: ssl.https rejects a redirect field.
package.loaded["ssl.https"] = {
  request = function(req)
    if req.redirect ~= nil then return nil, "redirect not supported" end
    req.sink('{"current":{"temperature_2m":-3.2,"weather_code":71}}')
    return 1, 200
  end,
}

-- 2. Now load the adapter (fresh, so it picks up the mocks).
package.loaded["http_adapter"] = nil
local http_adapter = require("http_adapter")

-- 3. Fetch + decode, the way generate.update() does it.
local body, code, err = http_adapter.fetch(
  "https://api.open-meteo.com/v1/forecast?latitude=52.23&longitude=21.01")
assert(code == 200 and not err)
local data = http_adapter.decode_json(body)
print(data.current.temperature_2m, data.current.weather_code)
--> -3.2  71

-- 4. A plain-http URL uses socket.http instead of ssl.https.
local body2, code2 = http_adapter.fetch("http://example.com/forecast")
print(code2, body2)  --> 200  {"ok":true}

-- 5. The guard that caught the real bug: a redirect field fails.
local ok, rerr = package.loaded["ssl.https"].request(
  { url = "https://example.com/", redirect = true })
print(ok, rerr)  --> nil  redirect not supported

-- 6. decode_json falls back to json_min when the KOReader
--    libraries are absent (they are, outside KOReader).
local v, e = http_adapter.decode_json('{"a":1}')
print(v.a, e)  --> 1  nil
```

On a real device the same calls work without any mocks — KOReader
provides `socket.http`, `ssl.https`, `ltn12`, `rapidjson` and
`socketutil` — but the fetch must run with Wi-Fi on, which is why
`main.lua` wraps it in `koreader_adapter.run_networked()`:

```lua
-- main.lua / generate.lua (real device, no mocks needed)
generate.decode_json = http_adapter.decode_json
local ok, info = generate.update(cfg,
  function(url) return http_adapter.fetch(url) end,
  output.write_png_atomic)
```

## Notes / Caveats

- **Never pass `redirect = true` (or any `redirect` field) in the
  request table.** LuaSec `ssl.https.request` rejects the field
  outright, so an HTTPS update would fail before any network traffic
  with a confusing error. `tests/test_http_adapter.lua` contains
  three regression tests for this: the https and http fetches assert
  the captured request has no `redirect` field, the mock proves
  LuaSec would reject one, and a source scan asserts
  `http_adapter.lua` contains no `redirect = true`. If you ever need
  redirect support, implement it manually (re-issue the request
  against the `Location` header) — do not re-add the field.
- **The error strings are user-facing.** `fetch()` returns short
  English messages (`"HTTP request failed (no network? Wi-Fi
  off?)"`) that `main.lua` shows in a popup. Keep them short and
  honest: the adapter cannot tell Wi-Fi-off from DNS failure from a
  TLS failure, and it says so.
- **Timeouts are best-effort.** `http.TIMEOUT` is a LuaSocket
  setting; `socketutil`'s large-block/total timeouts only apply when
  that KOReader module loads. A request can still hang longer than
  `timeout_seconds` on some networks — do not rely on it for UI
  responsiveness; the Wi-Fi gating in `koreader_adapter` is what
  keeps a failed update from blocking the reader.
- **Response bodies are held fully in memory.** The `ltn12` sink
  collects every chunk into a table that is concatenated on return.
  Open-Meteo responses are a few kilobytes, so this is fine; do not
  reuse `fetch()` for large downloads.
- **`decode_json` swallows library errors.** If `rapidjson` is
  present but chokes on a payload, the error is discarded and the
  next decoder is tried. That is intentional (a lenient chain beats
  a crash), but it means a systematically broken payload can cost
  three decode attempts. The payloads here are small, so the cost is
  negligible.
- **User-Agent is fixed.** The header identifies the plugin and its
  version (`koreader-weather-screensaver/0.1`). Bump the version
  string when the plugin version changes; Open-Meteo asks clients to
  identify themselves.
