#!/usr/bin/env python3
"""Rasterize the IconFont 便签.svg into a multi-size Windows ICO (no external deps)."""
import math
import re
import struct
import zlib
from pathlib import Path

SRC = Path(r"E:\Downloads\便签.svg")
OUT_DIR = Path(__file__).resolve().parent.parent
ICO_PATH = OUT_DIR / "app.ico"
SVG_PATH = OUT_DIR / "app.svg"

# Shape order in the source SVG (drawn back to front).
# All four paths are rounded rectangles with quadratic Bezier corners.
SHAPES = [
    # (x0, y0, x1, y1, radius, rgb)
    (0.0, 73.142857, 1024.0, 1024.0, 292.571429, (0x57, 0xBF, 0xB5)),         # body
    (292.571429, 0.0, 731.428571, 146.285714, 73.142857, (0x39, 0x46, 0x48)),  # tab
    (219.428571, 365.714286, 804.571429, 512.0, 73.142858, (0x39, 0x46, 0x48)),  # line 1
    (219.428571, 658.285714, 804.571429, 804.571429, 73.142858, (0x39, 0x46, 0x48)),  # line 2
]


def in_rrect(px, py, x0, y0, x1, y1, r):
    if px < x0 or px > x1 or py < y0 or py > y1:
        return False
    # Quadratic corner: sqrt(a/r) + sqrt(b/r) >= 1 where a,b are distances
    # from the corner's outer apex along the two edges.
    if px < x0 + r and py < y0 + r:  # top-left, apex (x0, y0)
        return math.sqrt((px - x0) / r) + math.sqrt((py - y0) / r) >= 1.0
    if px > x1 - r and py < y0 + r:  # top-right, apex (x1, y0)
        return math.sqrt((x1 - px) / r) + math.sqrt((py - y0) / r) >= 1.0
    if px < x0 + r and py > y1 - r:  # bottom-left, apex (x0, y1)
        return math.sqrt((px - x0) / r) + math.sqrt((y1 - py) / r) >= 1.0
    if px > x1 - r and py > y1 - r:  # bottom-right, apex (x1, y1)
        return math.sqrt((x1 - px) / r) + math.sqrt((y1 - py) / r) >= 1.0
    return True


def render(size):
    """Return list of (r, g, b, a) straight-alpha pixels, top-down."""
    ss = 8 if size <= 64 else 4
    inv = 1024.0 / size
    step = 1.0 / ss
    pixels = []
    for y in range(size):
        for x in range(size):
            hits = {}
            total = 0
            for sy in range(ss):
                py = (y + (sy + 0.5) * step) * inv
                for sx in range(ss):
                    px = (x + (sx + 0.5) * step) * inv
                    # Reverse order so later-drawn shapes win
                    for idx in range(len(SHAPES) - 1, -1, -1):
                        x0, y0, x1, y1, r, rgb = SHAPES[idx]
                        if in_rrect(px, py, x0, y0, x1, y1, r):
                            hits[idx] = hits.get(idx, 0) + 1
                            total += 1
                            break
            if not hits:
                pixels.append((0, 0, 0, 0))
            else:
                best = max(hits, key=hits.get)
                rgb = SHAPES[best][5]
                a = round(255 * total / (ss * ss))
                pixels.append((rgb[0], rgb[1], rgb[2], a))
    return pixels


def make_dib(size, pixels):
    """32-bit BGRA bottom-up DIB plus 1bpp AND mask."""
    header = struct.pack("<IiiHHIIiiII",
                         40, size, size * 2, 1, 32, 0,
                         size * size * 4, 0, 0, 0, 0)
    xor = bytearray()
    for y in range(size - 1, -1, -1):
        row = pixels[y * size:(y + 1) * size]
        for r, g, b, a in row:
            xor += bytes((b, g, r, a))
    mask_row_bytes = ((size + 31) // 32) * 4
    mask = bytearray(mask_row_bytes * size)
    for y in range(size):
        for x in range(size):
            if pixels[y * size + x][3] == 0:
                mask[y * mask_row_bytes + x // 8] |= (0x80 >> (x % 8))
    return header + bytes(xor) + bytes(mask)


def make_png(size, pixels):
    """PNG-encoded RGBA for the 256x256 ICO entry."""
    def chunk(tag, data):
        return (struct.pack(">I", len(data)) + tag + data
                + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF))
    raw = bytearray()
    for y in range(size):
        raw.append(0)
        for r, g, b, a in pixels[y * size:(y + 1) * size]:
            raw += bytes((r, g, b, a))
    ihdr = struct.pack(">IIBBBBB", size, size, 8, 6, 0, 0, 0)
    return (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", ihdr)
            + chunk(b"IDAT", zlib.compress(bytes(raw), 9)) + chunk(b"IEND", b""))


def main():
    sizes = [16, 24, 32, 48, 64, 128, 256]
    images = []
    for s in sizes:
        pix = render(s)
        data = make_png(s, pix) if s == 256 else make_dib(s, pix)
        images.append((s, data))
        print(f"rendered {s}x{s}: {len(data)} bytes")

    count = len(images)
    out = bytearray(struct.pack("<HHH", 0, 1, count))
    offset = 6 + 16 * count
    for s, data in images:
        dim = 0 if s == 256 else s
        out += struct.pack("<BBBBHHII", dim, dim, 0, 0, 1, 32, len(data), offset)
        offset += len(data)
    for _, data in images:
        out += data
    ICO_PATH.write_bytes(bytes(out))
    print(f"wrote {ICO_PATH} ({len(out)} bytes)")

    # Clean browser-extension attributes from the SVG and normalize root size.
    txt = SRC.read_text(encoding="utf-8")
    txt = re.sub(r'\s+data-darkreader-inline-fill="[^"]*"', "", txt)
    txt = re.sub(r'\s+style="[^"]*darkreader[^"]*"', "", txt)
    txt = txt.replace('width="200" height="200"', 'width="1024" height="1024"')
    SVG_PATH.write_text(txt, encoding="utf-8")
    print(f"wrote {SVG_PATH}")


if __name__ == "__main__":
    main()
