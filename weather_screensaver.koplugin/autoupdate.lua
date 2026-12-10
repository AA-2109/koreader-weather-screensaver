--[[--
Automatic weather updates: pure-Lua time logic (no KOReader
dependencies, fully unit-tested).

The plugin updates automatically in exactly two situations, and never
in a loop:

  1. Daily schedule — once a day at the configured time
     (`auto_update_time`, default "10:00"), but only when the device
     is awake and Wi-Fi is connected at that moment. If Wi-Fi is off
     or the device is asleep, that day's update is simply skipped —
     there is no retry, no queue, no catch-up. The next attempt is
     the next day's scheduled time.
  2. On resume — when the reader wakes up and is being used again,
     if Wi-Fi is connected and the last automatic update is older
     than MIN_INTERVAL_S. This is the "reader is used" case: fresh
     weather when it matters, without updating on every single wake.

While the device is suspended, no Lua code runs, so nothing can loop:
UIManager timers do not fire during suspend, and on resume the
schedule is recomputed from scratch (see main.lua).

All times are local device time (os.time / os.date "*t").
--]]--

local autoupdate = {}

--- Minimum gap between two automatic updates, in seconds (1 hour).
-- Stops the resume trigger from updating on every wake.
autoupdate.MIN_INTERVAL_S = 3600

--- Default daily update time ("HH:MM").
autoupdate.DEFAULT_TIME = "10:00"

--- Parse a "HH:MM" time string.
-- @return hour, minute | nil, "time must be HH:MM, e.g. 10:00"
function autoupdate.parse_time(text)
    if type(text) ~= "string" then
        return nil, "time must be HH:MM, e.g. 10:00"
    end
    local h, m = string.match(text, "^%s*(%d%d?)%s*:%s*(%d%d?)%s*$")
    if not h then
        return nil, "time must be HH:MM, e.g. 10:00"
    end
    h, m = tonumber(h), tonumber(m)
    if h < 0 or h > 23 or m < 0 or m > 59 then
        return nil, "time must be HH:MM, e.g. 10:00"
    end
    return h, m
end

--- Format hour/minute back to "HH:MM".
function autoupdate.format_time(hour, minute)
    return string.format("%02d:%02d", hour, minute)
end

--- Seconds from `now_ts` until the next occurrence of (hour, minute).
-- If that time today is already past (or right now), the next
-- occurrence is tomorrow — never 0, never negative.
function autoupdate.seconds_until_next(hour, minute, now_ts)
    now_ts = now_ts or os.time()
    local now = os.date("*t", now_ts)
    local target = os.time({
        year = now.year, month = now.month, day = now.day,
        hour = hour, min = minute, sec = 0,
    })
    local delay = target - now_ts
    if delay <= 0 then
        delay = delay + 24 * 3600
    end
    return delay
end

--- Unix timestamp of the next occurrence of "HH:MM" after `now_ts`.
-- @return timestamp | nil, error
function autoupdate.next_update_at(time_text, now_ts)
    local hour, minute, err = autoupdate.parse_time(time_text)
    if not hour then return nil, err end
    now_ts = now_ts or os.time()
    return now_ts + autoupdate.seconds_until_next(hour, minute, now_ts)
end

--- Whether an automatic update is due.
-- True when there is no recorded last update, or when the last one is
-- at least `min_interval_s` (default MIN_INTERVAL_S) old. `now_ts`
-- defaults to the current time.
function autoupdate.should_update(last_ts, now_ts, min_interval_s)
    now_ts = now_ts or os.time()
    min_interval_s = min_interval_s or autoupdate.MIN_INTERVAL_S
    if type(last_ts) ~= "number" or last_ts <= 0 then return true end
    return (now_ts - last_ts) >= min_interval_s
end

return autoupdate
