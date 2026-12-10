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
end)
