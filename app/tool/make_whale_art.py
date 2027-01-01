#!/usr/bin/env python3
"""Draws DSH iPhone's mark, a line whale curled round to its own tail, and every icon made from it.

Run from app/ on a Mac (sips draws the SVG), with Pillow:

    python3 tool/make_whale_art.py && python3 tool/make_brand_mark.py

The whale is drawn once, below, in ring coordinates. From it come

    assets/brand/glyph-*.svg, tile.svg      the masters: fewer, heavier lines, for 16 to 64 px
    assets/brand/menu_bar.png               the Mac menu bar's template image
    the launcher icons of ios, android, ohos, macos, windows and linux, in place, and Android's
    themed layer and gradients              full detail, or the master's lines where they are small

Icons with a shape of their own keep the alpha they have. The four colours are the app's 桌面图标
choices (AppIconArt in lib/ui/settings/appearance/app_icon_picker.dart draws the same).
"""
import math
import pathlib
import re
import subprocess
import tempfile

from PIL import Image, ImageFilter

APP = pathlib.Path(__file__).resolve().parents[1]
BRAND = APP / 'assets/brand'
IOS = APP / 'ios/Runner/Assets.xcassets'
ANDROID = APP / 'android/app/src/main/res'
OHOS = [APP / 'ohos/AppScope/resources/base/media', APP / 'ohos/entry/src/main/resources/base/media']

# id: the background's two ends (the launcher's diagonal), the lines
COLOURS = {
    'mist': ('#FFFFFF', '#FFFFFF', '#2443B8'),
    'night': ('#2C3D6C', '#0C122D', '#BCD0FF'),
    'frost': ('#2B4FCF', '#2B4FCF', '#FFFFFF'),
    'ink': ('#292B30', '#0D0E11', '#F5F7FB'),
}
LIGHT, DARK = COLOURS['mist'][2], COLOURS['night'][2]  # the mark on light pages, on dark ones
DIAGONAL = 'x1="7.57" y1="-5.87" x2="100.43" y2="113.87"'
FULL, MARK = 7.6, 17  # line widths: the full drawing, the master

# ── The whale. s: degrees back from the snout along the ring; v: off the ring, + outward ──

CX, CY, R, A0 = 256, 262, 126, -52
OUT = [(0, 19), (4, 27), (14, 38), (36, 50), (72, 55), (120, 50), (180, 37), (245, 21), (300, 10), (334, 8)]
INN = [(0, 3), (4, -13), (14, -33), (38, -52), (74, -58), (120, -49), (180, -34), (245, -19), (300, -9), (334, -7)]


def P(s, v):
    a = math.radians(A0 - s)
    return CX + (R + v) * math.cos(a), CY + (R + v) * math.sin(a)


def interp(k, s):
    for i, ((a, x), (b, y)) in enumerate(zip(k, k[1:])):
        if a <= s <= b:
            p, q = k[max(i - 1, 0)], k[min(i + 2, len(k) - 1)]
            h, t = b - a, (s - a) / (b - a)
            m0, m1 = (y - p[1]) / (b - p[0]) * h, (q[1] - x) / (q[0] - a) * h
            return ((2 * t**3 - 3 * t * t + 1) * x + (t**3 - 2 * t * t + t) * m0
                    + (-2 * t**3 + 3 * t * t) * y + (t**3 - t * t) * m1)
    return k[-1][1] if s > k[-1][0] else k[0][1]


def out(s):
    return interp(OUT, s)


def inn(s):
    return interp(INN, s)


def run(f, a, b, n=360):
    return [P(a + (b - a) * i / n, f(a + (b - a) * i / n)) for i in range(n + 1)]


def smooth(*stretches, n=14):
    """Catmull-Rom through each stretch's (s, v) points, the stretches joined end to start."""
    o = []
    for sv in stretches:
        q = [sv[0], *sv, sv[-1]]
        part = []
        for i in range(1, len(q) - 2):
            for j in range(n + (i == len(q) - 3)):
                t = j / n
                part.append(tuple(
                    .5 * (2 * q[i][k] + (q[i + 1][k] - q[i - 1][k]) * t
                          + (2 * q[i - 1][k] - 5 * q[i][k] + 4 * q[i + 1][k] - q[i + 2][k]) * t * t
                          + (3 * q[i][k] - q[i - 1][k] - 3 * q[i + 1][k] + q[i + 2][k]) * t**3) for k in (0, 1)))
        o += part[1:] if o else part
    return [P(*p) for p in o]


