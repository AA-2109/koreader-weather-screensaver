# json_min.lua — minimal pure-Lua JSON decoder

`json_min.lua` is a small, dependency-free JSON **decoder** (no
encoder). It exists as the last resort in the decode chain:
`http_adapter.decode_json()` tries KOReader's bundled `rapidjson`,
then `json`, and only falls back to this module when neither is
available. Because it is pure Lua with no requires of its own, it
runs unchanged on plain Lua 5.1 / LuaJIT (KOReader) and Lua 5.4
(tests/CI) alike, and it is what the test suite uses to decode
fixtures.

## Dependencies

None. The module requires nothing and has no global state.

## API reference

### `json_min.null`

```lua
json_min.null -- a unique empty table, the sentinel for JSON null
```

A single shared empty table used as the decoded value of JSON
`null`, because Lua has no null of its own and `nil` would delete
the key from the result table.

**Important:** the sentinel is a table, so it is **truthy**.
`if v.f then ... end` is true when the JSON value was `null`.
Test for null explicitly:

```lua
if v.f == json_min.null then print("field was JSON null") end
if v.missing == nil then print("field was absent") end
```

A missing key decodes to `nil`; a present-but-null key decodes to
`json_min.null`. The two are distinguishable exactly this way.

### `json_min.decode(text)`

```lua
json_min.decode(text) --> value|nil, err|nil
```

Decodes one complete JSON value.

| Parameter | Type | Meaning |
|---|---|---|
| `text` | string | The JSON text to decode. Must be a string; anything else is an error, not a crash. |

**Returns on success:** the decoded Lua value:

| JSON | Lua |
|---|---|
| object `{...}` | table with string keys |
| array `[...]` | table with 1-based integer keys |
| string `"..."` | string (UTF-8; escapes resolved, see below) |
| number | number (integer or float — Lua has one number type) |
| `true` / `false` | boolean |
| `null` | `json_min.null` (see above) |

**Returns on failure:** `nil, err` where `err` is a string:

| Condition | `err` |
|---|---|
| `text` is not a string | `"JSON input must be a string"` |
| Malformed JSON | `"JSON parse error at byte N: <detail>"`, where `N` is the 1-based byte position of the failure |
| Valid value followed by extra data | `"JSON parse error at byte N: trailing data"` |

Error details include `unexpected character 'x'`, `invalid number`,
`invalid \u escape`, `invalid escape \x`, `unterminated string`,
`expected ',' or ']' in array`, `expected string key in object`,
`expected ':' in object` and `expected ',' or '}' in object`.

**Strings.** Escape sequences `\"`, `\\`, `\/`, `\b`, `\f`, `\n`,
`\r`, `\t` are decoded, and `\uXXXX` escapes are converted to UTF-8,
including surrogate pairs (`\uD83D\uDE00` → the single emoji code
point U+1F600). An unpaired high surrogate is encoded as-is.

**Numbers.** Accepted characters are digits, `.`, `e`/`E`, `+` and
`-`; the collected token is passed to `tonumber()`, so `1`, `-3.2`,
`1.5e3` and `1e-2` decode, while a token `tonumber()` rejects
(`1..2`, `1e`) is an `invalid number` error.

### Internal helpers

The parser is a small recursive-descent parser. The methods below
are on the local `Parser` class (created by `Parser.new(text)`);
they are listed here so a contributor can find them, but they are
not part of the public API — call `json_min.decode()`, not the
parser, from other modules.

- **`Parser.new(text)`** — returns a parser with `text`, `pos = 1`
  and `len = #text`. The parser is single-use; `decode()` creates a
  fresh one per call.
- **`Parser:error(msg)`** — returns `nil, "JSON parse error at byte
  <pos>: <msg>"`. It does not raise; errors propagate as return
  values up the call chain.
- **`Parser:skip_ws()`** — advances `pos` past spaces, tabs, `\n`
  and `\r`.
- **`Parser:peek()`** — the single character at `pos`, or `""` at
  end of input.
- **`Parser:parse_value()`** — dispatches on the next character:
  `{` → object, `[` → array, `"` → string, `t`/`f`/`n` → literal,
  `-`/digit → number, anything else → error.
- **`Parser:parse_literal(word, value)`** — matches the exact word
  (`"true"`, `"false"`, `"null"`) and returns `value`; a mismatch is
  an `invalid literal` error.
