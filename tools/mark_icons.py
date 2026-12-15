#!/usr/bin/env python3
"""Menu bar and tray icons. Hand-placed pixels at every size (no scaling blur).

  macos/Resources/nimbus-menubar-*.png     18 pt template images (@1x 18 px, @2x 36 px)
                                           black RGB and alpha only. The solid r5 N.
  windows/src/Nimbus/Assets/tray/{dark,light}/nimbus-tray-*.ico
                                           the r15 dot N, one set per taskbar theme,
                                           16/20/24/32 px images in every ICO

Menu bar (shape carries the state; alpha carries the weight):
  on                 filled N, alpha 255
  off                N outline, alpha 255, same center as the fill
  fail               filled N with the middle of the diagonal removed
  connecting-NN      «Челнок», 12 frames × 100 ms (1.2 s). Stems stay at 255.
                     The diagonal track is alpha 128. A segment of length 0.23
                     eases along it and back:
                       start = (1 - 0.23) * (1 - cos(2π k/12)) / 2
                     The segment is alpha 255. Frame 0 is the top, frame 6 the bottom.
  connecting-static  the same N with the segment parked at 0.44 (the rest pose)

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


# Solid N from the r5 redraw, inclusive x-runs per row. 18 and 36 are drawn separately.
# Off is the centerline outline. Fail is the fill with the middle of the diagonal cut out.
ON_18 = [
    (2, [(3, 6), (13, 14)]), (3, [(3, 7), (13, 14)]), (4, [(3, 7), (13, 14)]),
    (5, [(3, 4), (6, 8), (13, 14)]), (6, [(3, 4), (6, 8), (13, 14)]),
    (7, [(3, 4), (7, 9), (13, 14)]), (8, [(3, 4), (7, 9), (13, 14)]),
    (9, [(3, 4), (8, 10), (13, 14)]), (10, [(3, 4), (8, 10), (13, 14)]),
    (11, [(3, 4), (9, 11), (13, 14)]), (12, [(3, 4), (9, 11), (13, 14)]),
    (13, [(3, 4), (10, 14)]), (14, [(3, 4), (10, 14)]), (15, [(3, 4), (11, 14)]),
]
OFF_18 = [
    (2, [(4, 5), (13, 13)]), (3, [(4, 4), (6, 6), (13, 13)]), (4, [(4, 4), (6, 6), (13, 13)]),
    (5, [(4, 4), (7, 7), (13, 13)]), (6, [(4, 4), (7, 7), (13, 13)]),
    (7, [(4, 4), (8, 8), (13, 13)]), (8, [(4, 4), (8, 8), (13, 13)]),
    (9, [(4, 4), (9, 9), (13, 13)]), (10, [(4, 4), (9, 9), (13, 13)]),
    (11, [(4, 4), (10, 10), (13, 13)]), (12, [(4, 4), (10, 10), (13, 13)]),
    (13, [(4, 4), (11, 11), (13, 13)]), (14, [(4, 4), (11, 11), (13, 13)]),
    (15, [(4, 4), (12, 13)]),
]
FAIL_18 = [
    (2, [(3, 6), (13, 14)]), (3, [(3, 7), (13, 14)]), (4, [(3, 7), (13, 14)]),
    (5, [(3, 4), (6, 8), (13, 14)]), (6, [(3, 4), (6, 8), (13, 14)]),
    (7, [(3, 4), (13, 14)]), (8, [(3, 4), (13, 14)]), (9, [(3, 4), (13, 14)]),
    (10, [(3, 4), (13, 14)]),
    (11, [(3, 4), (9, 11), (13, 14)]), (12, [(3, 4), (9, 11), (13, 14)]),
    (13, [(3, 4), (10, 14)]), (14, [(3, 4), (10, 14)]), (15, [(3, 4), (11, 14)]),
]
ON_36 = [
    (4, [(6, 13), (25, 29)]), (5, [(6, 14), (25, 29)]), (6, [(6, 14), (25, 29)]),
    (7, [(6, 15), (25, 29)]), (8, [(6, 15), (25, 29)]), (9, [(6, 16), (25, 29)]),
    (10, [(6, 16), (25, 29)]), (11, [(6, 10), (12, 17), (25, 29)]),
    (12, [(6, 10), (12, 17), (25, 29)]), (13, [(6, 10), (13, 18), (25, 29)]),
    (14, [(6, 10), (13, 18), (25, 29)]), (15, [(6, 10), (14, 19), (25, 29)]),
    (16, [(6, 10), (14, 19), (25, 29)]), (17, [(6, 10), (15, 20), (25, 29)]),
    (18, [(6, 10), (15, 20), (25, 29)]), (19, [(6, 10), (16, 21), (25, 29)]),
    (20, [(6, 10), (16, 21), (25, 29)]), (21, [(6, 10), (17, 22), (25, 29)]),
    (22, [(6, 10), (17, 22), (25, 29)]), (23, [(6, 10), (18, 23), (25, 29)]),
    (24, [(6, 10), (18, 23), (25, 29)]), (25, [(6, 10), (19, 29)]), (26, [(6, 10), (19, 29)]),
    (27, [(6, 10), (20, 29)]), (28, [(6, 10), (20, 29)]), (29, [(6, 10), (21, 29)]),
    (30, [(6, 10), (21, 29)]), (31, [(6, 10), (22, 29)]),
]
OFF_36 = [
    (4, [(8, 12), (26, 27)]), (5, [(8, 12), (26, 27)]),
    (6, [(8, 9), (11, 13), (26, 27)]), (7, [(8, 9), (11, 13), (26, 27)]),
    (8, [(8, 9), (12, 14), (26, 27)]), (9, [(8, 9), (12, 14), (26, 27)]),
    (10, [(8, 9), (13, 15), (26, 27)]), (11, [(8, 9), (13, 15), (26, 27)]),
    (12, [(8, 9), (14, 16), (26, 27)]), (13, [(8, 9), (14, 16), (26, 27)]),
    (14, [(8, 9), (15, 17), (26, 27)]), (15, [(8, 9), (15, 17), (26, 27)]),
    (16, [(8, 9), (16, 18), (26, 27)]), (17, [(8, 9), (16, 18), (26, 27)]),
    (18, [(8, 9), (17, 19), (26, 27)]), (19, [(8, 9), (17, 19), (26, 27)]),
    (20, [(8, 9), (18, 20), (26, 27)]), (21, [(8, 9), (18, 20), (26, 27)]),
    (22, [(8, 9), (19, 21), (26, 27)]), (23, [(8, 9), (19, 21), (26, 27)]),
    (24, [(8, 9), (20, 22), (26, 27)]), (25, [(8, 9), (20, 22), (26, 27)]),
    (26, [(8, 9), (21, 23), (26, 27)]), (27, [(8, 9), (21, 23), (26, 27)]),
    (28, [(8, 9), (22, 24), (26, 27)]), (29, [(8, 9), (22, 24), (26, 27)]),
    (30, [(8, 9), (23, 27)]), (31, [(8, 9), (23, 27)]),
]
FAIL_36 = [
    (4, [(6, 13), (25, 29)]), (5, [(6, 14), (25, 29)]), (6, [(6, 14), (25, 29)]),
    (7, [(6, 15), (25, 29)]), (8, [(6, 15), (25, 29)]), (9, [(6, 16), (25, 29)]),
    (10, [(6, 16), (25, 29)]), (11, [(6, 10), (12, 17), (25, 29)]),
    (12, [(6, 10), (12, 17), (25, 29)]),
    (13, [(6, 10), (25, 29)]), (14, [(6, 10), (25, 29)]), (15, [(6, 10), (25, 29)]),
    (16, [(6, 10), (25, 29)]), (17, [(6, 10), (25, 29)]), (18, [(6, 10), (25, 29)]),
    (19, [(6, 10), (25, 29)]), (20, [(6, 10), (25, 29)]), (21, [(6, 10), (25, 29)]),
    (22, [(6, 10), (25, 29)]),
    (23, [(6, 10), (18, 23), (25, 29)]), (24, [(6, 10), (18, 23), (25, 29)]),
    (25, [(6, 10), (19, 29)]), (26, [(6, 10), (19, 29)]), (27, [(6, 10), (20, 29)]),
    (28, [(6, 10), (20, 29)]), (29, [(6, 10), (21, 29)]), (30, [(6, 10), (21, 29)]),
    (31, [(6, 10), (22, 29)]),
]

# «Челнок». Length is the fraction of the diagonal the bright slice covers.
# The still pose is where Reduce Motion, the energy saver and the 20 s cap park it.
CHELNOK_LENGTH = 0.23
CHELNOK_STILL = 0.44
DIAGONAL_ALPHA = 128


def mask_from(size, runs):
    grid = [[False] * size for _ in range(size)]
    for y, spans in runs:
        for x0, x1 in spans:
            for x in range(x0, x1 + 1):
                grid[y][x] = True
    return grid


def filled(grid):
    return [[(0, 0, 0, 255 if bit else 0) for bit in row] for row in grid]


def stem_columns(grid):
    """Columns filled on every row of the N. They stay solid so the letter does not flicker."""
    rows = [y for y, row in enumerate(grid) if any(row)]
    return {x for x in range(len(grid)) if all(grid[y][x] for y in rows)}


def segment_start(phase):
    """Where the slice begins, 0 at the top of the diagonal and back. Ease is one cosine."""
    return (1 - CHELNOK_LENGTH) * (1 - math.cos(2 * math.pi * phase)) / 2


def connecting(grid, start):
    """Stems at full alpha, diagonal track at half, the slice at full. A row is in the slice
    when the slice overlaps that row's band of the diagonal, so a step never opens a gap."""
    stems = stem_columns(grid)
    rows = [y for y, row in enumerate(grid) if any(row)]
    y0, y1 = rows[0], rows[-1]
    span = y1 - y0 + 1
    end = start + CHELNOK_LENGTH
    image = [[(0, 0, 0, 0) for _ in row] for row in grid]
    for y, row in enumerate(grid):
        band0 = (y - y0) / span
        band1 = (y - y0 + 1) / span
        hot = band1 > start - 1e-9 and band0 < end + 1e-9
        for x, bit in enumerate(row):
            if not bit:
                continue
            image[y][x] = (0, 0, 0, 255 if x in stems or hot else DIAGONAL_ALPHA)
    return image


