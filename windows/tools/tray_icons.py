#!/usr/bin/env python3
"""Tray icons of r15 variant 1 «Ровные 5×5» (nimbus-design/r15, src/geom.py, src/marks.py, src/build.py).

Writes windows/src/Nimbus/Assets/tray/{dark,light}/*.ico: one set per taskbar theme (dark = white/light marks on a
dark taskbar, light = dark marks on a light one), each ICO with 16/20/24/32 px 32-bit DIB images.

  off, fail             monochrome, white on dark / black on light (r15 template)
  on                    the red shimmer at t = 0 (the still frame while the animation is paused)
  on-shimmer-NN         the red shimmer, SHIMMER frames over 3 s (r15 color/wave; r15 ships 16, we use 20 = 150 ms, 6.7 fps)
  connecting-NN         «Челнок» in dots, 7 frames (r15 color/wave frames: the diagonal runs out and back)
  connecting-static     still connecting frame (Reduce Motion, after the 20 s cap, while paused)

Pure Python, no dependencies, deterministic: same input, same bytes. Run from the repo root:
  python3 windows/tools/tray_icons.py
"""
import math
import os
import struct

SHIMMER = 20  # frames of the 3 s shimmer: 150 ms per frame, 6.7 fps

# r15 geom.py, variant '1'
COLS = ROWS = 5
STEMS = (0, 4)
DIAG = [(1, 1), (2, 2), (3, 3)]
FAIL_GAP = [1]
STILL = [0, 1]  # «rm»: the still connecting frame lights the first two diagonal dots
SIZES = {16: (3, 2), 20: (4, 2), 24: (5, 2), 32: (6, 4)}  # canvas -> (pitch, dot)
CHELNOK = [[], [0], [1], [2], [1], [0], [0, 1, 2]]

# r15 marks.py palettes (dark = for a dark bar, light = for a light bar)
PAL = {
    'dark': dict(lo=(229, 53, 43), hi=(255, 138, 128), mono=(255, 255, 255)),
    'light': dict(lo=(150, 14, 16), hi=(205, 40, 32), mono=(0, 0, 0)),
}


def lerp(a, b, t):
    return tuple(int(round(x + (y - x) * t)) for x, y in zip(a, b))


def wave(pal, r, c, t):
    k = (r + c) / (ROWS - 1 + COLS - 1)
    i = .5 + .5 * math.cos(2 * math.pi * (t - k))
    return lerp(pal['lo'], pal['hi'], i)


def lit_cells(state, lit=None):
    out = [(r, c) for r in range(ROWS) for c in STEMS]
    for i, (r, c) in enumerate(DIAG):
        if state == 'on' or (state == 'fail' and i not in FAIL_GAP) or (state == 'frame' and i in (lit or [])):
            out.append((r, c))
    return out


def raster(size, state, lit, color):
    """size×size RGBA rows (top-down); color(r, c) gives the dot colour."""
    pitch, dot = SIZES[size]
    w = (COLS - 1) * pitch + dot
    x0 = y0 = (size - w) // 2
    px = [[(0, 0, 0, 0)] * size for _ in range(size)]
    for r, c in lit_cells(state, lit):
        rgb = color(r, c)
        for y in range(y0 + r * pitch, y0 + r * pitch + dot):
            for x in range(x0 + c * pitch, x0 + c * pitch + dot):
                px[y][x] = (*rgb, 255)
    return px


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


def icons(theme):
    pal = PAL[theme]
    mono = lambda r, c: pal['mono']
    yield 'nimbus-tray-off', 'off', None, mono
    yield 'nimbus-tray-fail', 'fail', None, mono
    yield 'nimbus-tray-on', 'on', None, lambda r, c: wave(pal, r, c, 0.0)
    for i in range(SHIMMER):
        yield f'nimbus-tray-on-shimmer-{i:02d}', 'on', None, lambda r, c, t=i / SHIMMER: wave(pal, r, c, t)
    for i, lit in enumerate(CHELNOK):
        yield f'nimbus-tray-connecting-{i:02d}', 'frame', lit, lambda r, c, t=i / len(CHELNOK): wave(pal, r, c, t)
    yield 'nimbus-tray-connecting-static', 'frame', STILL, lambda r, c: wave(pal, r, c, 0.0)


def main():
    root = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'src', 'Nimbus', 'Assets', 'tray')
    for theme in PAL:
        out = os.path.join(root, theme)
        os.makedirs(out, exist_ok=True)
        for name, state, lit, color in icons(theme):
            data = ico([(s, dib(raster(s, state, lit, color))) for s in sorted(SIZES)])
            with open(os.path.join(out, name + '.ico'), 'wb') as f:
                f.write(data)
    print('ok')


if __name__ == '__main__':
    main()
