# `config.lua` — Configuration

`config.lua` is the single source of truth for what a valid plugin
configuration looks like. It is pure Lua with no KOReader dependencies:
it defines the defaults, merges user overrides over them, and validates
the result. It does **not** load or save anything — persistence lives in
`koreader_adapter.lua` (`G_reader_settings`) and in `main.lua`, which call
`config.from_user()` on the stored table before using it. Every other
module that needs a configuration (notably `locations.lua` and
`generate.lua`) goes through this module, so a setting that passes here
is accepted everywhere.

## Dependencies

None. `config.lua` requires no other module. It is required by
`locations.lua` (for `config.from_user` / `config.validate`),
`main.lua`, and `koreader_adapter.lua`.

## The configuration table

A config is a plain table with these fields (shown with their defaults
from `config.DEFAULTS`):

| Field | Type | Default | Meaning |
|---|---|---|---|
| `latitude` | number | `52.23` | Location latitude, decimal degrees, −90…90 |
| `longitude` | number | `21.01` | Location longitude, decimal degrees, −180…180 |
| `timezone` | string | `"Europe/Warsaw"` | IANA timezone, non-empty |
| `location_name` | string | `"Warszawa"` | Display name, non-empty |
| `language` | string | `"pl"` | One of the 32 supported language codes (see below) |
| `temperature_unit` | string | `"celsius"` | `"celsius"` or `"fahrenheit"` |
| `wind_speed_unit` | string | `"kmh"` | `"kmh"`, `"ms"`, `"mph"` or `"kn"` |
| `screen_width` | integer | `0` | Render width in px: `0` = auto (device size), else 100…4000 |
| `screen_height` | integer | `0` | Render height in px: `0` = auto (device size), else 100…4000 |
| `output_path` | string | `"weather.png"` | Must end in `.png`; relative paths are resolved under `<data dir>/screensaver/` by the adapter |
| `show_daily` | boolean | `true` | Whether the 3-day forecast strip is drawn |
| `update_on_start` | boolean | `false` | Reserved; whether to update on plugin start |
| `design` | string | `"classic"` | One of `"classic"`, `"minimal"` or `"forecast"` |

The defaults describe Warsaw, Poland, metric units, Polish language,
classic design — and an automatic screen size (`0,0`): the real device
size is read from KOReader at update time (see
`config.resolve_screen_size` and `koreader_adapter.screen_size`).
1072×1448 (Paperwhite 4) is only the fallback when KOReader cannot
report a size.

## Constants

### `config.DEFAULTS`

A table holding the default values shown above. **Do not mutate it
directly** — use `config.defaults()` to get a fresh copy. `config.merge`
reads it, and `config.validate` does not touch it.

### `config.DESIGNS`

An array of the valid design names, in menu order:

```lua
config.DESIGNS = { "classic", "minimal", "forecast" }
```

- `"classic"` — the full dashboard (big temperature, condition, detail rows, 3-day strip).
- `"minimal"` — location, one big icon, a huge temperature, condition and feels-like only.
- `"forecast"` — one big "today" (icon, huge temperature, condition) and a 4-day grid below it, each day a quarter of the width.

Use it to build the Design menu instead of hard-coding the list (that is
what `main.lua` does).

## API reference

### `config.defaults()`

```lua
local cfg = config.defaults()
```

Returns a **fresh copy** of `config.DEFAULTS` (a shallow copy — all
values are numbers, strings or booleans, so a shallow copy is a full
copy). Mutating the returned table never affects the defaults or any
other copy.

- **Returns:** `table` — a config table with all default values.
- **Errors:** none; always succeeds.

### `config.merge(user)`

```lua
local cfg = config.merge(user)
```

Merges a user-supplied table over the defaults and returns the result.
Only keys that already exist in `config.DEFAULTS` are copied — unknown
keys (typos, stale settings, extra fields from a search result such as
`display` or `country`) are silently dropped. Values are copied as-is;
**no validation or normalisation happens here** — use
`config.validate` or `config.from_user` for that.

- **Parameters:**
  - `user` — `table|nil`. Overrides. May be `nil` or a non-table, in
    which case the result is just the defaults.
