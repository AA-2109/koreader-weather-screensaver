local png = require("png")

-- Independent chunk reader (does not reuse png.encode internals except
-- the CRC table idea — CRC is re-implemented here from the spec).
local function read_u32be(s, pos)
    local a, b, c, d = string.byte(s, pos, pos + 3)
    return a * 16777216 + b * 65536 + c * 256 + d
end

local function parse_chunks(data)
    assert_eq(string.sub(data, 1, 8), string.char(137, 80, 78, 71, 13, 10, 26, 10),
              "PNG signature")
    local chunks, pos = {}, 9
    while pos <= #data do
        local len = read_u32be(data, pos)
        local typ = string.sub(data, pos + 4, pos + 7)
        local payload = string.sub(data, pos + 8, pos + 7 + len)
        chunks[#chunks + 1] = { type = typ, data = payload }
        pos = pos + 12 + len
        if typ == "IEND" then break end
    end
    return chunks
end

-- Decode the IDAT zlib stream made of stored DEFLATE blocks (RFC 1950/1951).
local function inflate_stored(z)
    assert_eq(string.byte(z, 1), 0x78, "zlib CMF")
    assert_eq(string.byte(z, 2), 0x01, "zlib FLG (no compression)")
    local pos, out = 3, {}
    while true do
        local hdr = string.byte(z, pos)
        local last = hdr % 2
        local len = string.byte(z, pos + 1) + string.byte(z, pos + 2) * 256
        local nlen = string.byte(z, pos + 3) + string.byte(z, pos + 4) * 256
        assert_eq(len + nlen, 65535, "stored block LEN/NLEN complement")
        out[#out + 1] = string.sub(z, pos + 5, pos + 4 + len)
        pos = pos + 5 + len
        if last == 1 then break end
    end
    local adler = read_u32be(z, pos)
    local raw = table.concat(out)
    assert_eq(adler, png.adler32(raw), "Adler-32 of raw scanlines")
    return raw
end

local function decode_pixels(data)
    local chunks = parse_chunks(data)
    assert_eq(chunks[1].type, "IHDR")
    assert_eq(chunks[#chunks].type, "IEND")
    local w = read_u32be(chunks[1].data, 1)
    local h = read_u32be(chunks[1].data, 5)
    assert_eq(string.byte(chunks[1].data, 9), 8, "bit depth 8")
    assert_eq(string.byte(chunks[1].data, 10), 0, "color type 0 = grayscale")
    local idat = {}
    for _, c in ipairs(chunks) do
        if c.type == "IDAT" then idat[#idat + 1] = c.data end
    end
    local raw = inflate_stored(table.concat(idat))
    assert_eq(#raw, h * (w + 1), "raw scanline length")
    local pixels = {}
    for y = 1, h do
        local base = (y - 1) * (w + 1)
        assert_eq(string.byte(raw, base + 1), 0, "filter byte 0 on row " .. y)
        for x = 1, w do
            pixels[(y - 1) * w + x] = string.byte(raw, base + 1 + x)
        end
    end
    return w, h, pixels
end

run("png: 1x1 black and white round-trip", function()
    local bytes = png.encode(1, 1, { 0 })
    local w, h, px = decode_pixels(bytes)
    assert_eq(w, 1) assert_eq(h, 1) assert_eq(px[1], 0)
    local bytes2 = png.encode(1, 1, { 255 })
    local _, _, px2 = decode_pixels(bytes2)
    assert_eq(px2[1], 255)
end)

run("png: 4x3 pattern round-trips exactly", function()
    local px = { 0, 64, 128, 255, 255, 128, 64, 0, 10, 20, 30, 40 }
    local bytes = png.encode(4, 3, px)
    local w, h, got = decode_pixels(bytes)
    assert_eq(w, 4) assert_eq(h, 3)
    for i = 1, 12 do assert_eq(got[i], px[i], "pixel " .. i) end
end)

run("png: CRC32 matches the spec implementation", function()
    -- Known CRC-32 of "123456789" is 0xCBF43926. Compare as unsigned:
    -- on LuaJIT bit ops return signed 32-bit ints, so the raw value is
    -- negative there, while the encoded bytes (u32be) are identical.
    assert_eq(png.crc32("123456789") % 4294967296, 0xCBF43926)
    assert_eq(png.crc32("") % 4294967296, 0)
end)

run("png: Adler-32 matches known values", function()
    assert_eq(png.adler32(""), 1)
    assert_eq(png.adler32("abc"), 0x024D0127)
end)

run("png: large image (>64 KiB raw) uses multiple stored blocks", function()
    local w, h = 400, 200 -- 80,200 raw bytes > 65,535
    local px = {}
    for i = 1, w * h do px[i] = i % 256 end
    local bytes = png.encode(w, h, px)
    local gw, gh, got = decode_pixels(bytes)
    assert_eq(gw, w) assert_eq(gh, h)
    assert_eq(got[1], 1)
    assert_eq(got[w * h], (w * h) % 256)
end)

run("png: invalid arguments raise errors", function()
    assert_error(function() png.encode(0, 10, {}) end)
    assert_error(function() png.encode(10, 10, { 1, 2 }) end)
    assert_error(function() png.encode(10.5, 10, {}) end)
end)