FLUKES = ([(318, 8.6), (330, 10), (339, 19), (348, 42), (357, 76)], [(357, 76), (362, 50), (361, 24), (355, 0)],
          [(355, 0), (361, -24), (363, -52), (359, -84)], [(359, -84), (348, -44), (339, -18), (330, -9), (318, -7.8)])
EYE = P(58, 4)


def line(pts):
    return 'M' + 'L'.join(f'{x:.1f} {y:.1f}' for x, y in pts)


def taper(pts, w, head=.25):
    """An engraved line: it swells, then dies out."""
    n, left, right = len(pts) - 1, [], []
    for k, (x, y) in enumerate(pts):
        t = k / n
        h = w / 2 * (min(1, t / head)**.7 if t < head else (1 - (t - head) / (1 - head))**.8)
        (x0, y0), (x1, y1) = pts[max(k - 1, 0)], pts[min(k + 1, n)]
        d = math.hypot(x1 - x0, y1 - y0) or 1
        left.append((x - (y1 - y0) / d * h, y + (x1 - x0) / d * h))
        right.append((x + (y1 - y0) / d * h, y - (x1 - x0) / d * h))
    return f'<path d="{line(left + right[::-1])}Z"/>'


def whale(w, detail, eye=True):
    """Black lines over white fills, back to front, in the 72-unit visible square."""
    def stroke(d, k=1.0, fill='none'):
        return (f'<path d="{d}" fill="{fill}" stroke="#000" stroke-width="{w * k:.1f}" '
                'stroke-linecap="round" stroke-linejoin="round"/>')

    r = [stroke(line(smooth(*FLUKES)), fill='#fff')]
    if detail:
        for k in (.34, .66):
            r.append(taper(smooth([(338, 9 * k), (349, 42 * k), (357, 66 * k)]), w * .6))
            r.append(taper(smooth([(338, -9 * k), (349, -44 * k), (359, -72 * k)]), w * .6))
    r.append(stroke(line(smooth([(196, out(196) - 3), (212, out(212) + 17), (236, out(236) + 27)],
                                [(236, out(236) + 27), (228, out(228) + 11), (232, out(232) - 3)])), fill='#fff'))
    back, belly = run(out, 0, 320), run(inn, 320, 0)
    nose = smooth([(0, 4), (-2, 11), (0, 18)])[1:]
    r.append(f'<path d="{line(back + belly + nose)}Z" fill="#fff"/>' + stroke(line(belly + nose + back[1:])))
    if detail:  # the pleats, from the chin along the belly
        chin = [(0, 9), (16, 10), (34, 3), (50, -13), (70, -16), (130, -10)]
        for k in range(1, 6):
            f = k / 6
            r.append(taper(run(lambda s: inn(s) + (interp(chin, s) - inn(s)) * f, 14 + 4 * k, 96 - 6 * f), w * .72, .3))
    r.append(stroke(line(smooth([(-1.5, 10), (16, 10), (34, 3), (48, -11), (55, -14)])), .85))  # the mouth
    if eye:
        r.append(f'<circle cx="{EYE[0]:.1f}" cy="{EYE[1]:.1f}" r="{w * .8:.1f}"/>')
    if detail:
        for k, (a, b) in enumerate([(40, 296), (56, 262), (70, 232), (84, 204), (100, 178)]):
            r.append(taper(run(lambda s: out(s) * (.81 - k * .145), a, b), w * .62, .4))
    r.append(stroke(line(smooth([(82, -24), (92, -54), (110, -82), (136, -98)],  # the flipper
                                [(136, -98), (130, -70), (120, -46), (106, -22)])), fill='#fff'))
    if detail:
        for a, b in ((92, -36), (100, -32)):
            r.append(taper(smooth([(a, b), (a + 10, b - 26), (a + 24, b - 46)]), w * .55))
    return f'<g transform="scale({72 / 512}) translate(256 256) scale(1.06) translate(-230 -266)">{"".join(r)}</g>'


def grid(p):
    """A point of the drawing in the launcher's 108 grid, whose visible square starts at 18."""
    return tuple(18 + 72 / 512 * (256 + 1.06 * (v - o)) for v, o in zip(p, (230, 266)))


