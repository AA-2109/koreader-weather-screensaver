--[[--
Minimal pure-Lua PNG encoder: 8-bit grayscale, non-interlaced.

No external binaries, no FFI, no KOReader APIs — it runs on plain Lua 5.1 /
LuaJIT (KOReader) and Lua 5.4 (tests/CI). Compression uses DEFLATE *stored*
(uncompressed) blocks inside a zlib stream: this is valid per RFC 1950/1951
and decodable by every PNG reader, at the cost of a larger file
(~1.5 MB at 1072x1448, which is fine for a screensaver image).

Layout of the encoder:
  PNG signature | IHDR (color type 0 = grayscale, bit depth 8)
                | IDAT (zlib: header 0x78 0x01 + stored blocks + Adler-32)
                | IEND
Each scanline is prefixed with filter byte 0 (None).

Bit operations: tries LuaJIT `bit`, then Lua 5.2 `bit32`, then native
bitwise operators via `load` (Lua 5.3+), then a pure-arithmetic fallback,
so the module works everywhere without a C library.
--]]--

local png = {}

-- ---------------------------------------------------------------- bit shim
local bit = {}
do
    local ok, b = pcall(require, "bit")
    if ok and b and b.bxor then
        bit = b
    else
        local ok32, b32 = pcall(require, "bit32")
        if ok32 and b32 then
            bit.bxor, bit.band, bit.rshift, bit.lshift =
                b32.bxor, b32.band, b32.rshift, b32.lshift
        else
            local loader = loadstring or load
            local function try_native(src)
                local fn, err = loader(src)
                if not fn then return nil end
                local ok2, f = pcall(fn)
                if ok2 and type(f) == "function" then return f end
                return nil
            end
            local bxor = try_native("return function(a,b) return a ~ b end")
            local band = try_native("return function(a,b) return a & b end")
            local rshift = try_native("return function(a,n) return a >> n end")
            local lshift = try_native("return function(a,n) return a << n end")
            if bxor and band and rshift and lshift then
                bit.bxor, bit.band, bit.rshift, bit.lshift =
                    bxor, band, rshift, lshift
            else
                -- Pure-arithmetic fallback (correct, slower; only used
                -- when no bit library and no native operators exist).
                function bit.bxor(a, b)
                    local r, p = 0, 1
                    while a > 0 or b > 0 do
                        local ab, bb = a % 2, b % 2
                        if ab ~= bb then r = r + p end
                        a, b, p = math.floor(a / 2), math.floor(b / 2), p * 2
                    end
                    return r
                end
                function bit.band(a, b)
                    local r, p = 0, 1
                    while a > 0 and b > 0 do
                        if a % 2 == 1 and b % 2 == 1 then r = r + p end
                        a, b, p = math.floor(a / 2), math.floor(b / 2), p * 2
                    end
                    return r
                end
                function bit.rshift(a, n) return math.floor(a / (2 ^ n)) end
                function bit.lshift(a, n) return (a * (2 ^ n)) % 4294967296 end
            end
        end
    end
end

local bxor, band, rshift, lshift = bit.bxor, bit.band, bit.rshift, bit.lshift

-- ------------------------------------------------------------------- CRC32
local CRC_TABLE = {}
do
    for i = 0, 255 do
        local c = i
        for _ = 1, 8 do
            if band(c, 1) == 1 then c = bxor(rshift(c, 1), 0xEDB88320)
            else c = rshift(c, 1) end
        end
        CRC_TABLE[i + 1] = c
    end
end

function png.crc32(data)
    local crc = 0xFFFFFFFF
    for i = 1, #data do
        local byte = string.byte(data, i)
        crc = bxor(rshift(crc, 8),
                   CRC_TABLE[band(bxor(crc, byte), 0xFF) + 1])
    end
    return bxor(crc, 0xFFFFFFFF)
end

function png.adler32(data)
    local a, b = 1, 0
    for i = 1, #data do
        a = (a + string.byte(data, i)) % 65521
        b = (b + a) % 65521
    end
    return b * 65536 + a
end

-- ------------------------------------------------------------------ helpers
local function u32be(n)
    return string.char(band(rshift(n, 24), 0xFF), band(rshift(n, 16), 0xFF),
                       band(rshift(n, 8), 0xFF), band(n, 0xFF))
end

local function chunk(type4, data)
    return u32be(#data) .. type4 .. data .. u32be(png.crc32(type4 .. data))
end

-- DEFLATE stored blocks: split `data` into <= 65535-byte blocks.
local function deflate_stored(data)
    local parts = {}
    local pos = 1
    while true do
        local remaining = #data - pos + 1
        local take = math.min(remaining, 65535)
        local is_last = (pos + take - 1 >= #data) and 1 or 0
        local block = string.char(is_last)
            .. string.char(band(take, 0xFF), band(rshift(take, 8), 0xFF))
            .. string.char(band(65535 - take, 0xFF),
                           band(rshift(65535 - take, 8), 0xFF))
        if take > 0 then block = block .. string.sub(data, pos, pos + take - 1) end
        parts[#parts + 1] = block
        pos = pos + take
        if is_last == 1 then break end
    end
    return table.concat(parts)
end

--- Encode a grayscale image.
-- @param width, height  positive integers
-- @param pixels         flat table of width*height bytes (0=black..255=white),
--                       row-major, 1-based (pixels[y*width+x])
-- @return PNG bytes (string)
function png.encode(width, height, pixels)
    assert(type(width) == "number" and width >= 1 and width == math.floor(width),
           "png.encode: width must be a positive integer")
    assert(type(height) == "number" and height >= 1 and height == math.floor(height),
           "png.encode: height must be a positive integer")
    assert(type(pixels) == "table" and #pixels >= width * height,
           "png.encode: pixels table too small")

    -- Raw scanlines: filter byte 0 + one byte per pixel per row.
    local rows = {}
    for y = 0, height - 1 do
        local row = { string.char(0) }
        local base = y * width
        for x = 1, width do
            local v = pixels[base + x] or 255
            if v < 0 then v = 0 elseif v > 255 then v = 255 end
            row[#row + 1] = string.char(math.floor(v))
        end
        rows[#rows + 1] = table.concat(row)
    end
    local raw = table.concat(rows)

    -- zlib stream: header 0x78 0x01 (no/low compression) + stored blocks + Adler-32.
    local zlib_data = string.char(0x78, 0x01)
        .. deflate_stored(raw) .. u32be(png.adler32(raw))

    local ihdr = u32be(width) .. u32be(height)
        .. string.char(8, 0, 0, 0, 0) -- bit depth 8, grayscale, deflate, no filter, no interlace

    local out = {}
    out[#out + 1] = string.char(137, 80, 78, 71, 13, 10, 26, 10) -- PNG signature
    out[#out + 1] = chunk("IHDR", ihdr)
    out[#out + 1] = chunk("IDAT", zlib_data)
    out[#out + 1] = chunk("IEND", "")
    return table.concat(out)
end

return png
