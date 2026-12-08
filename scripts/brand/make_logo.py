#!/usr/bin/env python3
"""Draws the Dephx Notes logo: an olive branch that writes.

The branch is the pen, the way the oldest pens were: a stick cut to a sharp point. The
end of the olive branch is whittled to a point with the pale cut wood showing, leaves sweep
back along it, and the point is finishing a handwritten line with a cursive loop in it. Everything is computed here so the shapes stay the same at every size.

Writes, into design/brand/:
  logo-mark.svg         olive mark, transparent background (for light surfaces)
  logo-mark-white.svg   white mark, transparent background (for olive and dark surfaces)
  logo-mark-tinted.svg  grey mark, transparent background (the iPadOS tinted icon)
  app-icon.svg          1024 x 1024 app icon: white mark on olive

Build everything, including the app's icon and logo images:  scripts/brand/build.sh
"""

import math
import re
from pathlib import Path

OLIVE_DEEP = "#4A5722"
OLIVE = "#5E6B2D"
OLIVE_LIGHT = "#76853D"
CREAM = "#FBF8EE"
OLIVE_FRUIT_ON_DARK = "#C9D08A"
OLIVE_FRUIT_ON_LIGHT = "#8E9C4F"

SIZE = 1024


# Geometry helpers -------------------------------------------------------------------------

def catmull_rom(points, samples_per_segment=40):
    """A smooth curve through every point (centripetal enough for these gentle shapes)."""
    pts = [points[0]] + points + [points[-1]]
    out = []
    for i in range(1, len(pts) - 2):
        p0, p1, p2, p3 = pts[i - 1], pts[i], pts[i + 1], pts[i + 2]
        for k in range(samples_per_segment):
            t = k / samples_per_segment
            t2, t3 = t * t, t * t * t
            x = 0.5 * ((2 * p1[0]) + (-p0[0] + p2[0]) * t + (2 * p0[0] - 5 * p1[0] + 4 * p2[0] - p3[0]) * t2
                       + (-p0[0] + 3 * p1[0] - 3 * p2[0] + p3[0]) * t3)
            y = 0.5 * ((2 * p1[1]) + (-p0[1] + p2[1]) * t + (2 * p0[1] - 5 * p1[1] + 4 * p2[1] - p3[1]) * t2
                       + (-p0[1] + 3 * p1[1] - 3 * p2[1] + p3[1]) * t3)
            out.append((x, y))
    out.append(points[-1])
    return out


def arc_lengths(path):
    acc = [0.0]
    for a, b in zip(path, path[1:]):
        acc.append(acc[-1] + math.dist(a, b))
    return acc


def point_at(path, lengths, s):
    """Point and unit tangent at fraction s (0..1) of the curve's length."""
    target = s * lengths[-1]
    for i in range(1, len(path)):
        if lengths[i] >= target:
            seg = lengths[i] - lengths[i - 1] or 1
            f = (target - lengths[i - 1]) / seg
            a, b = path[i - 1], path[i]
            p = (a[0] + (b[0] - a[0]) * f, a[1] + (b[1] - a[1]) * f)
            d = math.dist(a, b) or 1
            return p, ((b[0] - a[0]) / d, (b[1] - a[1]) / d)
    a, b = path[-2], path[-1]
    d = math.dist(a, b) or 1
    return b, ((b[0] - a[0]) / d, (b[1] - a[1]) / d)


def smoothstep(a, b, x):
    t = max(0.0, min(1.0, (x - a) / (b - a)))
    return t * t * (3 - 2 * t)


def stem_width(s):
    """The branch: full weight where it meets the point, tapering to a fine growing tip."""
    return 7 + 33 * (1 - smoothstep(0.0, 1.0, s)) ** 0.8


def ink_width(s):
    """The written line: it starts as a hairline and gains weight as the pen presses on
    towards the point, with a little swell where the loop turns."""
    return (3 + 14 * smoothstep(0.0, 0.35, s) + 5 * math.exp(-((s - 0.33) / 0.08) ** 2)
            - 7 * smoothstep(0.86, 1.0, s))


def stroke_outline(path, width_fn):
    lengths = arc_lengths(path)
    total = lengths[-1]
    left, right = [], []
    for i, p in enumerate(path):
        a = path[max(i - 1, 0)]
        b = path[min(i + 1, len(path) - 1)]
        d = math.dist(a, b) or 1
        nx, ny = -(b[1] - a[1]) / d, (b[0] - a[0]) / d
        w = width_fn(lengths[i] / total) / 2
        left.append((p[0] + nx * w, p[1] + ny * w))
        right.append((p[0] - nx * w, p[1] - ny * w))
    ring = left + right[::-1]
    return "M" + " L".join(f"{x:.1f},{y:.1f}" for x, y in ring) + " Z"


