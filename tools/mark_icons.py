#!/usr/bin/env python3
"""Menu bar and tray icons: the r15 dot N, 5×5 grid, hand-placed pixels at every size (no scaling blur).

  macos/Resources/nimbus-menubar-*.png     18 pt template images (@1x 18 px, @2x 36 px), black + alpha
  windows/src/Nimbus/Assets/tray/{dark,light}/nimbus-tray-*.ico
                                           one set per taskbar theme, 16/20/24/32 px images in every ICO

States (the shape carries the state, never the colour alone):
  on                 all 13 dots
  off                all dots at 35 %
  fail               the middle diagonal dot is gone; on Windows the rest of the diagonal is amber
  connecting-NN      «Челнок»: an alpha wave runs across the columns and back, 12 frames (100 ms each)
  connecting-static  stems full, diagonal at 50 %: Reduce Motion, energy saver and after the 20 s cap

Pure Python, deterministic. Run from the repo root: python3 tools/mark_icons.py
"""
import math
import os
import struct
import zlib

COLS = ROWS = 5
STEMS = (0, 4)
DIAG = [(1, 1), (2, 2), (3, 3)]
GAP = (2, 2)
FRAMES = 12

# canvas -> (offset, dot, pitch); 20 and 24 px get bigger dots instead of a blurry scale of 16
TRAY = {16: (1, 2, 3), 20: (1, 3, 4), 24: (1, 3, 5), 32: (2, 4, 6)}
MENUBAR = {18: (2, 2, 3), 36: (4, 4, 6)}

TRAY_INK = {'dark': (255, 255, 255), 'light': (0, 0, 0)}
TRAY_AMBER = {'dark': (255, 176, 32), 'light': (178, 94, 0)}  # #FFB020 on dark, #B25E00 on light taskbars


def cells():
    return [(r, c) for r in range(ROWS) for c in STEMS] + DIAG


def chelnok(k):
    """Column alpha for frame k: the bright band eases out to the right stem and back."""
    pos = 2 * (1 - math.cos(2 * math.pi * k / FRAMES))
    return lambda r, c: 0.3 + 0.7 * max(0.0, 1 - abs(c - pos) / 1.5)


def states():
    """name -> {cell: (alpha, accent)}"""
    full = {cell: (1.0, False) for cell in cells()}
    out = {
        'on': full,
        'off': {cell: (0.35, False) for cell in cells()},
        'fail': {cell: (1.0, cell in DIAG) for cell in cells() if cell != GAP},
        'connecting-static': {cell: (0.5 if cell in DIAG else 1.0, False) for cell in cells()},
    }
    for k in range(FRAMES):
        a = chelnok(k)
        out[f'connecting-{k:02d}'] = {(r, c): (a(r, c), False) for (r, c) in cells()}
    return out


def raster(size, geometry, dots, ink, accent=None):
    off, dot, pitch = geometry
    px = [[(0, 0, 0, 0)] * size for _ in range(size)]
    for (r, c), (alpha, amber) in dots.items():
        rgb = accent if amber and accent else ink
        a = int(round(alpha * 255))
        for y in range(off + r * pitch, off + r * pitch + dot):
            for x in range(off + c * pitch, off + c * pitch + dot):
                px[y][x] = (*rgb, a)
    return px


def png(px):
    size = len(px)
    raw = b''.join(b'\0' + bytes(v for p in row for v in p) for row in px)
    chunk = lambda t, d: struct.pack('>I', len(d)) + t + d + struct.pack('>I', zlib.crc32(t + d) & 0xFFFFFFFF)
    return (b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', struct.pack('>IIBBBBB', size, size, 8, 6, 0, 0, 0))
            + chunk(b'IDAT', zlib.compress(raw, 9)) + chunk(b'IEND', b''))


def dib(px):
    size = len(px)
    header = struct.pack('<IiiHHIIiiII', 40, size, size * 2, 1, 32, 0, 0, 0, 0, 0, 0)
    xor = b''.join(bytes((b, g, r, a)) for row in reversed(px) for (r, g, b, a) in row)
    stride = ((size + 31) // 32) * 4
    mask = b''
    for row in reversed(px):
        bits = bytearray(stride)
        for x, (_, _, _, a) in enumerate(row):
            if a == 0:
                bits[x // 8] |= 0x80 >> (x % 8)
        mask += bytes(bits)
    return header + xor + mask


def ico(images):
    out = struct.pack('<HHH', 0, 1, len(images))
    offset = 6 + 16 * len(images)
    blobs = b''
    for size, blob in images:
        out += struct.pack('<BBBBHHII', size % 256, size % 256, 0, 0, 1, 32, len(blob), offset + len(blobs))
        blobs += blob
    return out + blobs


def write(path, data):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, 'wb') as f:
        f.write(data)


def main():
    root = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..')
    mac = os.path.join(root, 'macos', 'Resources')
    tray = os.path.join(root, 'windows', 'src', 'Nimbus', 'Assets', 'tray')
    for name, dots in states().items():
        for size, suffix in ((18, ''), (36, '@2x')):
            write(os.path.join(mac, f'nimbus-menubar-{name}{suffix}.png'), png(raster(size, MENUBAR[size], dots, (0, 0, 0))))
        for theme in TRAY_INK:
            images = [(s, dib(raster(s, TRAY[s], dots, TRAY_INK[theme], TRAY_AMBER[theme]))) for s in sorted(TRAY)]
            write(os.path.join(tray, theme, f'nimbus-tray-{name}.ico'), ico(images))
    print('ok')


if __name__ == '__main__':
    main()
