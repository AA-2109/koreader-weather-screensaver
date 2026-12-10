--[[--
KOReader-only HTTP + JSON adapter.

UNVERIFIED ON A REAL DEVICE (see WORKLOG.md): this file is the *only*
place that touches KOReader's network stack, and every call is
pcall-guarded so a missing library degrades to a clean error instead of
a crash. It is deliberately NOT loaded by the test suite.

Verified against KOReader source / third-party plugins (see README.md):
  * LuaSocket is bundled: `socket.http` (+ `ssl.https` for https),
    `ltn12` sinks, `socketutil` timeouts — used by e.g. the Booklore and
    LibGlimpse KOReader plugins, and described in the Tome plugin guide.
  * JSON: KOReader bundles `rapidjson` (encode/decode); several plugins
    also use `require("json")`. This adapter tries rapidjson, then json,
    then the bundled pure-Lua fallback (json_min.lua).

On a Kindle, Wi-Fi must be on when the update runs; KOReader normally
gates network access through NetworkMgr/Trapper — koreader_adapter.lua
wraps fetch calls with that gating when available.
--]]--

local http_adapter = {}

local json_min = require("json_min")

--- Decode JSON text, trying KOReader's libraries first.
function http_adapter.decode_json(text)
    local ok, rapidjson = pcall(require, "rapidjson")
    if ok and rapidjson and rapidjson.decode then
        local ok2, data = pcall(rapidjson.decode, text)
        if ok2 and data ~= nil then return data end
    end
    local ok3, json = pcall(require, "json")
    if ok3 and json and json.decode then
        local ok4, data = pcall(json.decode, text)
        if ok4 and data ~= nil then return data end
    end
    return json_min.decode(text)
end

--- GET `url`. Returns body, code, err (body nil on transport failure).
function http_adapter.fetch(url, timeout_seconds)
    timeout_seconds = timeout_seconds or 15
    local ok_http, http = pcall(require, "socket.http")
    local ok_ltn12, ltn12 = pcall(require, "ltn12")
    if not (ok_http and ok_ltn12) then
        return nil, nil, "LuaSocket (socket.http/ltn12) is not available"
    end
    local is_https = string.sub(url, 1, 8) == "https://"
    local client = http
    if is_https then
        local ok_https, https = pcall(require, "ssl.https")
        if ok_https and https then client = https end
        -- If LuaSec is missing, socket.http cannot do https; let the
        -- request fail below and report the error honestly.
    end

    local ok_timeout, socketutil = pcall(require, "socketutil")
    if ok_timeout and socketutil and socketutil.set_timeout then
        pcall(socketutil.set_timeout, socketutil.LARGE_BLOCK_TIMEOUT,
              socketutil.LARGE_TOTAL_TIMEOUT)
    end
    http.TIMEOUT = timeout_seconds

    local chunks = {}
    -- NOTE: do NOT pass a redirect field in this request table.
    -- LuaSec ssl.https rejects it ("redirect not supported") and the
    -- request then fails before any network traffic. Plain socket.http
    -- follows redirects by default, and Open-Meteo returns 200 with
    -- no redirects, so no redirect handling is needed here.
    local ok_req, _, code = pcall(client.request, {
        url = url,
        method = "GET",
        headers = {
            ["User-Agent"] = "koreader-weather-screensaver/0.1",
            ["Accept"] = "application/json",
        },
        sink = ltn12.sink.table(chunks),
    })
    if ok_timeout and socketutil and socketutil.reset_timeout then
        pcall(socketutil.reset_timeout)
    end
    if not ok_req then
        return nil, nil, "HTTP request failed (no network? Wi-Fi off?)"
    end
    if code ~= 200 then
        return table.concat(chunks), code, "HTTP " .. tostring(code)
    end
    return table.concat(chunks), code, nil
end

return http_adapter
