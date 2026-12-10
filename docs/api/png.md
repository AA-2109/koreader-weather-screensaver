# `png.lua` — pure-Lua PNG encoder

`png.lua` encodes a grayscale pixel table into a complete, standards-compliant PNG file (8-bit grayscale, color type 0, non-interlaced), with no dependencies at all: no external binaries, no FFI, no KOReader APIs, no C library. It runs on plain Lua 5.1 / LuaJIT (KOReader on the device) and Lua 5.4 (tests/CI). The renderer (`render.lua`) builds a grayscale canvas and hands its pixels to `png.encode`; the result is the byte string that `output.write_png_atomic` writes to disk.

## Dependencies

None. The module is self-contained. It picks its bit operations at load time, in this order:

1. LuaJIT `bit` library (`require("bit")`)
2. Lua 5.2 `bit32` library (`require("bit32")`)
3. Native bitwise operators via `load`/`loadstring` (Lua 5.3+)
4. A pure-arithmetic fallback (correct, slower) if none of the above exist

Because of this shim, the module works on every Lua the project supports without any build step.

## API reference

### `png.encode(width, height, pixels)` — encode an image

```lua
png.encode(width, height, pixels) --> string  -- PNG bytes
```

| Parameter | Type | Meaning | Valid range |
|---|---|---|---|
| `width` | number | Image width in pixels | Positive integer, `>= 1` |
| `height` | number | Image height in pixels | Positive integer, `>= 1` |
| `pixels` | table | Flat pixel table, row-major, 1-based: `pixels[(y-1)*width + x]` | At least `width * height` entries; each entry a gray value, `0` = black, `255` = white |

**Returns:** a string of PNG bytes: PNG signature, one `IHDR` chunk (bit depth 8, color type 0 = grayscale, compression method 0, filter method 0, interlace 0), one `IDAT` chunk, one `IEND` chunk. Every scanline is prefixed with filter byte `0` (None).

**Errors (raised with `assert`, not returned as `nil`):**

- `width` is not a positive integer → `"png.encode: width must be a positive integer"`
- `height` is not a positive integer → `"png.encode: height must be a positive integer"`
- `pixels` is not a table, or has fewer than `width * height` entries → `"png.encode: pixels table too small"`

**Value handling:** pixel values are clamped to `0..255` and floored with `math.floor` (`-5` becomes `0`, `300` becomes `255`, `128.7` becomes `128`). A missing entry (`nil`) in the table is treated as `255` (white). Extra entries past `width * height` are ignored.

```lua
package.path = "weather_screensaver.koplugin/?.lua;" .. package.path
local png = require("png")

-- 4x3 gradient, row-major, 1-based.
local px = { 0, 64, 128, 255,  255, 128, 64, 0,  10, 20, 30, 40 }
local bytes = png.encode(4, 3, px)
assert(string.sub(bytes, 1, 8)
    == string.char(137, 80, 78, 71, 13, 10, 26, 10), "PNG signature")
local f = io.open("/tmp/test-4x3.png", "wb")
f:write(bytes)
f:close()
print("wrote", #bytes, "bytes")
```

### `png.crc32(data)` — CRC-32 (PNG chunk checksums)

```lua
png.crc32(data) --> number
```

| Parameter | Type | Meaning | Valid range |
|---|---|---|---|
| `data` | string | Bytes to checksum (for PNG chunks, the chunk type + chunk data, e.g. `"IHDR" .. ihdr`) | Any string, including `""` |

**Returns:** the CRC-32 of `data` (polynomial `0xEDB88320`, reflected, init/final XOR `0xFFFFFFFF`), as a number.

**Signedness caveat:** on LuaJIT the bit operations return *signed* 32-bit integers, so the raw return value can be negative there, while the encoded bytes are identical. Compare as unsigned:

```lua
package.path = "weather_screensaver.koplugin/?.lua;" .. package.path
local png = require("png")

-- Known CRC-32 of "123456789" is 0xCBF43926.
assert(png.crc32("123456789") % 4294967296 == 0xCBF43926)
assert(png.crc32("") % 4294967296 == 0)
```

Do not compare `png.crc32(...)` directly against an unsigned constant — on LuaJIT that comparison fails for values with the top bit set. The `% 4294967296` conversion is how `tests/test_png.lua` does it.

### `png.adler32(data)` — Adler-32 (zlib stream checksum)

```lua
png.adler32(data) --> number
```

| Parameter | Type | Meaning | Valid range |
|---|---|---|---|
| `data` | string | Bytes to checksum | Any string, including `""` |

**Returns:** the Adler-32 checksum (`a = 1`, `b = 0`, both mod `65521`, result `b * 65536 + a`), always a non-negative number. This is the checksum appended to the zlib stream in `IDAT`.

```lua
package.path = "weather_screensaver.koplugin/?.lua;" .. package.path
local png = require("png")

assert(png.adler32("") == 1)
assert(png.adler32("abc") == 0x024D0127)
```

## Internal helpers (not part of the public API)

These are local to the module; they are documented here so a contributor can follow the encoder, not so other modules can call them.

### Bit shim (`bit.bxor`, `bit.band`, `bit.rshift`, `bit.lshift`)

A local `bit` table resolved at load time (LuaJIT `bit` → `bit32` → native operators → pure-arithmetic fallback). The four functions are captured into locals `bxor`, `band`, `rshift`, `lshift` and used by the CRC table builder, `u32be`, and `deflate_stored`. If you add a bit operation, use these locals, never `require("bit")` directly — the fallback path must keep working on interpreters without a bit library.