def leaf(base, angle, length, width_ratio=0.21):
    """A narrow olive leaf from base, pointing at angle (radians), widest a little below the middle."""
    ux, uy = math.cos(angle), math.sin(angle)
    nx, ny = -uy, ux
    tip = (base[0] + ux * length, base[1] + uy * length)
    w = length * width_ratio
    c1a = (base[0] + ux * length * 0.30 + nx * w, base[1] + uy * length * 0.30 + ny * w)
    c1b = (base[0] + ux * length * 0.78 + nx * w * 0.55, base[1] + uy * length * 0.78 + ny * w * 0.55)
    c2a = (base[0] + ux * length * 0.78 - nx * w * 0.55, base[1] + uy * length * 0.78 - ny * w * 0.55)
    c2b = (base[0] + ux * length * 0.30 - nx * w, base[1] + uy * length * 0.30 - ny * w)
    f = lambda p: f"{p[0]:.1f},{p[1]:.1f}"
    return f"M{f(base)} C{f(c1a)} {f(c1b)} {f(tip)} C{f(c2a)} {f(c2b)} {f(base)} Z"


# The drawing ----------------------------------------------------------------------------

# The pen is held as a right hand holds it: point at the bottom, top leaning up and to the right.
TIP = (600, 760)
PEN_AXIS = math.radians(-52)          # from the point towards the top of the branch
POINT_LENGTH = 170                      # how long the whittled point is
POINT_WIDTH = 40                        # the branch's full weight, where the cut begins
STEM_LENGTH = 580
STEM_BEND = 30                        # how far the branch bows away from a straight line

# The line the pen has just written, left to right, ending at the point: a hairline start,
# one cursive loop, then an easy wave into the point.
INK_POINTS = [
    (176, 796), (250, 762), (300, 712), (310, 660), (282, 634),
    (248, 652), (240, 712), (272, 772), (338, 800), (414, 790), (478, 768),
    (536, 764), (600, 760),
]

# (position along the stem, side, length): leaves sweep back towards the top of the branch
# like a quill's feathers, longest in the middle.
LEAVES = [
    (0.40, -1, 128), (0.48, +1, 150), (0.56, -1, 166), (0.64, +1, 170),
    (0.72, -1, 162), (0.80, +1, 146), (0.88, -1, 124),
]
LEAF_ANGLE = math.radians(34)

# (position along the stem, stalk length, radius x, radius y): olives hang from the underside.
OLIVES = [
    (0.25, 28, 26, 34),
    (0.36, 24, 22, 29),
]


def rotate(v, angle):
    return (v[0] * math.cos(angle) - v[1] * math.sin(angle), v[0] * math.sin(angle) + v[1] * math.cos(angle))


def point_path():
    """The whittled point: the branch cut to a sharp tip at TIP, and the pale face the
    knife left on it. Returns (point, cut face, where the bark begins)."""
    u = (math.cos(PEN_AXIS), math.sin(PEN_AXIS))   # along the pen, away from the tip
    n = (-u[1], u[0])                               # across the pen
    L, W = POINT_LENGTH, POINT_WIDTH

    def at(x, y):
        return (TIP[0] + n[0] * x * W + u[0] * y * L, TIP[1] + n[1] * x * W + u[1] * y * L)

    f = lambda p: f"{p[0]:.1f},{p[1]:.1f}"
    # The bark side keeps the branch's round and meets the bark heading straight along the
    # pen; the other side is the knife's straight cut.
    point = f"M{f(at(0, 0))} Q{f(at(0.5, 0.55))} {f(at(0.5, 1.0))} L{f(at(-0.5, 1.0))} Z"
    # The bare wood the cut exposed: it runs along the cut edge from the tip and curves back
    # to the bark where the cut ends.
    face = (f"M{f(at(0, 0.02))} L{f(at(-0.5, 0.98))} "
            f"C{f(at(-0.28, 1.0))} {f(at(0.10, 0.82))} {f(at(0.14, 0.56))} "
            f"C{f(at(0.14, 0.34))} {f(at(0.06, 0.14))} {f(at(0, 0.02))} Z")
    # The bark starts just inside the point, so its square end is hidden and nothing shows
    # at the join.
    return point, face, at(0, 0.92)


def stem_points(base):
    """The branch rises from where the bark begins along the pen's axis, bowing gently."""
    u = (math.cos(PEN_AXIS), math.sin(PEN_AXIS))
    n = (-u[1], u[0])
    pts = []
    for k in range(5):
        t = k / 4
        # Leaves the point straight along its axis, so bark and cut meet without a step.
        bow = STEM_BEND * math.sin(math.pi * t) ** 2
        pts.append((base[0] + u[0] * STEM_LENGTH * t + n[0] * bow,
                    base[1] + u[1] * STEM_LENGTH * t + n[1] * bow))
    return pts


def numbers(d):
    """Every x,y pair in a path string, for measuring the drawing."""
    vals = [float(v) for v in re.findall(r"-?\d+(?:\.\d+)?", d)]
    return list(zip(vals[0::2], vals[1::2]))


