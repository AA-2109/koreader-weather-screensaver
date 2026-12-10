-- Regression tests for the LuaSec redirect bug (2026-12-10).
-- http_adapter.fetch used to pass a redirect field to client.request.
-- For HTTPS the client is LuaSec ssl.https, which explicitly rejects
-- that field ("redirect not supported"), so every update failed before
-- any network traffic, even though Open-Meteo returns 200 with no
-- redirects. The fix is to never pass a redirect field.
-- These tests load http_adapter with mocked socket.http / ssl.https /
-- ltn12 modules, so the request table can be inspected directly.

local plugin_dir = PLUGIN_DIR or "weather_screensaver.koplugin"

local function load_adapter_with_mocks(captured)
    local saved = {
        http = package.loaded["socket.http"],
        https = package.loaded["ssl.https"],
        ltn12 = package.loaded["ltn12"],
        adapter = package.loaded["http_adapter"],
    }

    package.loaded["ltn12"] = {
        sink = {
            table = function(t)
                return function(chunk)
                    if chunk then t[#t + 1] = chunk end
                    return true
                end
            end,
        },
    }

    -- Plain socket.http accepts a redirect field; capture the table.
    package.loaded["socket.http"] = {
        TIMEOUT = 15,
        request = function(req)
            captured.http = req
            req.sink('{"ok":true}')
            return 1, 200
        end,
    }

    -- Faithful to LuaSec ssl.https: it rejects a redirect field.
    package.loaded["ssl.https"] = {
        request = function(req)
            captured.https = req
            if req.redirect ~= nil then
                return nil, "redirect not supported"
            end
            req.sink('{"ok":true}')
            return 1, 200
        end,
    }

    package.loaded["http_adapter"] = nil
    local adapter = require("http_adapter")

    return adapter, function()
        package.loaded["socket.http"] = saved.http
        package.loaded["ssl.https"] = saved.https
        package.loaded["ltn12"] = saved.ltn12
        package.loaded["http_adapter"] = saved.adapter
    end
end

run("http_adapter: https fetch passes NO redirect field to ssl.https", function()
    local captured = {}
    local adapter, restore = load_adapter_with_mocks(captured)
    local body, code, err = adapter.fetch("https://api.open-meteo.com/v1/forecast?latitude=52.23&longitude=21.01")
    restore()
    assert_nil(err, "fetch failed: " .. tostring(err))
    assert_eq(code, 200)
    assert_eq(body, '{"ok":true}')
    assert_not_nil(captured.https, "ssl.https was not used for an https URL")
    assert_nil(captured.https.redirect,
        "redirect field must not be passed to ssl.https (LuaSec rejects it)")
    assert_eq(captured.https.url, "https://api.open-meteo.com/v1/forecast?latitude=52.23&longitude=21.01")
    assert_eq(captured.https.method, "GET")
end)

run("http_adapter: http fetch passes NO redirect field either", function()
    local captured = {}
    local adapter, restore = load_adapter_with_mocks(captured)
    local body, code, err = adapter.fetch("http://example.com/forecast")
    restore()
    assert_nil(err, "fetch failed: " .. tostring(err))
    assert_eq(code, 200)
    assert_eq(body, '{"ok":true}')
    assert_not_nil(captured.http, "socket.http was not used for an http URL")
    assert_nil(captured.http.redirect, "redirect field must not be passed")
end)

run("http_adapter: mocked LuaSec would reject a redirect field (guard)", function()
    -- Sanity check that the mock above is faithful: if the redirect
    -- field ever comes back, the https client must fail with the
    -- exact error seen in the emulator on 2026-12-10.
    local captured = {}
    local adapter, restore = load_adapter_with_mocks(captured)
    local body, code, err = adapter.fetch("https://api.open-meteo.com/v1/forecast")
    assert_nil(err)
    assert_eq(code, 200)
    assert_eq(body, '{"ok":true}')
    assert_not_nil(captured.https)
    -- Re-invoke the mocked https client directly with a redirect field.
    local https = package.loaded["ssl.https"]
    local ok, err2 = https.request({ url = "https://example.com/", redirect = true })
    restore()
    assert_nil(ok)
    assert_eq(err2, "redirect not supported")
end)

run("http_adapter: source contains no redirect field in the request table", function()
    local f = io.open(plugin_dir .. "/http_adapter.lua", "r")
    assert_not_nil(f, "cannot open http_adapter.lua")
    local src = f:read("*a")
    f:close()
    assert_true(not string.find(src, "redirect%s*=%s*true", 1, false),
        "http_adapter.lua still contains a redirect field")
end)
