#!/usr/bin/env python3
"""Packs the pixel N into the app: menu bar PNGs, tray ICOs and app icons.

The frames come from the motion build (icon-build/n-pixel/<theme>/<raster>/<sequence>/NN.png, hard pixels,
12 fps, last frame = target pose); the app icons come from the icon kit (icon-n/app-icon/).
This script only checks, renames and packs them.

  macos/Resources/nimbus-menubar-<frame>.png        light menu bar, 18 pt (@1x 18 px, @2x 36 px)
  macos/Resources/nimbus-menubar-dark-<frame>.png   dark menu bar
  windows/src/Nimbus/Assets/tray/{light,dark}/nimbus-tray-<frame>.ico   16/20/24/32 px (100/125/150/200 %)
  macos/AppIcon.icns, windows/src/Nimbus/Assets/nimbus.ico, docs/brand/app-icon*.png

Frames: poses off, on, check, fault; sequences <name>-NN as listed in SEQUENCES.

Usage: python3 tools/mark_icons.py <icon-build/n-pixel> <icon-n kit>
"""
import os
import shutil
import struct
import sys

from PIL import Image

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..')
POSES = ('off', 'on', 'check', 'fault')
SEQUENCES = {'switch-on': 7, 'switch-off': 4, 'off-to-checking': 5, 'checking-loop': 20, 'checking-to-on': 6,
             'to-fault': 4, 'fault-to-off': 3, 'fault-to-checking': 5, 'click-off': 2, 'click-on': 2, 'click-fault': 2}
RASTERS = {18: 'mac-1x', 36: 'mac-2x', 16: 'win-100', 20: 'win-125', 24: 'win-150', 32: 'win-200'}
TRAY_SIZES = (16, 20, 24, 32)


def sources(build, theme, size):
    base = os.path.join(build, theme, RASTERS[size])
    out = {}
    for name, count in [(p, 1) for p in POSES] + list(SEQUENCES.items()):
        folder = os.path.join(base, name)
        files = sorted(f for f in os.listdir(folder) if f.endswith('.png'))
        if len(files) != count:
            sys.exit(f'{folder}: {len(files)} frames, expected {count}')
        if count == 1:
            out[name] = os.path.join(folder, files[0])
        else:
            for i, f in enumerate(files):
                out[f'{name}-{i:02d}'] = os.path.join(folder, f)
    return out


def load(path, size):
    im = Image.open(path).convert('RGBA')
    if im.size != (size, size):
        sys.exit(f'{path}: {im.size}, expected {size}')
    if any(0 < a < 255 for a in im.getchannel('A').tobytes()):
        sys.exit(f'{path}: semi-transparent pixels')
    return im


def dib(im):
    size = im.size[0]
    raw = im.tobytes()
    px = [tuple(raw[i:i + 4]) for i in range(0, len(raw), 4)]
    rows = [px[r * size:(r + 1) * size] for r in range(size)]
    header = struct.pack('<IiiHHIIiiII', 40, size, size * 2, 1, 32, 0, 0, 0, 0, 0, 0)
    xor = b''.join(bytes((b, g, r, a)) for row in reversed(rows) for (r, g, b, a) in row)
    stride = ((size + 31) // 32) * 4
    mask = b''
    for row in reversed(rows):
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


def clean(folder, prefix):
    os.makedirs(folder, exist_ok=True)
    for name in os.listdir(folder):
        if name.startswith(prefix):
            os.remove(os.path.join(folder, name))


def main():
    if len(sys.argv) < 3:
        sys.exit(__doc__)
    build, kit = sys.argv[1], sys.argv[2]
    mac = os.path.join(ROOT, 'macos', 'Resources')
    tray = os.path.join(ROOT, 'windows', 'src', 'Nimbus', 'Assets', 'tray')
    clean(mac, 'nimbus-menubar-')
    for theme in ('light', 'dark'):
        clean(os.path.join(tray, theme), 'nimbus-tray-')
        prefix = 'nimbus-menubar-' if theme == 'light' else 'nimbus-menubar-dark-'
        one, two = sources(build, theme, 18), sources(build, theme, 36)
        for name in one:
            load(one[name], 18).save(os.path.join(mac, f'{prefix}{name}.png'), optimize=True)
            load(two[name], 36).save(os.path.join(mac, f'{prefix}{name}@2x.png'), optimize=True)
        sets = {s: sources(build, theme, s) for s in TRAY_SIZES}
        for name in sets[16]:
            images = [(s, dib(load(sets[s][name], s))) for s in TRAY_SIZES]
            with open(os.path.join(tray, theme, f'nimbus-tray-{name}.ico'), 'wb') as f:
                f.write(ico(images))
    app = os.path.join(kit, 'app-icon')
    shutil.copy(os.path.join(app, 'red-on-black', 'nimbus.icns'), os.path.join(ROOT, 'macos', 'AppIcon.icns'))
    shutil.copy(os.path.join(app, 'red-on-black', 'nimbus.ico'), os.path.join(ROOT, 'windows', 'src', 'Nimbus', 'Assets', 'nimbus.ico'))
    brand = os.path.join(ROOT, 'docs', 'brand')
    os.makedirs(brand, exist_ok=True)
    shutil.copy(os.path.join(app, 'red-on-black', 'app-icon-macos-1024.png'), os.path.join(brand, 'app-icon.png'))
    shutil.copy(os.path.join(app, 'white-on-red', 'app-icon-macos-1024.png'), os.path.join(brand, 'app-icon-alt.png'))
    print('ok')


if __name__ == '__main__':
    main()