### `u32be(n)` — 32-bit big-endian encoding

```lua
local function u32be(n) --> string  -- 4 bytes, most significant first
```

Encodes a number as 4 bytes in network byte order. Used for chunk lengths, chunk CRCs, the zlib Adler-32 trailer, and the `IHDR` width/height fields.

### `chunk(type4, data)` — one PNG chunk

```lua
local function chunk(type4, data) --> string
```

Builds a complete chunk: 4-byte big-endian length, the 4-byte type (e.g. `"IHDR"`), the payload, and the 4-byte CRC-32 of `type4 .. data`. `png.encode` uses it for `IHDR`, `IDAT` and `IEND`.

### `deflate_stored(data)` — DEFLATE stored blocks

```lua
local function deflate_stored(data) --> string
```

Splits `data` into blocks of at most 65,535 bytes and emits each as a DEFLATE *stored* block: 1 header byte (`BFINAL` bit in the low bit), 2-byte little-endian `LEN`, 2-byte little-endian `NLEN` (one's complement of `LEN`), then the raw bytes. The last block has `BFINAL = 1`. No compression is attempted — see [Notes / Caveats](#notes--caveats).

## Examples

### Encode a full screen and write it out

This is the real pipeline, as used by `render.lua` + `output.lua` (here with a hand-made canvas instead of `render.new_canvas`):

```lua
package.path = "weather_screensaver.koplugin/?.lua;" .. package.path
local png = require("png")
local output = require("output")

-- White 320x240 canvas, black border, "HI" drawn by hand is left to font5x7;
-- here we just darken the top-left 10x10 block.
local w, h = 320, 240
local pixels = {}
for i = 1, w * h do pixels[i] = 255 end
for y = 1, 10 do
    for x = 1, 10 do pixels[(y - 1) * w + x] = 0 end
end

local bytes = png.encode(w, h, pixels)
local ok, err = output.write_png_atomic("/tmp/demo.png", bytes)
assert(ok, err)
print("wrote", #bytes, "bytes")
```

### Verify an encoded image round-trips

The test suite (`tests/test_png.lua`) decodes the PNG independently — it re-implements the chunk reader and the stored-block inflater from the specs, reusing only `png.adler32` for the check. The shape of that verification:

```lua
package.path = "weather_screensaver.koplugin/?.lua;" .. package.path
local png = require("png")

local function read_u32be(s, pos)
    local a, b, c, d = string.byte(s, pos, pos + 3)
    return a * 16777216 + b * 65536 + c * 256 + d
end

local bytes = png.encode(1, 1, { 0 }) -- 1x1 black pixel
assert(string.sub(bytes, 1, 8)
    == string.char(137, 80, 78, 71, 13, 10, 26, 10))
-- IHDR starts at byte 9: length (4), type "IHDR" (4), then width/height.
assert(string.sub(bytes, 13, 16) == "IHDR")
assert(read_u32be(bytes, 17) == 1) -- width
assert(read_u32be(bytes, 21) == 1) -- height
assert(string.byte(bytes, 25) == 8) -- bit depth 8
assert(string.byte(bytes, 26) == 0) -- color type 0 = grayscale
print("1x1 black PNG is well-formed,", #bytes, "bytes")
```

### Large image: multiple stored blocks

Raw scanline data over 65,535 bytes is split into several stored blocks automatically; callers do nothing special:

```lua
package.path = "weather_screensaver.koplugin/?.lua;" .. package.path
local png = require("png")

local w, h = 400, 200 -- 80,200 raw bytes, so > 65,535
local px = {}
for i = 1, w * h do px[i] = i % 256 end
local bytes = png.encode(w, h, px)
print("400x200 PNG:", #bytes, "bytes")
```

## Notes / Caveats

- **Files are large by design.** Compression uses DEFLATE *stored* (uncompressed) blocks inside a zlib stream (`0x78 0x01` header, Adler-32 trailer). This is valid per RFC 1950/1951 and decodable by every PNG reader, but it means a 1072×1448 screensaver is ~1.5 MB instead of the ~100 KB a real compressor would produce. That trade-off was chosen deliberately: a real DEFLATE compressor in pure Lua would be far slower and far more code, and a screensaver image does not need to be small. Do not "fix" this by adding compression without measuring encode time on a Kindle.
- **Only grayscale is supported.** There is no color/RGB/RGBA path, no palette, no interlacing, and no ancillary chunks (no `tEXt`, no `gAMA`). `png.encode` always writes bit depth 8, color type 0.
- **Filter byte is always 0 (None).** Every scanline is stored raw. This keeps the decoder trivial and the encoder fast.
- **`png.encode` raises on bad arguments** (via `assert`); it never returns `nil, err`. Callers that take dimensions from user input must validate first — `config.validate` does this for screen size.
- **CRC-32 sign on LuaJIT.** See `png.crc32` above: compare with `% 4294967296` on the LuaJIT path. The bytes written into the PNG are correct on every interpreter; only the Lua number returned by `png.crc32` can be negative.
- **One `IDAT` chunk.** The whole zlib stream goes into a single `IDAT` chunk. That is legal PNG, and every reader the project has been tested against (Python `zlib`, KOReader's image loader, desktop viewers) accepts it.
