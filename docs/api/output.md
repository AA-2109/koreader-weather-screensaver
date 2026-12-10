# `output.lua` — atomic PNG output

`output.lua` writes a byte string (in practice, PNG bytes from `png.encode`) to a file path, atomically: it writes to `<path>.tmp` in the same directory and renames it over `<path>`. A crash or power loss mid-write can therefore never leave a half-written screensaver behind, and a failed write never deletes the last good image — the previous `weather.png` stays in place and remains a valid sleep screen. It also creates the parent directory if it does not exist yet, which matters on a fresh KOReader install where the `screensaver/` folder has never been created.

The module is pure Lua with no KOReader APIs. Its only public function is `output.write_png_atomic`.

## Dependencies

None required. It optionally uses `luafilesystem` (`lfs`, bundled with KOReader) if available, and falls back to `mkdir -p` via the shell. Both are best-effort: if neither works, the write itself still reports the real error (see `ensure_parent_dir`).

## API reference

### `output.write_png_atomic(path, data)` — write a file atomically

```lua
output.write_png_atomic(path, data) --> true | nil, err
```

| Parameter | Type | Meaning | Valid range |
|---|---|---|---|
| `path` | string | Destination file path, e.g. `<data dir>/screensaver/weather.png` | Non-empty string; may be relative or absolute |
| `data` | string | Bytes to write (normally PNG bytes from `png.encode`) | Non-empty string |

**Returns:**

- On success: `true` (single value). The file at `path` now contains exactly `data`, and no `<path>.tmp` file is left behind.
- On failure: `nil, err` where `err` is a human-readable string. The file at `path`, if it existed before, is **unchanged** — the last good image is preserved.

**Failure cases, in order:**

| Condition | Return | Notes |
|---|---|---|
| `path` is not a string, or is `""` | `nil, "output path is empty"` | Checked before anything touches the disk |
| `data` is not a string, or is `""` | `nil, "nothing to write"` | Checked before anything touches the disk |
| The temp file cannot be opened | `nil, "cannot open temp file: <io error>"` | e.g. the parent directory cannot be created — a regular file sits where the directory should be, or the filesystem is read-only |
| Writing to the temp file fails | `nil, "cannot write temp file: <io error>"` | The temp file is closed and removed |
| Renaming the temp file over `path` fails | `nil, "cannot rename temp file: <io error>"` | The temp file is removed; `path` is untouched |

**Behaviour, step by step:**

1. Validate `path` and `data` (see above).
2. `ensure_parent_dir(path)` creates the parent directory if needed (best-effort; never fails the write by itself).
3. Open `<path>.tmp` for binary writing (`"wb"`). If this fails, return the "cannot open temp file" error.
4. Write `data` to the temp file. If the write fails, close the file, delete the temp file, and return the "cannot write temp file" error.
5. Close the temp file, then `os.rename(tmp, path)`. The rename is atomic within one filesystem, which is why the temp file is created in the *same directory* as the destination. If the rename fails, delete the temp file and return the "cannot rename temp file" error.
6. Return `true`.

