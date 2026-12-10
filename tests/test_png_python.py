#!/usr/bin/env python3
"""Independent PNG cross-check (Python stdlib only, no PIL).

Runs the Lua renderer, then validates the produced PNGs with Python's
zlib/struct — a second implementation, so a bug shared by the Lua encoder
and the Lua tests cannot hide here. Checks: signature, IHDR (size,
bit depth 8, colour type 0 = grayscale), chunk CRCs, zlib stream,
Adler-32, scanline filters, and that the image actually contains dark
pixels (text/icons were drawn) on a white background.
"""
import os
import struct
import subprocess
import sys
import tempfile
import zlib

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def parse_png(data):
    assert data[:8] == b"\x89PNG\r\n\x1a\n", "bad PNG signature"
    pos, chunks, width, height = 8, [], None, None
    while pos < len(data):
        length = struct.unpack(">I", data[pos:pos + 4])[0]
        typ = data[pos + 4:pos + 8]
        payload = data[pos + 8:pos + 8 + length]
        crc_stored = struct.unpack(">I", data[pos + 8 + length:pos + 12 + length])[0]
        crc_calc = zlib.crc32(typ + payload) & 0xFFFFFFFF
        assert crc_stored == crc_calc, f"chunk {typ} CRC mismatch"
        chunks.append((typ, payload))
        if typ == b"IHDR":
            width, height, depth, ctype = struct.unpack(">IIBB", payload[:10])
            assert depth == 8, f"bit depth {depth} != 8"
            assert ctype == 0, f"colour type {ctype} != 0 (grayscale)"
        if typ == b"IEND":
            break
        pos += 12 + length
    assert width and height, "no IHDR"
    idat = b"".join(p for t, p in chunks if t == b"IDAT")
    raw = zlib.decompress(idat)
    assert len(raw) == height * (width + 1), "raw scanline length"
    pixels = []
    for y in range(height):
        row = raw[y * (width + 1):(y + 1) * (width + 1)]
        assert row[0] == 0, f"row {y} filter byte != 0"
        pixels.extend(row[1:])
    return width, height, pixels


def main():
    lua = os.environ.get("LUA", "lua5.4")
    with tempfile.TemporaryDirectory(prefix="kws_png_") as tmp:
        r = subprocess.run(
            [lua, os.path.join(REPO, "tests", "gen_sample_png.lua"), tmp],
            capture_output=True, text=True)
        print(r.stdout, end="")
        if r.returncode != 0:
            print(r.stderr, file=sys.stderr)
            return 1
        for name, (w, h) in {"small.png": (320, 240),
                             "full.png": (1072, 1448)}.items():
            path = os.path.join(tmp, name)
            with open(path, "rb") as f:
                width, height, pixels = parse_png(f.read())
            assert (width, height) == (w, h), f"{name}: {(width, height)} != {(w, h)}"
            dark = sum(1 for p in pixels if p < 128)
            white = sum(1 for p in pixels if p == 255)
            assert dark > 100, f"{name}: too few dark pixels ({dark})"
            assert white > len(pixels) // 2, f"{name}: background not mostly white"
            # Top-left corner is the black frame bar; just below it (x=5,
            # y=10) is background and must be white.
            assert pixels[10 * width + 5] == 255, \
                f"{name}: background pixel should be white"
            print(f"OK {name}: {width}x{h}, {dark} dark pixels, "
                  f"{white} white pixels")
    print("python PNG cross-check passed")
    return 0


if __name__ == "__main__":
    sys.exit(main())
