#!/usr/bin/env python3
"""Generates lib/ui/shell/brand_glyph.g.dart from the brand masters in assets/brand/.

Run from app/:

    python3 tool/make_brand_mark.py

The masters are plain SVG in the launcher's 108 grid, drawn by tool/make_whale_art.py: every
path is `M x y` followed by absolute `L` and `C` segments and `Z`. This script reads

    glyph-light.svg   the mark for light backgrounds   (paths + colour)
    glyph-dark.svg    the mark for dark backgrounds    (colour)
    tile.svg          the launcher tile                (tile path + its gradient)

and writes the paths as `Path` builders, the tile's gradient as a `ui.Gradient`, and the
measurements the widgets lay out with: the glyph's ink box, its aspect ratio and its
visual centre (the area centroid of its silhouette). Pure Python, no dependencies.
"""
import os
import re
import sys

APP = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = os.path.join(APP, 'assets', 'brand')
OUT = os.path.join(APP, 'lib', 'ui', 'shell', 'brand_glyph.g.dart')

NUM = r'-?\d+(?:\.\d+)?'


def read(name):
    return open(os.path.join(SRC, name), encoding='utf-8').read()


def paths(svg):
    out = {}
    for m in re.finditer(r'<path id="([^"]+)"[^>]*?\sd="([^"]+)"', svg):
        out[m.group(1)] = parse_d(m.group(2))
    return out


def parse_d(d):
    """[(x0, y0), [(p,) or (c1, c2, p3), ...]] per subpath."""
    toks = re.findall(r'[MLCZ]|' + NUM, d)
    subs, i, cur = [], 0, None
    while i < len(toks):
        t = toks[i]
        if t == 'M':
            cur = [(float(toks[i + 1]), float(toks[i + 2])), []]
            subs.append(cur)
            i += 3
        elif t in 'LC':
            n = 2 if t == 'L' else 6
            i += 1
            while i < len(toks) and toks[i] not in 'MLCZ':
                v = [float(x) for x in toks[i:i + n]]
                cur[1].append(tuple(zip(v[::2], v[1::2])))
                i += n
        elif t == 'Z':
            i += 1
        else:
            raise ValueError(f'unexpected token {t!r}: only M, L, C and Z are supported')
    return subs


def gradients(svg):
    out = {}
    for gid, attrs, body in re.findall(r'<linearGradient id="([^"]+)"([^>]*)>(.*?)</linearGradient>', svg):
        a = dict(re.findall(r'([\w-]+)="([^"]*)"', attrs))
        stops = [(float(o), c) for o, c in re.findall(r'<stop offset="([^"]+)" stop-color="(#[0-9A-Fa-f]{6})"/>', body)]
        out[gid] = dict(stops=stops, p1=(float(a['x1']), float(a['y1'])), p2=(float(a['x2']), float(a['y2'])))
    return out


def colour(svg):
    return re.search(r'<path id="body" fill="(#[0-9A-Fa-f]{6})"', svg)[1]


def bez(p0, c1, c2, p3, t):
    mt = 1 - t
    return tuple(mt ** 3 * a + 3 * mt * mt * t * b + 3 * mt * t * t * c + t ** 3 * d
                 for a, b, c, d in zip(p0, c1, c2, p3))


def flatten(subs, n=256):
    polys = []
    for start, segs in subs:
        pts, cur = [], start
        for seg in segs:
            pts += [cur] if len(seg) == 1 else [bez(cur, *seg, k / n) for k in range(n)]
            cur = seg[-1]
        polys.append(pts)
    return polys


def area_centroid(poly):
    a = cx = cy = 0.0
    for (x0, y0), (x1, y1) in zip(poly, poly[1:] + poly[:1]):
        k = x0 * y1 - x1 * y0
        a += k
        cx += (x0 + x1) * k
        cy += (y0 + y1) * k
    a /= 2
    return a, cx / (6 * a), cy / (6 * a)


def f(v):
    s = f'{v:.4f}'.rstrip('0').rstrip('.')
    return '0' if s in ('-0', '') else s