- **Returns:** `table` — a complete config (defaults + overrides).
- **Errors:** none; never returns `nil`.

```lua
local cfg = config.merge({ latitude = 51.1, language = "en", bogus = 1 })
-- cfg.latitude == 51.1, cfg.language == "en", cfg.longitude == 21.01
-- cfg.bogus == nil  (unknown key dropped)
```

### `config.validate(cfg)`

```lua
local cfg, errs = config.validate(cfg)
```

Validates a config table **in place** and returns it, or `nil` plus a
list of error strings. On success the second return value is `nil`.
Validation normalises case before checking: `language`,
`temperature_unit`, `wind_speed_unit` and `design` are lowercased
in place when they are strings, so `"EN"`, `"Fahrenheit"` and
`"MINIMAL"` are accepted and stored as `"en"`, `"fahrenheit"` and
`"minimal"`.

All errors are collected at once — a table with several bad fields
returns one error string per bad field, not just the first.

- **Parameters:**
  - `cfg` — `table`. The config to validate. It is mutated in place
    (case normalisation) even on failure.
- **Returns:** on success, `cfg, nil`. On failure, `nil, errors`
  where `errors` is an array of strings, one per failed rule.
- **Validation rules:**
  - `latitude` must be a number between −90 and 90 (inclusive).
    A string such as `"52.23"` is rejected — convert with `tonumber`
    first (see `locations.parse`).
  - `longitude` must be a number between −180 and 180 (inclusive).
  - `timezone` must be a non-empty string.
  - `location_name` must be a non-empty string.
  - `language` must be one of the 32 supported codes (below).
  - `temperature_unit` must be `"celsius"` or `"fahrenheit"`.
  - `wind_speed_unit` must be `"kmh"`, `"ms"`, `"mph"` or `"kn"`.
  - `screen_width` and `screen_height` must each be `0` (auto) or an
    integer between 100 and 4000 (inclusive). `1072.5` is rejected, and
    exactly one of them being `0` is rejected too (both auto or both
    set). A stored `1072x1448` from a pre-universal version is treated
    as auto by `koreader_adapter.load_settings`, not by validation.
  - `output_path` must be a non-empty string ending in `.png`
    (case-sensitive: `"weather.PNG"` is rejected).
  - `show_daily` and `update_on_start`, when present, must be
    booleans. (`nil` is allowed — it means "not set".)
  - `design` must be `"classic"`, `"minimal"` or `"forecast"`.
  - If `cfg` is not a table at all, returns `nil, { "config must be a
    table" }`.
- **Errors:** none raised — failures are reported via the return
  values, never via `error()`.

Boundary values are accepted: latitude `90` / `-90`, longitude `180` /
`-180`, screen `100` / `4000`, and screen `0` / `0` (auto) all validate.

### `config.from_user(user)`

```lua
local cfg, errs = config.from_user(user)
```

Merge + validate in one step. This is the normal entry point for
anything that arrives from storage or from the user (the menu, a
`settings.lua` file, a preset, a search result).

- **Parameters:**
  - `user` — `table|nil`. Partial overrides, as in `config.merge`.
- **Returns:** on success, a complete validated config table, `nil`.
  On failure, `nil` plus an array of error strings (same format as
  `config.validate`).
- **Errors:** none raised.

```lua
local cfg, errs = config.from_user({ language = "de", design = "minimal" })
if not cfg then
    print("bad config: " .. table.concat(errs, "; "))
end
```

### `config.resolve_screen_size(cfg, dev_w, dev_h)`

```lua
local w, h = config.resolve_screen_size(cfg, dev_w, dev_h)
```

Decide the pixel size to render at. Priority: an explicit size in the
config (both dimensions > 0) wins; otherwise the device size reported
by KOReader (both dimensions valid, 100…4000); otherwise the
Paperwhite 4 fallback (`config.LEGACY_DEFAULT_WIDTH` /
`config.LEGACY_DEFAULT_HEIGHT`, 1072×1448). Returns two integers.
`main.lua` `getConfig()` calls this with the size from
`koreader_adapter.screen_size()`.

