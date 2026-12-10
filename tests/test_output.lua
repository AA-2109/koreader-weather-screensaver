local output = require("output")

local TMPDIR = "/tmp/kws_test_output"

local function setup()
    os.execute("rm -rf " .. TMPDIR .. " && mkdir -p " .. TMPDIR)
end

local function read_file(path)
    local f = io.open(path, "rb")
    if not f then return nil end
    local data = f:read("*a")
    f:close()
    return data
end

run("output: writes a PNG file and leaves no temp file behind", function()
    setup()
    local path = TMPDIR .. "/weather.png"
    local ok, err = output.write_png_atomic(path, "PNGDATA")
    assert_true(ok, err)
    assert_eq(read_file(path), "PNGDATA")
    assert_nil(read_file(path .. ".tmp"))
end)

run("output: overwrites an existing file atomically", function()
    setup()
    local path = TMPDIR .. "/weather.png"
    output.write_png_atomic(path, "OLD")
    local ok = output.write_png_atomic(path, "NEW")
    assert_true(ok)
    assert_eq(read_file(path), "NEW")
    assert_nil(read_file(path .. ".tmp"))
end)

run("output: a failed write preserves the last good image", function()
    setup()
    local path = TMPDIR .. "/weather.png"
    output.write_png_atomic(path, "GOOD")
    -- Parent is a regular file, so the directory cannot be created
    -- and the temp file cannot be opened: the write must fail.
    local blocker = TMPDIR .. "/blocker"
    local bf = io.open(blocker, "wb"); bf:write("x"); bf:close()
    local ok, err = output.write_png_atomic(blocker .. "/weather.png", "BAD")
    assert_nil(ok)
    assert_not_nil(err)
    assert_eq(read_file(path), "GOOD")
end)

run("output: creates a missing nested directory (screensaver folder)", function()
    setup()
    local path = TMPDIR .. "/screensaver/weather.png"
    local ok, err = output.write_png_atomic(path, "PNGDATA")
    assert_true(ok, err)
    assert_eq(read_file(path), "PNGDATA")
    assert_nil(read_file(path .. ".tmp"))
end)

run("output: creates several missing nested directories", function()
    setup()
    local path = TMPDIR .. "/a/b/c/weather.png"
    local ok, err = output.write_png_atomic(path, "PNGDATA")
    assert_true(ok, err)
    assert_eq(read_file(path), "PNGDATA")
end)

run("output: empty path / empty data are rejected", function()
    local ok1 = output.write_png_atomic("", "x")
    assert_nil(ok1)
    setup()
    local ok2 = output.write_png_atomic(TMPDIR .. "/w.png", "")
    assert_nil(ok2)
    assert_nil(read_file(TMPDIR .. "/w.png"))
end)
