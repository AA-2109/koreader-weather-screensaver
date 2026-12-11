--[[--
Automatic weather updates: pure-Lua time logic (no KOReader
dependencies, fully unit-tested).

The plugin updates automatically in exactly two situations, and never
in a loop:

  1. Scheduled — either once a day at the configured time
     (`auto_update_time`, default "10:00") when `auto_update_interval`
     is 0, or every N hours (`auto_update_interval` = 1, 6, 12 or 24)
     — but only when the device is awake and Wi-Fi is connected at
     that moment. If Wi-Fi is off or the device is asleep, that
     attempt is simply skipped: there is no retry, no queue, no
     catch-up, and the last good image is kept. The next attempt is
     one interval later.
  2. On resume — when the reader wakes up and is being used again,
     if Wi-Fi is connected and the last automatic update is older
     than the schedule gap (the interval in interval mode, otherwise
     MIN_INTERVAL_S). This is the "reader is used" case: fresh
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

--- Allowed update intervals in hours (0 = daily at auto_update_time).
autoupdate.INTERVALS_H = { 1, 6, 12, 24 }

--- Whether `hours` is an allowed interval (0 = daily, or 1/6/12/24).
function autoupdate.is_interval(hours)
    if hours == 0 then return true end
    for _, h in ipairs(autoupdate.INTERVALS_H) do
        if h == hours then return true end
    end
    return false
end

--- Interval in seconds for a valid interval in hours (nil otherwise).
function autoupdate.interval_seconds(hours)
    if not autoupdate.is_interval(hours) or hours == 0 then return nil end
    return hours * 3600
end

--- Unix timestamp of the next interval attempt.
-- One interval after the last automatic update, or one interval from
-- now when there is no last update or it is already overdue.
-- @return timestamp | nil (nil when hours is not a valid interval)
function autoupdate.next_interval_at(last_ts, hours, now_ts)
    local interval_s = autoupdate.interval_seconds(hours)
    if not interval_s then return nil end
    now_ts = now_ts or os.time()
    if type(last_ts) == "number" and last_ts > 0
        and last_ts + interval_s > now_ts then
        return last_ts + interval_s
    end
    return now_ts + interval_s
end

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

--- Normalize user-entered time text to canonical "HH:MM" ("9:5" -> "09:05").
-- Returns the canonical string, or nil + the parse error on bad input.
-- A single return value on purpose: callers must not split parse_time's
-- (hour, minute) pair across two captures — the "Update time…" dialog
-- used to capture only the hour and pass a nil minute to format_time,
-- crashing KOReader on any valid time (emulator run 8).
function autoupdate.normalize_time(text)
    local hour, minute = autoupdate.parse_time(text)
    if not hour then
        return nil, minute -- parse_time's 2nd return is the error message
    end
    return autoupdate.format_time(hour, minute)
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
    -- parse_time returns (nil, error) on failure, so the 2nd value
    -- is the error message when hour is nil.
    local hour, minute = autoupdate.parse_time(time_text)
    if not hour then return nil, minute end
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