```lua
local w, h = config.resolve_screen_size(config.defaults(), 1264, 1680)
-- 1264, 1680 (auto + Kobo Libra 2 / Kindle Scribe size)
local w2, h2 = config.resolve_screen_size(
    config.from_user({ screen_width = 800, screen_height = 600 }), 1264, 1680)
-- 800, 600 (explicit size wins)
local w3, h3 = config.resolve_screen_size(config.defaults(), nil, nil)
-- 1072, 1448 (no device size: fallback)
```

## Internal helpers

These are local to the module (not exported); they are documented here
because you will meet them if you read the source.

### `is_number(v)` (local)

Returns `true` when `v` is a Lua number (`type(v) == "number"`).
Note that `math.huge` and `NaN` pass this check — the range checks in
`validate` are what reject them.

### `is_integer(v)` (local)

Returns `true` when `v` is a number and `v == math.floor(v)`. Used for
the screen dimensions.

## Examples

### Load stored settings, fall back to defaults

```lua
package.path = "weather_screensaver.koplugin/?.lua;" .. package.path
local config = require("config")

-- `stored` would normally come from koreader_adapter.load_settings().
local stored = { language = "de", design = "forecast" }
local cfg, errs = config.from_user(stored)
assert(cfg, table.concat(errs or {}, "; "))
print(cfg.latitude, cfg.language, cfg.design)
-- 52.23  de  forecast   (latitude kept its Warsaw default)
```

### Reject bad input and report every problem

```lua
package.path = "weather_screensaver.koplugin/?.lua;" .. package.path
local config = require("config")

local cfg, errs = config.from_user({
    latitude = 91, language = "ru", temperature_unit = "kelvin",
})
assert(cfg == nil)
for _, e in ipairs(errs) do print(" - " .. e) end
--  - latitude must be a number between -90 and 90
--  - language must be one of: bg, bs, cs, ...
--  - temperature_unit must be 'celsius' or 'fahrenheit'
```

### Case-insensitive input

```lua
package.path = "weather_screensaver.koplugin/?.lua;" .. package.path
local config = require("config")

local cfg = config.from_user({ language = "EN", temperature_unit = "Fahrenheit" })
assert(cfg.language == "en" and cfg.temperature_unit == "fahrenheit")
```

## Notes / Caveats

- **The 31-language list.** `language` accepts exactly these codes,
  which must match `i18n.LANGUAGES`:
  `bg, bs, cs, da, de, el, en, es, et, fi, fr, ga, hr, hu, is, it, lt,
  lv, mk, mt, nb, nl, pl, pt, ro, sk, sl, sq, sr, sv, uk`.
  Russian (`ru`) is deliberately excluded and is rejected, as is any
  unknown code such as `"xx"`. If you add a language, add it in both
  places (`config.lua` `VALID_LANGUAGES` and `i18n.lua` `LANGUAGES`)
  and in one of the `i18n_*.lua` group files, or the new code will
  validate but have no translations (and `i18n` will fall back to
  English for every string).
- **Validation is not coercion.** Apart from lowercasing the four
  string fields, `validate` never converts types: a latitude given as
  the string `"52.23"` fails. Callers that receive text (the custom
  location dialog) must run `tonumber` first — see
  `locations.parse`, which exists precisely to do that safely.
- **`merge` does not validate.** A table from `merge` alone can still
  be invalid (e.g. `latitude = 91`). Never hand a merged-but-unvalidated
  table to `render` or `generate`; always go through `from_user` or
  `validate` first.
- **`validate` mutates its argument.** It lowercases the four string
  fields in place. Do not pass a table you still need in its original
  form — pass a copy (e.g. the result of `merge`) instead.
- **Unknown keys are dropped, not rejected.** This is intentional:
  stored settings from an older version, or a search result with extra
  fields, must not break loading. The flip side is that a typo in a
  `settings.lua` key (e.g. `latitute`) is silently ignored and the
  default is used — there is no warning for it.
- **The error list is unordered in practice.** Errors are appended in
  the order the checks run (latitude, longitude, timezone,
  location_name, language, units, dimensions, output, booleans,
  design), but callers should treat the list as a set and display all
  of them.
