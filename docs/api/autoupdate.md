# autoupdate

Pure-Lua time logic for automatic updates. No KOReader dependencies —
fully unit-tested in `tests/test_autoupdate.lua`.

## Purpose

Decide *when* an automatic update may happen. The plugin updates
automatically in exactly two situations, and never in a loop:

1. **On schedule** — either once a day at the configured time
   (`auto_update_time`, default `"10:00"`) when `auto_update_interval`
   is 0, or every N hours (`auto_update_interval` = 1, 6, 12 or 24) —
   but only when the device is awake and Wi-Fi is connected at that
   moment. If Wi-Fi is off or the device is asleep, that attempt is
   simply skipped — no retry, no queue, no catch-up, and the last good
   image is kept. The next attempt is one interval (or one day) later.
2. **On resume** — when the reader wakes up and is being used again,
   if Wi-Fi is connected and the last automatic update is older than
   the schedule gap (the interval in interval mode, otherwise
   `MIN_INTERVAL_S`). Fresh weather when it matters, without updating
   on every single wake.

While the device is suspended, no Lua code runs, so nothing can loop:
`UIManager` timers do not fire during suspend, and on resume the
schedule is recomputed from scratch (see `main.lua`).

All times are local device time (`os.time` / `os.date "*t"`).

## Dependencies

None. Pure Lua, no `require` calls.

## API reference

### `autoupdate.MIN_INTERVAL_S`

```lua
autoupdate.MIN_INTERVAL_S -- 3600
```

Minimum gap between two automatic updates, in seconds (1 hour).
Stops the resume trigger from updating on every wake.

### `autoupdate.DEFAULT_TIME`

```lua
autoupdate.DEFAULT_TIME -- "10:00"
```

Default daily update time (`"HH:MM"`).

### `autoupdate.parse_time(text)`

```lua
autoupdate.parse_time(text) --> hour, minute | nil, err
```

Parse a `"HH:MM"` time string.

| Parameter | Type | Meaning |
|---|---|---|
| `text` | string | Time such as `"10:00"`, `"9:05"` (single digits allowed), surrounding spaces allowed. |

Returns `hour, minute` (numbers, 0–23 and 0–59) on success. On
failure returns `nil` plus the error string
`"time must be HH:MM, e.g. 10:00"`. Note the two-value return shape:
on failure the error is the **second** return, not the third — code
that writes `local _, _, err = parse_time(...)` silently loses it
(this exact mistake once made `config.validate` reject every config).
The sibling mistake — capturing only the hour (`local hour =
parse_time(text)`) and passing a nil minute to `format_time` — crashed
KOReader when saving a valid time in the "Update time…" dialog
(emulator run 8). UI code should use `normalize_time` instead.

### `autoupdate.format_time(hour, minute)`

```lua
autoupdate.format_time(hour, minute) --> string
```

Format hour/minute back to `"HH:MM"`, zero-padded: `format_time(9, 5)`
is `"09:05"`. Both arguments are required — passing a nil minute
throws (`string.format` gets nil), which is what crashed the
"Update time…" dialog before `normalize_time` existed.

### `autoupdate.normalize_time(text)`

```lua
autoupdate.normalize_time(text) --> "HH:MM" | nil, err
```

Parse user-entered time text and return the canonical `"HH:MM"`
string (`"9:5"` becomes `"09:05"`), or `nil` plus the parse error on
bad input. This is the only parse entry point UI code should call:
it returns a single string, so a caller cannot split the
`(hour, minute)` pair and drop the minute.

### `autoupdate.seconds_until_next(hour, minute, now_ts)`

```lua
autoupdate.seconds_until_next(hour, minute, now_ts) --> number
```

Seconds from `now_ts` (defaults to `os.time()`) until the next
occurrence of `(hour, minute)`. If that time today is already past —
or right now — the next occurrence is tomorrow: never 0, never
negative. At exactly 10:00, the delay to the next 10:00 is 86400.

### `autoupdate.next_update_at(time_text, now_ts)`

```lua
autoupdate.next_update_at(time_text, now_ts) --> timestamp | nil, err
```

Unix timestamp of the next occurrence of `"HH:MM"` after `now_ts`
(defaults to now). Returns `nil, err` for an invalid time string.
Used by "Show current settings" to display the next update.

### `autoupdate.should_update(last_ts, now_ts, min_interval_s)`

```lua
autoupdate.should_update(last_ts, now_ts, min_interval_s) --> boolean
```

Whether an automatic update is due. True when there is no recorded
last update (`last_ts` is 0, nil, or not a number), or when the last
one is at least `min_interval_s` (default `MIN_INTERVAL_S`) old.
`now_ts` defaults to the current time.

### `autoupdate.is_interval(hours)`

```lua
autoupdate.is_interval(hours) --> boolean
```

Whether `hours` is an allowed update interval: 0 (daily at
`auto_update_time`) or 1, 6, 12, 24. Anything else is rejected by
`config` validation.

### `autoupdate.interval_seconds(hours)`

```lua
autoupdate.interval_seconds(hours) --> seconds | nil
```

The interval in seconds for a valid interval in hours (`nil` for
0/daily and for invalid values).

### `autoupdate.next_interval_at(last_ts, hours, now_ts)`

```lua
autoupdate.next_interval_at(last_ts, hours, now_ts) --> timestamp | nil
```

Unix timestamp of the next interval attempt: one interval after the
last automatic update, or one interval from now when there is no last
update or it is already overdue. `nil` when `hours` is not a valid
interval. `now_ts` defaults to the current time.

## Examples

### When is the next 10:00?

```lua
package.path = "weather_screensaver.koplugin/?.lua;" .. package.path
local autoupdate = require("autoupdate")

-- Fixed "now": 2026-12-10 09:00 local time.
local now = os.time({ year = 2026, month = 12, day = 10, hour = 9, min = 0, sec = 0 })
assert(autoupdate.seconds_until_next(10, 0, now) == 3600)
assert(autoupdate.seconds_until_next(10, 0, now + 2 * 3600) == 23 * 3600)
assert(autoupdate.seconds_until_next(10, 0, now + 3600) == 24 * 3600)

local next_ts = autoupdate.next_update_at("10:00", now)
assert(os.date("%H:%M", next_ts) == "10:00")
assert(autoupdate.next_update_at("25:00", now) == nil)
```

### Is an update due?

```lua
package.path = "weather_screensaver.koplugin/?.lua;" .. package.path
local autoupdate = require("autoupdate")

local now = os.time()
assert(autoupdate.should_update(0, now))            -- never updated
assert(autoupdate.should_update(now - 1800, now) == false) -- 30 min ago: too soon
assert(autoupdate.should_update(now - 7200, now))   -- 2 h ago: due
```

## Notes / Caveats

- **No retry, by design.** A missed scheduled attempt (no Wi-Fi,
  device asleep) is not queued, and the last good image is kept. The
  timer is rescheduled for the next attempt before the update is even
  attempted, so a failure can never lose the next attempt or pile up
  attempts.
- **Suspended means stopped.** On Kindle, Lua does not run while the
  device sleeps, so the daily timer cannot fire at 10:00 if the
  reader is asleep then — the update happens on the next wake
  (resume trigger) or the next day's scheduled time, whichever comes
  first and has Wi-Fi.
- **`os.date("*t")` is local time.** The scheduled time is the
  device's local clock, not the weather location's timezone. If the
  device clock is wrong, the schedule is wrong too.
