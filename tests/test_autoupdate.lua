-- Tests for the automatic-update time logic (pure Lua).
-- Run: lua5.4 tests/run_tests.lua tests/test_autoupdate.lua

local autoupdate = require("autoupdate")
local config = require("config")

-- Fixed "now" for deterministic scheduling tests: 2026-12-10 09:00 local.
local function ts(y, mo, d, h, mi)
    return os.time({ year = y, month = mo, day = d, hour = h, min = mi, sec = 0 })
end
local NOW_0900 = ts(2026, 12, 10, 9, 0)

run("autoupdate: parse_time accepts HH:MM", function()
    local h, m = autoupdate.parse_time("10:00")
    assert_eq(h, 10)
    assert_eq(m, 0)
    local h2, m2 = autoupdate.parse_time("9:05")
    assert_eq(h2, 9)
    assert_eq(m2, 5)
    local h3, m3 = autoupdate.parse_time(" 23:59 ")
    assert_eq(h3, 23)
    assert_eq(m3, 59)
end)

run("autoupdate: parse_time rejects bad times", function()
    for _, bad in ipairs({ "25:00", "10:60", "abc", "10:0x", "", "10",
                           "10:00:00", nil, 1000 }) do
        local h, err = autoupdate.parse_time(bad)
        assert_nil(h)
        assert_not_nil(err)
    end
end)

run("autoupdate: format_time zero-pads", function()
    assert_eq(autoupdate.format_time(9, 5), "09:05")
    assert_eq(autoupdate.format_time(10, 0), "10:00")
    assert_eq(autoupdate.format_time(23, 59), "23:59")
end)

run("autoupdate: normalize_time returns canonical HH:MM (run 8 crash)", function()
    -- Regression: the "Update time…" dialog used to capture only the
    -- hour from parse_time and pass a nil minute to format_time,
    -- crashing KOReader on any valid time. normalize_time returns a
    -- single string, so the pair cannot be split by a caller.
    assert_eq(autoupdate.normalize_time("10:00"), "10:00")
    assert_eq(autoupdate.normalize_time("9:5"), "09:05")
    assert_eq(autoupdate.normalize_time(" 23:59 "), "23:59")
    local bad, err = autoupdate.normalize_time("25:00")
    assert_nil(bad)
    assert_not_nil(err)
    assert_nil(autoupdate.normalize_time("abc"))
    assert_nil(autoupdate.normalize_time(nil))
end)

run("autoupdate: seconds_until_next today when time is ahead", function()
    assert_eq(autoupdate.seconds_until_next(10, 0, NOW_0900), 3600)
    assert_eq(autoupdate.seconds_until_next(9, 30, NOW_0900), 1800)
end)

run("autoupdate: seconds_until_next tomorrow when time passed", function()
    -- 10:00 is 1h ahead of 09:00, so from 11:00 it is 23h away.
    assert_eq(autoupdate.seconds_until_next(10, 0, ts(2026, 12, 10, 11, 0)),
        23 * 3600)
    -- Exactly at 10:00 the next occurrence is tomorrow, never 0.
    assert_eq(autoupdate.seconds_until_next(10, 0, ts(2026, 12, 10, 10, 0)),
        24 * 3600)
end)

run("autoupdate: next_update_at returns tomorrow after the time", function()
    local next_ts = autoupdate.next_update_at("10:00", ts(2026, 12, 10, 11, 0))
    local t = os.date("*t", next_ts)
    assert_eq(t.day, 11)
    assert_eq(t.hour, 10)
    assert_eq(t.min, 0)
    assert_nil(autoupdate.next_update_at("99:99", NOW_0900))
end)

run("autoupdate: next_update_at returns the parse error on bad time", function()
    local next_ts, err = autoupdate.next_update_at("99:99", NOW_0900)
    assert_nil(next_ts)
    assert_not_nil(err)
end)

run("autoupdate: should_update respects the minimum interval", function()
    assert_true(autoupdate.should_update(0, NOW_0900))
    assert_true(autoupdate.should_update(nil, NOW_0900))
    -- 30 minutes ago: too recent (default interval is 1 hour).
    assert_true(not autoupdate.should_update(NOW_0900 - 1800, NOW_0900))
    -- 2 hours ago: due.
    assert_true(autoupdate.should_update(NOW_0900 - 7200, NOW_0900))
    -- Custom interval of 10 minutes.
    assert_true(autoupdate.should_update(NOW_0900 - 1800, NOW_0900, 600))
end)

