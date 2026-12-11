-- Test runner: lua5.4 tests/run_tests.lua  (also works on LuaJIT / Lua 5.1)
-- No external dependencies. Exits 0 only when every test passes.
-- Usage: lua5.4 tests/run_tests.lua [test_file ...]  (default: all test_*.lua)

local script_dir = arg and arg[0] and string.match(arg[0], "^(.*)/[^/]*$") or "tests"
local plugin_dir = script_dir .. "/../weather_screensaver.koplugin"
PLUGIN_DIR = plugin_dir -- for test_syntax.lua
package.path = plugin_dir .. "/?.lua;" .. script_dir .. "/?.lua;" .. package.path

local passed, failed = 0, 0
local failures = {}

function run(name, fn)
    local ok, err = pcall(fn)
    if ok then
        passed = passed + 1
        print("PASS " .. name)
    else
        failed = failed + 1
        failures[#failures + 1] = name .. ": " .. tostring(err)
        print("FAIL " .. name .. " — " .. tostring(err))
    end
end

function assert_eq(got, want, msg)
    if got ~= want then
        error((msg or "assert_eq") .. ": expected " .. tostring(want)
              .. ", got " .. tostring(got), 2)
    end
end

function assert_true(v, msg)
    if not v then error(msg or "expected true, got " .. tostring(v), 2) end
end

function assert_nil(v, msg)
    if v ~= nil then error(msg or ("expected nil, got " .. tostring(v)), 2) end
end

function assert_not_nil(v, msg)
    if v == nil then error(msg or "expected non-nil value", 2) end
end

function assert_contains(haystack, needle, msg)
    if type(haystack) ~= "string" or not string.find(haystack, needle, 1, true) then
        error((msg or "assert_contains") .. ": " .. tostring(needle)
              .. " not found in " .. tostring(haystack), 2)
    end
end

function assert_error(fn, msg)
    local ok = pcall(fn)
    if ok then error(msg or "expected an error, but none was raised", 2) end
end

local files = {}
if arg and #arg > 0 then
    files = arg
else
    local list = { "test_json", "test_weather_codes", "test_weather",
                   "test_png", "test_config", "test_locations", "test_render",
                   "test_output", "test_generate", "test_http_adapter",
                   "test_i18n", "test_cyrillic", "test_design", "test_autoupdate", "test_syntax",
                   "test_universal", "test_e2e" }
    for _, name in ipairs(list) do files[#files + 1] = script_dir .. "/" .. name .. ".lua" end
end

for _, f in ipairs(files) do
    print("== " .. f .. " ==")
    local chunk, err = loadfile(f)
    if not chunk then error("cannot load " .. f .. ": " .. tostring(err)) end
    chunk()
end

print(string.format("\n%d passed, %d failed", passed, failed))
if failed > 0 then
    print("Failures:")
    for _, f in ipairs(failures) do print("  - " .. f) end
    os.exit(1)
end