# ── Drawing ──

def raster(body, box='0 0 72 72', px=2048):
    with tempfile.TemporaryDirectory() as work:
        svg, png = pathlib.Path(work, 'a.svg'), pathlib.Path(work, 'a.png')
        svg.write_text(f'<svg xmlns="http://www.w3.org/2000/svg" width="{px}" height="{px}" viewBox="{box}">'
                       f'<rect x="-9" y="-9" width="999" height="999" fill="#fff"/>{body}</svg>')
        subprocess.run(['sips', '-s', 'format', 'png', svg, '--out', png], check=True, capture_output=True)
        return Image.open(png).convert('L').point(lambda v: 255 - v)


def trace(ink, unit):
    """[ink]'s edges as closed polylines in the 108 grid, outer edges one way round and holes the other."""
    w, h = ink.size
    px = ink.load()
    nxt = {}

    def cut(ax, ay, bx, by):
        a, b = px[ax, ay], px[bx, by]
        t = (127.5 - a) / (b - a)
        return ax + (bx - ax) * t, ay + (by - ay) * t

    for y in range(h - 1):
        for x in range(w - 1):
            c = [(x, y), (x + 1, y), (x + 1, y + 1), (x, y + 1)]
            on = [px[p] > 127 for p in c]
            if all(on) or not any(on):
                continue
            # Walking the cell clockwise: a link from where the walk leaves the ink to where it next enters.
            crossings = [(on[i], cut(*c[i], *c[(i + 1) % 4])) for i in range(4) if on[i] != on[(i + 1) % 4]]
            for i, (leaves, at) in enumerate(crossings):
                if leaves:
                    nxt[at] = crossings[(i + 1) % len(crossings)][1]
    loops = []
    while nxt:
        start, at = nxt.popitem()
        loop = [start]
        while at != start:
            loop.append(at)
            at = nxt.pop(at)
        half = len(loop) // 2
        loop = simplify(loop[:half + 1], .02 * unit)[:-1] + simplify(loop[half:] + loop[:1], .02 * unit)[:-1]
        if len(loop) > 4:  # not a speck where two lines meet
            loops.append([(18 + (x + .5) / unit, 18 + (y + .5) / unit) for x, y in loop])
    return sorted(loops, key=len, reverse=True)


def simplify(pts, tol):
    keep, todo = {0, len(pts) - 1}, [(0, len(pts) - 1)]
    while todo:
        a, b = todo.pop()
        (ax, ay), (bx, by) = pts[a], pts[b]
        d = math.hypot(bx - ax, by - ay) or 1
        far, at = 0, 0
        for i in range(a + 1, b):
            e = abs((pts[i][0] - ax) * (by - ay) - (pts[i][1] - ay) * (bx - ax)) / d
            if e > far:
                far, at = e, i
        if far > tol:
            keep.add(at)
            todo += [(a, at), (at, b)]
    return [pts[i] for i in sorted(keep)]


def master(name, box, defs, before, paint, body, eye):
    (BRAND / name).write_text(
        f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="{box}">\n'
        "<!-- DSH iPhone's mark, in the launcher's 108 grid. Drawn by app/tool/make_whale_art.py; "
        'app/tool/make_brand_mark.py turns it into app/lib/ui/shell/brand_glyph.g.dart. -->\n'
        f'{defs}{before}<path id="body" fill="{paint}" d="{body}"/>\n'
        f'<path id="bubble-layer" fill="{paint}" d="{eye}"/>\n</svg>\n')