def mark_elements(ink, fruit):
    """The mark's SVG elements, plus points that cover its outline (for centring it)."""
    parts, extent = [], []

    def add(d, color=ink, rule=""):
        parts.append(f'<path d="{d}" fill="{color}"{rule}/>')
        extent.extend(numbers(d))

    ink_line = catmull_rom(INK_POINTS)
    add(stroke_outline(ink_line, ink_width))

    point, face, base = point_path()
    add(point)
    # The cut face lies inside the point, so it is drawn but not measured.
    parts.append(f'<path d="{face}" fill="{fruit}"/>')

    stem = catmull_rom(stem_points(base))
    lengths = arc_lengths(stem)
    add(stroke_outline(stem, stem_width))

    # The terminal leaf continues the branch past its tip.
    tip, tangent = point_at(stem, lengths, 1.0)
    add(leaf(tip, math.atan2(tangent[1], tangent[0]), 120, 0.22))

    for s, side, length in LEAVES:
        p, t = point_at(stem, lengths, s)
        add(leaf(p, math.atan2(t[1], t[0]) + side * LEAF_ANGLE, length))

    for s, stalk, rx, ry in OLIVES:
        p, t = point_at(stem, lengths, s)
        # The underside of the branch is the side facing down.
        n = (-t[1], t[0])
        if n[1] < 0:
            n = (-n[0], -n[1])
        hang = math.atan2(n[1] + 0.5, n[0])
        end = (p[0] + math.cos(hang) * stalk, p[1] + math.sin(hang) * stalk)
        cx, cy = end[0] + math.cos(hang) * ry * 0.85, end[1] + math.sin(hang) * ry * 0.85
        rot = math.degrees(hang) - 90
        parts.append(f'<path d="M{p[0]:.1f},{p[1]:.1f} L{end[0]:.1f},{end[1]:.1f}" '
                     f'stroke="{ink}" stroke-width="7" stroke-linecap="round" fill="none"/>')
        parts.append(f'<ellipse cx="{cx:.1f}" cy="{cy:.1f}" rx="{rx}" ry="{ry}" '
                     f'transform="rotate({rot:.1f} {cx:.1f} {cy:.1f})" fill="{fruit}"/>')
        extent += [(cx - ry, cy - ry), (cx + ry, cy + ry)]
    return "\n  ".join(parts), extent


# How far the whole branch is turned (degrees, clockwise), and how much of the square it fills.
TILT = 0
FILL = 0.84


def placement(extent):
    """Turns the branch by TILT, then centres it and scales it to FILL of the square, leaving
    the margin iPadOS's rounded icon mask needs."""
    a = math.radians(TILT)
    turned = [(x * math.cos(a) - y * math.sin(a), x * math.sin(a) + y * math.cos(a)) for x, y in extent]
    xs, ys = [p[0] for p in turned], [p[1] for p in turned]
    scale = FILL * SIZE / max(max(xs) - min(xs), max(ys) - min(ys))
    cx, cy = (max(xs) + min(xs)) / 2, (max(ys) + min(ys)) / 2
    return (f"translate({SIZE / 2:.1f} {SIZE / 2:.1f}) scale({scale:.4f}) "
            f"translate({-cx:.1f} {-cy:.1f}) rotate({TILT})")


def svg(mark, background=None):
    body, extent = mark
    bg = ""
    if background:
        bg = (
            '<defs><linearGradient id="bg" x1="0" y1="0" x2="1" y2="1">'
            f'<stop offset="0" stop-color="{OLIVE_LIGHT}"/><stop offset="1" stop-color="{OLIVE_DEEP}"/>'
            '</linearGradient></defs>\n  <rect width="1024" height="1024" fill="url(#bg)"/>\n  '
        )
    return (f'<svg xmlns="http://www.w3.org/2000/svg" width="{SIZE}" height="{SIZE}" viewBox="0 0 {SIZE} {SIZE}">\n  '
            f'{bg}<g transform="{placement(extent)}">\n  {body}\n  </g>\n</svg>\n')


def main():
    out = Path(__file__).resolve().parents[2] / "design" / "brand"
    out.mkdir(parents=True, exist_ok=True)
    (out / "logo-mark.svg").write_text(svg(mark_elements(OLIVE, OLIVE_FRUIT_ON_LIGHT)))
    (out / "logo-mark-white.svg").write_text(svg(mark_elements(CREAM, OLIVE_FRUIT_ON_DARK)))
    (out / "logo-mark-tinted.svg").write_text(svg(mark_elements("#FFFFFF", "#BDBDBD")))
    (out / "app-icon.svg").write_text(svg(mark_elements(CREAM, OLIVE_FRUIT_ON_DARK), background=True))
    print(f"Wrote logo files to {out}")


if __name__ == "__main__":
    main()