- **`Parser:parse_number()`** — collects number characters, then
  `tonumber()`; `nil` from `tonumber()` is an `invalid number` error.
- **`Parser:parse_string()`** — consumes a quoted string, resolving
  escapes and `\uXXXX` sequences (see above); an unterminated string
  is an error. The `ESCAPES` table maps the one-letter escapes.
- **`Parser:parse_array()`** — parses `[v, v, ...]` into a 1-based
  list; `[]` returns an empty table.
- **`Parser:parse_object()`** — parses `{"k": v, ...}` into a table;
  `{}` returns an empty table. Duplicate keys overwrite — the last
  value wins, with no error.
- **`utf8_encode(code)`** — local function encoding one Unicode code
  point as 1–4 UTF-8 bytes.

## Examples

Run from the project root with the test suite's Lua:

```lua
package.path = "weather_screensaver.koplugin/?.lua;" .. package.path
local json_min = require("json_min")

-- 1. Objects, arrays, scalars, null.
local v, err = json_min.decode(
  '{"a":1,"b":[1,2,3],"c":{"d":"x"},"e":true,"f":null,"g":1.5}')
assert(not err)
print(v.a, v.b[2], v.c.d, v.e, v.g)  --> 1  2  x  true  1.5
print(v.f == json_min.null)          --> true
print(v.missing == nil)              --> true (absent key, not null)

-- 2. String escapes and \uXXXX, including a surrogate pair.
local s = json_min.decode('"a\\n\\u00f3\\u0041"')
print(s)  --> a<newline>óA
local emoji = json_min.decode('"\\uD83D\\uDE00"')
print(#emoji)  --> 4 (one 4-byte UTF-8 character)

-- 3. An Open-Meteo-shaped payload, the module's real workload.
local body = '{"latitude":52.23,"longitude":21.01,'
  .. '"current":{"time":"2026-12-08T14:30",'
  .. '"temperature_2m":-3.2,"weather_code":71}}'
local data = json_min.decode(body)
print(data.current.temperature_2m, data.current.weather_code)
--> -3.2  71

-- 4. Malformed input returns nil + error, never a crash.
local bad, e1 = json_min.decode('{"a": }')
print(bad, e1)
--> nil  JSON parse error at byte 7: unexpected character '}'
local bad2, e2 = json_min.decode('{"a":1} trailing')
print(bad2, e2)
--> nil  JSON parse error at byte 9: trailing data
local bad3, e3 = json_min.decode(nil)
print(bad3, e3)  --> nil  JSON input must be a string
```

## Notes / Caveats

- **Decode only.** There is no encoder; nothing in the plugin needs
  to produce JSON (requests are plain GETs with the parameters in the
  URL). If you ever need one, add it as a separate module rather than
  growing this file.
- **Fallback position.** This decoder is deliberately slower and
  smaller-featured than `rapidjson`. It is only used when KOReader's
  bundled libraries are unavailable, so a performance difference
  between it and `rapidjson` is expected and harmless — weather
  payloads are a few kilobytes.
- **No depth limit.** Deeply nested input recurses in
  `parse_value()` → `parse_array()`/`parse_object()`, so a hostile
  payload with thousands of nesting levels can overflow the Lua
  stack. In practice the input is always an Open-Meteo response a
  few levels deep; do not feed this decoder untrusted arbitrary
  JSON without a size check first.
- **Duplicate keys silently overwrite.** `{"a":1,"a":2}` decodes to
  `{a = 2}` with no error or warning.
- **Raw control characters in strings are not validated.** A literal
  newline inside a quoted string is passed through as-is, where
  strict JSON would reject it. This is lenient by design (it matches
  what the fallback needs), not a bug to "fix" without a test.
- **Numbers go through `tonumber()`.** The number token may contain
  digits, `.`, `e`/`E`, `+` and `-` (so `1e+3` decodes), and the
  collected token is passed to `tonumber()` — a token it rejects
  (`1..2`, `1e`) is an `invalid number` error. A leading `+` is
  rejected earlier, at dispatch time (`+1` is an `unexpected
  character` error), since `parse_value()` only starts a number on
  `-` or a digit.
- **Empty input is an error, not `nil`.** `json_min.decode("")`
  returns `nil, "JSON parse error at byte 1: unexpected character
  ''"`. Callers that treat an empty HTTP body as "no data" must
  check for the empty string before decoding — `generate.update()`
  and `locations.handle_search_response()` do this by checking the
  HTTP status/body first.