**What "atomic" does and does not cover:** a reader (KOReader's sleep-screen loader) either sees the old complete file or the new complete file — never a half-written one. It does *not* protect against two writers racing each other (the plugin has a single writer), and if the process is killed between the write and the rename, a stale `<path>.tmp` may be left behind; the next successful write overwrites it.

```lua
package.path = "weather_screensaver.koplugin/?.lua;" .. package.path
local png = require("png")
local output = require("output")

local bytes = png.encode(4, 3, { 0, 64, 128, 255, 255, 128, 64, 0, 10, 20, 30, 40 })
local ok, err = output.write_png_atomic("/tmp/weather.png", bytes)
assert(ok, err)
print("wrote", #bytes, "bytes to /tmp/weather.png")
```

## Internal helpers (not part of the public API)

### `parent_dir(path)` — parent directory of a path

```lua
local function parent_dir(path) --> string | nil
```

Returns the part of `path` before the last `/`, or `nil` when there is no `/` in the path (a bare filename such as `"weather.png"`). Special cases: `"/weather.png"` returns `"/"` (the empty match is normalised to the root), and `"a/b/c.png"` returns `"a/b"`. Used by `ensure_parent_dir` and by its own recursive `mkdir_p`.

### `shell_quote(s)` — shell-quote a path

```lua
local function shell_quote(s) --> string
```

Wraps `s` in single quotes and escapes any embedded single quote as `'\''` (the standard POSIX trick). Used only to build the `mkdir -p '<dir>'` fallback command, so a directory name containing spaces or quotes cannot break out of the command.

### `ensure_parent_dir(path)` — create the parent directory (best-effort)

```lua
local function ensure_parent_dir(path) --> true
```

Creates the parent directory of `path`, recursively, if it does not already exist. It always returns `true` — it never fails the write by itself. The strategy:

1. If there is no parent directory (`parent_dir` returns `nil`), or it is `"."` (current directory), there is nothing to create: return `true`.
2. Try `luafilesystem` (`pcall(require, "lfs")`): a recursive `mkdir_p` walks up to the first existing directory and creates each missing level with `lfs.mkdir`, verifying each with `lfs.attributes` (`mode == "directory"`). If the directory exists afterwards, return `true`.
3. Fall back to the shell: `mkdir -p '<dir>' 2>/dev/null` via `os.execute` (guarded by `pcall`). This works on Kindle/Linux even without `lfs`.
4. Return `true` regardless. If creation was genuinely impossible (e.g. a regular file blocks the path), the following `io.open` of the temp file fails and reports the real error.

**Why this exists:** on a fresh KOReader install the `screensaver/` folder does not exist yet, so writing `<data dir>/screensaver/weather.png.tmp` used to fail with `"cannot open temp file .../screensaver/weather.png.tmp: No such file or directory"` even though the fetch and render had succeeded. Creating the parent directory first fixed that real device bug. Do not remove this helper without re-checking a fresh install.

## Examples

### Write, overwrite, and confirm no temp file is left

This is the shape of `tests/test_output.lua`:

```lua
package.path = "weather_screensaver.koplugin/?.lua;" .. package.path
local output = require("output")

local function read_file(path)
    local f = io.open(path, "rb")
    if not f then return nil end
    local data = f:read("*a")
    f:close()
    return data
end

os.execute("rm -rf /tmp/kws_demo && mkdir -p /tmp/kws_demo")
local path = "/tmp/kws_demo/weather.png"

local ok, err = output.write_png_atomic(path, "PNGDATA")
assert(ok, err)
assert(read_file(path) == "PNGDATA")
assert(read_file(path .. ".tmp") == nil) -- no temp file left behind

-- Overwriting is atomic too: the file is replaced, never truncated in place.
local ok2 = output.write_png_atomic(path, "NEW")
assert(ok2)
assert(read_file(path) == "NEW")
assert(read_file(path .. ".tmp") == nil)
print("write + overwrite OK")
```

### A missing nested directory is created for you

```lua
package.path = "weather_screensaver.koplugin/?.lua;" .. package.path
local output = require("output")

-- /tmp/kws_demo2/screensaver/ does not exist yet.
local ok, err = output.write_png_atomic("/tmp/kws_demo2/screensaver/weather.png", "PNGDATA")
assert(ok, err)
print("nested directory created, file written")

-- Several missing levels at once also work.
local ok2, err2 = output.write_png_atomic("/tmp/kws_demo2/a/b/c/weather.png", "PNGDATA")
assert(ok2, err2)
print("deep nesting OK")
```

### A failed write preserves the last good image

```lua
package.path = "weather_screensaver.koplugin/?.lua;" .. package.path
local output = require("output")

local function read_file(path)
    local f = io.open(path, "rb")
    if not f then return nil end
    local data = f:read("*a")
    f:close()
    return data
end

os.execute("rm -rf /tmp/kws_demo3 && mkdir -p /tmp/kws_demo3")
local path = "/tmp/kws_demo3/weather.png"
assert(output.write_png_atomic(path, "GOOD"))

-- A regular file where the directory should be: the directory cannot
-- be created and the temp file cannot be opened, so the write fails.
local blocker = "/tmp/kws_demo3/blocker"
local bf = io.open(blocker, "wb"); bf:write("x"); bf:close()

local ok, err = output.write_png_atomic(blocker .. "/weather.png", "BAD")
assert(ok == nil and err ~= nil, "write must fail")
print("failed as expected:", err)
assert(read_file(path) == "GOOD") -- the last good image is untouched
```

### Invalid arguments are rejected without touching the disk

```lua
package.path = "weather_screensaver.koplugin/?.lua;" .. package.path
local output = require("output")

local ok1, err1 = output.write_png_atomic("", "x")
assert(ok1 == nil and err1 == "output path is empty")

local ok2, err2 = output.write_png_atomic("/tmp/kws_demo3/w.png", "")
assert(ok2 == nil and err2 == "nothing to write")
print("empty path/data rejected")
```

## Notes / Caveats

- **The last good image is preserved on failure, by construction.** The destination file is only ever touched by `os.rename` of a fully written temp file. A network error, a render error, or a disk error therefore cannot corrupt the screensaver the device is currently showing — `generate.update` relies on this and reports the error while the old image stays in place.
- **The temp file lives next to the destination.** `<path>.tmp` is in the same directory as `<path>` so the rename stays on one filesystem (a rename across filesystems would silently become a copy, or fail). Do not change the temp-file location without keeping that property.
- **Parent-directory creation is best-effort, not a guarantee.** `ensure_parent_dir` always returns `true`; if it could not create the directory, the `io.open` of the temp file is what reports the failure, with the real OS error in the message. Do not add an error return to `ensure_parent_dir` — callers (and the existing tests) rely on the write itself being the authority on failure.
- **A stale `.tmp` can remain after a crash.** If the process dies after writing the temp file but before the rename, `<path>.tmp` is left on disk. It is harmless (the destination is untouched) and the next write overwrites it. There is no cleanup pass, and none is needed.
- **No locking.** Two concurrent writers to the same path would race (the last rename wins). The plugin has a single writer (the menu action), so this is not a problem in practice; do not add locking unless a second writer is introduced.
- **`os.execute` fallback.** On a system without `lfs`, the `mkdir -p` fallback shells out. The path is single-quote escaped by `shell_quote`, but this is still a shell invocation — keep it behind the `lfs` attempt, and do not pass user-controlled strings other than the (already validated) output path through it.