def masters():
    unit = 2048 / 72
    loops = trace(raster(whale(MARK, False, eye=False)), unit)
    body = ''.join('M' + 'L'.join(f'{x:.2f} {y:.2f}' for x, y in loop) + 'Z' for loop in loops)
    # The eye the way round the outer edges go, or it would cut a hole.
    (x, y), r = grid(EYE), MARK * .8 * 1.06 * 72 / 512
    k = r * .5523
    turns = [(0, -r, k, -r, r, -k, r, 0), (r, 0, r, k, k, r, 0, r), (0, r, -k, r, -r, k, -r, 0),
             (-r, 0, -r, -k, -k, -r, 0, -r)]
    if sum(a[0] * b[1] - b[0] * a[1] for a, b in zip(loops[0], loops[0][1:] + loops[0][:1])) < 0:
        turns = [(t[6], t[7], t[4], t[5], t[2], t[3], t[0], t[1]) for t in turns[::-1]]
    eye = f'M{x + turns[0][0]:.3f} {y + turns[0][1]:.3f}' + ''.join(
        'C' + ' '.join(f'{v + (x, y)[i % 2]:.3f}' for i, v in enumerate(t[2:])) for t in turns) + 'Z'
    pts = [p for loop in loops for p in loop]
    x0, y0 = (min(p[i] for p in pts) for i in (0, 1))
    x1, y1 = (max(p[i] for p in pts) for i in (0, 1))
    box = f'{x0:.2f} {y0:.2f} {x1 - x0:.2f} {y1 - y0:.2f}'
    for name, paint in (('light', LIGHT), ('dark', DARK), ('mono', 'currentColor')):
        master(f'glyph-{name}.svg', box, '', '', paint, body, eye)
    outline = re.search(r'<path id="tile"[^>]*?\sd="([^"]+)"', (BRAND / 'tile.svg').read_text())[1]
    start, end, ink = COLOURS['mist']
    master('tile.svg', '18 18 72 72',
           f'<defs><linearGradient id="tile-bg" gradientUnits="userSpaceOnUse" {DIAGONAL}><stop offset="0" '
           f'stop-color="{start}"/><stop offset="1" stop-color="{end}"/></linearGradient></defs>\n',
           f'<path id="tile" fill="url(#tile-bg)" d="{outline}"/>\n', ink, body, eye)
    return outline, body, eye


# ── The icons ──

def rgb(c):
    return tuple(int(c[i:i + 2], 16) for i in (1, 3, 5))


def background(name, size, grid_box=(18, 72)):
    """The gradient over the grid's [grid_box] (start, side)."""
    (a, b, _), (o, side) = COLOURS[name], grid_box
    if a == b:
        return Image.new('RGB', (size, size), rgb(a))
    dx, dy = 100.43 - 7.57, 113.87 + 5.87
    im = Image.new('RGB', (size, size))
    a, b = rgb(a), rgb(b)
    row = []
    for y in range(size):
        for x in range(size):
            gx, gy = o + (x + .5) * side / size, o + (y + .5) * side / size
            t = min(1, max(0, ((gx - 7.57) * dx + (gy + 5.87) * dy) / (dx * dx + dy * dy)))
            row.append(tuple(round(p + (q - p) * t) for p, q in zip(a, b)))
    im.putdata(row)
    return im