def check_template(image, track):
    allowed = (0, 255, DIAGONAL_ALPHA) if track else (0, 255)
    for row in image:
        for pixel in row:
            if pixel[0] or pixel[1] or pixel[2] or pixel[3] not in allowed:
                raise SystemExit(f'not a template pixel {pixel}')


def write_menubar(root):
    mac = os.path.join(root, 'macos', 'Resources')
    shapes = {
        18: {'on': mask_from(18, ON_18), 'off': mask_from(18, OFF_18), 'fail': mask_from(18, FAIL_18)},
        36: {'on': mask_from(36, ON_36), 'off': mask_from(36, OFF_36), 'fail': mask_from(36, FAIL_36)},
    }
    for size, suffix in ((18, ''), (36, '@2x')):
        for name in ('on', 'off', 'fail'):
            image = filled(shapes[size][name])
            check_template(image, track=False)
            write(os.path.join(mac, f'nimbus-menubar-{name}{suffix}.png'), png(image))
        still = connecting(shapes[size]['on'], CHELNOK_STILL)
        check_template(still, track=True)
        write(os.path.join(mac, f'nimbus-menubar-connecting-static{suffix}.png'), png(still))
        for k in range(FRAMES):
            image = connecting(shapes[size]['on'], segment_start(k / FRAMES))
            check_template(image, track=True)
            write(os.path.join(mac, f'nimbus-menubar-connecting-{k:02d}{suffix}.png'), png(image))


def main():
    root = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..')
    write_menubar(root)
    tray = os.path.join(root, 'windows', 'src', 'Nimbus', 'Assets', 'tray')
    for name, dots in states().items():
        for theme in TRAY_INK:
            images = [(s, dib(raster(s, TRAY[s], dots, TRAY_INK[theme], TRAY_AMBER[theme]))) for s in sorted(TRAY)]
            write(os.path.join(tray, theme, f'nimbus-tray-{name}.ico'), ico(images))
    print('ok')


if __name__ == '__main__':
    main()