run("autoupdate: config accepts auto-update settings", function()
    local cfg = config.from_user({
        auto_update = true, auto_update_time = "10:00",
        last_auto_update = 1700000000,
    })
    assert_not_nil(cfg)
    assert_true(cfg.auto_update)
    assert_eq(cfg.auto_update_time, "10:00")
    assert_eq(cfg.last_auto_update, 1700000000)
    -- Single-digit time is normalised to HH:MM.
    local cfg2 = config.from_user({ auto_update_time = "9:5" })
    assert_not_nil(cfg2)
    assert_eq(cfg2.auto_update_time, "09:05")
end)

run("autoupdate: config rejects bad auto-update settings", function()
    local cfg, errs = config.from_user({ auto_update_time = "25:00" })
    assert_nil(cfg)
    assert_contains(table.concat(errs, "; "), "HH:MM")
    local cfg2, errs2 = config.from_user({ auto_update = "yes" })
    assert_nil(cfg2)
    assert_contains(table.concat(errs2, "; "), "auto_update must be a boolean")
    local cfg3, errs3 = config.from_user({ last_auto_update = -1 })
    assert_nil(cfg3)
    assert_contains(table.concat(errs3, "; "), "last_auto_update")
end)

run("autoupdate: defaults are off, 10:00, never updated", function()
    local cfg = config.defaults()
    assert_eq(cfg.auto_update, false)
    assert_eq(cfg.auto_update_time, "10:00")
    assert_eq(cfg.last_auto_update, 0)
    assert_eq(cfg.auto_update_interval, 0)
end)

run("autoupdate: is_interval accepts 0/1/6/12/24 only", function()
    for _, h in ipairs({ 0, 1, 6, 12, 24 }) do
        assert_true(autoupdate.is_interval(h), "interval " .. h)
    end
    for _, h in ipairs({ 2, 3, 25, -1, 1.5, "6", nil }) do
        assert_true(not autoupdate.is_interval(h), "not interval " .. tostring(h))
    end
end)

run("autoupdate: interval_seconds converts hours, nil otherwise", function()
    assert_eq(autoupdate.interval_seconds(1), 3600)
    assert_eq(autoupdate.interval_seconds(6), 6 * 3600)
    assert_eq(autoupdate.interval_seconds(24), 24 * 3600)
    assert_nil(autoupdate.interval_seconds(0))
    assert_nil(autoupdate.interval_seconds(2))
    assert_nil(autoupdate.interval_seconds("6"))
end)

run("autoupdate: next_interval_at is one interval after last", function()
    -- Last update 2h ago, 6h interval: next is 4h from now.
    local last = NOW_0900 - 2 * 3600
    assert_eq(autoupdate.next_interval_at(last, 6, NOW_0900),
        NOW_0900 + 4 * 3600)
    -- No last update: one interval from now.
    assert_eq(autoupdate.next_interval_at(0, 1, NOW_0900), NOW_0900 + 3600)
    assert_eq(autoupdate.next_interval_at(nil, 24, NOW_0900),
        NOW_0900 + 24 * 3600)
    -- Overdue last update (30h ago, 24h interval): one interval from now.
    assert_eq(autoupdate.next_interval_at(NOW_0900 - 30 * 3600, 24, NOW_0900),
        NOW_0900 + 24 * 3600)
    -- Daily mode (0) and bad intervals have no next interval time.
    assert_nil(autoupdate.next_interval_at(last, 0, NOW_0900))
    assert_nil(autoupdate.next_interval_at(last, 2, NOW_0900))
end)

run("autoupdate: should_update honours the interval gap", function()
    -- 24h interval, last update 23h ago: not due; 25h ago: due.
    assert_true(not autoupdate.should_update(NOW_0900 - 23 * 3600, NOW_0900, 24 * 3600))
    assert_true(autoupdate.should_update(NOW_0900 - 25 * 3600, NOW_0900, 24 * 3600))
end)

run("autoupdate: config accepts interval schedules", function()
    for _, h in ipairs({ 0, 1, 6, 12, 24 }) do
        local cfg = config.from_user({ auto_update_interval = h })
        assert_not_nil(cfg)
        assert_eq(cfg.auto_update_interval, h)
    end
end)

run("autoupdate: config rejects bad intervals", function()
    for _, h in ipairs({ 2, 25, -1, 1.5, "6" }) do
        local cfg, errs = config.from_user({ auto_update_interval = h })
        assert_nil(cfg)
        assert_contains(table.concat(errs, "; "), "auto_update_interval")
    end
end)