class Icons:
    def __init__(self, outline):
        self.full, self.mark = raster(whale(FULL, True)), raster(whale(MARK, False))
        self.tile = raster(f'<path d="{outline}"/>', '18 18 72 72')

    def ink(self, size):
        """The lines at [size] px across the visible square: the heavier master where it is small."""
        return (self.full if size >= 160 else self.mark).resize((size, size), Image.LANCZOS)

    def square(self, name, size):
        im = background(name, size)
        im.paste(rgb(COLOURS[name][2]), mask=self.ink(size))
        return im

    def shaped(self, path, name):
        """[path] redrawn inside the shape it has."""
        alpha = Image.open(path).convert('RGBA').getchannel('A')
        x0, y0, x1, y1 = alpha.getbbox()
        im = Image.new('RGB', alpha.size, rgb(COLOURS[name][0]))
        im.paste(self.square(name, x1 - x0), (x0, y0))
        im.putalpha(alpha)
        im.save(path, optimize=True)

    def foreground(self, path, name, size):
        """The lines alone on the whole 108 grid."""
        inner = round(size * 72 / 108)
        alpha = Image.new('L', (size, size))
        alpha.paste(self.ink(inner), ((size - inner) // 2,) * 2)
        im = Image.new('RGB', (size, size), rgb(COLOURS[name][2]))
        im.putalpha(alpha)
        im.save(path, optimize=True)

    def on_mac(self, size):
        """An 824 px tile on a 1024 px canvas, with its shadow."""
        shape = Image.new('L', (1024, 1024))
        shape.paste(self.tile.resize((824, 824), Image.LANCZOS), (100, 100))
        shadow = Image.new('L', (1024, 1024))
        shadow.paste(shape, (0, 12))
        im = Image.new('RGBA', (1024, 1024))
        im.putalpha(shadow.filter(ImageFilter.GaussianBlur(14)).point(lambda v: round(v * .3)))
        art = Image.new('RGBA', (1024, 1024), rgb(COLOURS['mist'][0]) + (255,))
        inner = self.square('mist', 824)
        if size < 200:
            inner = background('mist', 824)
            inner.paste(rgb(COLOURS['mist'][2]), mask=self.mark.resize((824, 824), Image.LANCZOS))
        art.paste(inner, (100, 100))
        art.putalpha(shape)
        return Image.alpha_composite(im, art).resize((size, size), Image.LANCZOS)


def vector(path, comment, body):
    path.write_text(f'<?xml version="1.0" encoding="utf-8"?>\n<!-- {comment} -->\n'
                    '<vector xmlns:android="http://schemas.android.com/apk/res/android"\n'
                    + ('    xmlns:aapt="http://schemas.android.com/aapt"\n' if 'aapt:' in body else '')
                    + '    android:width="108dp"\n    android:height="108dp"\n'
                    '    android:viewportWidth="108"\n    android:viewportHeight="108">\n' + body + '</vector>\n')


def main():
    outline, body, eye = masters()
    icons = Icons(outline)
    for name in COLOURS:
        big = '' if name == 'mist' else name.capitalize()
        small = '' if name == 'mist' else f'_{name}'
        icons.square(name, 1024).save(next((IOS / f'AppIcon{big}.appiconset').glob('*.png')), optimize=True)
        icons.square(name, 512).save(IOS / f'LaunchIcon{name.capitalize()}.imageset/LaunchIcon{name.capitalize()}.png',
                                     optimize=True)
        for path in ANDROID.glob('mipmap-*dpi/'):
            icons.shaped(path / f'ic_launcher{small}.png', name)
            icons.shaped(path / f'ic_launcher{small}_round.png', name)
            layer = path / f'ic_launcher{small}_foreground.png'
            icons.foreground(layer, name, Image.open(layer).width)
        start, end, _ = COLOURS[name]
        xml = ANDROID / f'drawable/ic_launcher{small}_background.xml'
        text = re.sub(r'(offset="0" android:color="#FF)\w{6}', rf'\g<1>{start[1:]}', xml.read_text())
        xml.write_text(re.sub(r'(offset="1" android:color="#FF)\w{6}', rf'\g<1>{end[1:]}', text))
        for media in OHOS if name == 'mist' else OHOS[:1]:
            prefix = '' if name == 'mist' else f'{name}_'
            background(name, 1024, (0, 108)).save(media / f'{prefix}background.png', optimize=True)
            icons.foreground(media / f'{prefix}foreground.png', name, 1024)
    vector(ANDROID / 'drawable/ic_launcher_monochrome.xml',
           "Themed-icon (Android 13+) layer: the mark's lines, placed as in mipmap/ic_launcher_foreground.\n"
           '     Drawn by app/tool/make_whale_art.py.',
           ''.join(f'    <path\n        android:fillColor="#FFFFFFFF"\n        android:pathData="{d}" />\n'
                   for d in (body, eye)))
    for icon in ('icon.png', 'start_icon.png'):
        icons.shaped(OHOS[1] / icon, 'mist')
    icons.shaped(APP / 'linux/runner/resources/app_icon.png', 'mist')
    mac = APP / 'macos/Runner/Assets.xcassets/AppIcon.appiconset'
    for size in (16, 32, 64, 128, 256, 512, 1024):
        icons.on_mac(size).save(mac / f'app_icon_{size}.png', optimize=True)
    ico = []
    for size in (16, 24, 32, 48, 64, 128, 256):
        im = icons.square('mist', size)
        im.putalpha(icons.tile.resize((size, size), Image.LANCZOS))
        ico.append(im)
    ico[-1].save(APP / 'windows/runner/resources/app_icon.ico', sizes=[i.size for i in ico], append_images=ico[:-1])
    lines = icons.mark.crop(icons.mark.getbbox())
    lines.thumbnail((34, 34), Image.LANCZOS)
    alpha = Image.new('L', (36, 36))
    alpha.paste(lines, ((36 - lines.width) // 2, (36 - lines.height) // 2))
    menu = Image.new('RGBA', (36, 36))
    menu.putalpha(alpha)
    menu.save(BRAND / 'menu_bar.png', optimize=True)


if __name__ == '__main__':
    main()