def dart_path(subs):
    lines = ['Path()']
    for (x, y), segs in subs:
        lines.append(f'    ..moveTo({f(x)}, {f(y)})')
        for seg in segs:
            call = 'lineTo' if len(seg) == 1 else 'cubicTo'
            lines.append(f"    ..{call}({', '.join(f(v) for p in seg for v in p)})")
        lines.append('    ..close()')
    return '\n'.join(lines)


def dart_color(hexc):
    return f'Color(0xFF{hexc[1:].upper()})'


def dart_gradient(g):
    cols = ', '.join(dart_color(c) for _, c in g['stops'])
    stops = ', '.join(f(o) for o, _ in g['stops'])
    (a, b), (c, d) = g['p1'], g['p2']
    return f'ui.Gradient.linear(Offset({f(a)}, {f(b)}), Offset({f(c)}, {f(d)}), const [{cols}], const [{stops}])'


def main():
    light, dark, tile = read('glyph-light.svg'), read('glyph-dark.svg'), read('tile.svg')
    p = paths(light)
    pt = paths(tile)
    for key in ('body', 'bubble-layer'):
        if key not in p:
            sys.exit(f'glyph-light.svg: path id="{key}" missing')

    # ink box and visual centre
    ink = flatten(p['body']) + flatten(p['bubble-layer'])
    xs = [x for poly in ink for x, _ in poly]
    ys = [y for poly in ink for _, y in poly]
    box = (min(xs), min(ys), max(xs), max(ys))
    tot = cx = cy = 0.0
    turn = area_centroid(max(ink, key=lambda poly: abs(area_centroid(poly)[0])))[0]
    for poly in ink:
        a, x, y = area_centroid(poly)
        if a * turn < 0:  # a hole: the whale weighs as a whole, not as its lines
            continue
        tot += a
        cx += a * x
        cy += a * y
    cx, cy = cx / tot, cy / tot
    w, h = box[2] - box[0], box[3] - box[1]

    out = f'''// GENERATED by tool/make_brand_mark.py from assets/brand/glyph-light.svg,
// glyph-dark.svg and tile.svg. Do not edit; change the masters and run the tool.
//
// The DSH iPhone glyph in the launcher's 108 grid: the same placement as the themed
// launcher layer (android/app/src/main/res/drawable/ic_launcher_monochrome.xml).

// dart format off
import 'dart:ui' as ui;
import 'dart:ui' show Color, Offset, Path, Rect, Shader;

/// Paths, colours and measurements of the brand glyph (see `brand_mark.dart`).
abstract final class BrandGlyph {{
  /// The glyph's ink box.
  static const box = Rect.fromLTRB({f(box[0])}, {f(box[1])}, {f(box[2])}, {f(box[3])});

  /// Width / height of [box].
  static const aspect = {w / h:.6f};

  /// Visual centre: the area centroid of the silhouette, in the grid.
  static const centroid = Offset({f(cx)}, {f(cy)});

  /// The tile: the 72-unit visible square of the launcher icon.
  static const tileBox = Rect.fromLTWH(18, 18, 72, 72);

  /// The whale's lines, as filled outlines.
  static final Path body = {dart_path(p['body'])};

  /// The eye.
  static final Path bubble = {dart_path(p['bubble-layer'])};

  /// The tile's rounded square (the app icon's outline).
  static final Path tile = {dart_path(pt['tile'])};

  static final Shader tileFill = {dart_gradient(gradients(tile)['tile-bg'])};

  /// The mark on light backgrounds (and the tile), and on dark ones.
  static const light = {dart_color(colour(light))};
  static const dark = {dart_color(colour(dark))};
}}
'''
    open(OUT, 'w', encoding='utf-8').write(out)
    print(f'wrote {os.path.relpath(OUT, APP)}: box {box}, aspect {w / h:.4f}, '
          f'centroid ({cx:.3f}, {cy:.3f}) = ({(cx - box[0]) / w:.4f}, {(cy - box[1]) / h:.4f}) of the box')


if __name__ == '__main__':
    main()
