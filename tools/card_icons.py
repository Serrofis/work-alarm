"""Draws the icons of the live cards into one font, Fonts/CardIcons.ttf. Run with shapely and fonttools installed."""
from math import cos, pi, sin
from pathlib import Path

from fontTools.fontBuilder import FontBuilder
from fontTools.pens.ttGlyphPen import TTGlyphPen
from shapely.geometry import LineString, Point, Polygon, box
from shapely.geometry.polygon import orient
from shapely.ops import unary_union

W = 7


def line(*points, w=W): return LineString(points).buffer(w / 2, quad_segs=6)
def disc(x, y, r): return Point(x, y).buffer(r, quad_segs=12)
def ring(x, y, r, w=W): return disc(x, y, r + w / 2) - disc(x, y, r - w / 2)
def rect(x, y, w, h, r=0): return box(x + r, y + r, x + w - r, y + h - r).buffer(r, quad_segs=6) if r else box(x, y, x + w, y + h)
def frame(x, y, w, h, r, t=W): return rect(x, y, w, h, r) - rect(x + t, y + t, w - 2 * t, h - 2 * t, max(r - t, 1))
def join(*shapes): return unary_union(shapes)
def polar(x, y, r, degrees): return x + r * sin(degrees * pi / 180), y - r * cos(degrees * pi / 180)
def star(x, y, r):
    return Polygon([polar(x, y, r if n % 2 == 0 else r * .36, n * 45) for n in range(8)]).buffer(.8)


def work():
    bag = join(rect(12, 34, 76, 48, 9), frame(34, 18, 32, 26, 8)) - rect(12, 55, 30, 4) - rect(58, 55, 30, 4)
    return bag - (rect(42, 50, 16, 14, 3) - rect(46, 54, 8, 6, 1.5))


def event():
    page = join(frame(12, 18, 76, 68, 11), rect(12, 18, 76, 22, 8), line((32, 10), (32, 24)), line((68, 10), (68, 24)))
    return join(page, *[disc(x, y, 5) for y in (53, 70) for x in (29, 43, 57, 71)])


def heart():
    points = [(50 + 2.45 * 16 * sin(t) ** 3, 46 - 2.45 * (13 * cos(t) - 5 * cos(2 * t) - 2 * cos(3 * t) - cos(4 * t))) for t in [n * pi / 40 for n in range(80)]]
    return Polygon(points).buffer(0)


def moon():
    return join(disc(42, 54, 33) - disc(57, 42, 29), star(66, 28, 14), star(84, 54, 10), star(62, 58, 8))


def washer():
    clothes = [disc(*polar(50, 57, 9.5, n * 120), 5.2) for n in range(3)]
    return join(frame(14, 8, 72, 84, 11), rect(25, 19, 14, 6, 3), disc(72, 22, 4), ring(50, 57, 22, 6), *clothes)


def flame():
    def drop(w, h):
        return Polygon([(50 + s * w * sin(pi * (n / 30) ** 1.7), 90 - h + h * n / 30) for s, r in ((1, range(31)), (-1, range(30, -1, -1))) for n in r]).buffer(1)
    return drop(31, 80) - drop(14, 36)


def stopwatch():
    return join(ring(50, 57, 32), rect(41, 6, 18, 9, 3), line((50, 12), (50, 24)), line((78, 26), (83, 31)), line((50, 57), polar(50, 57, 19, 36)), disc(50, 57, 5.5))


def tasks():
    rows = [line((46, y), (88, y), w=8) for y in (22, 50, 78)]
    ticks = [line((12, y), (20, y + 8), (33, y - 9), w=7.5) for y in (22, 50)]
    return join(*rows, *ticks, ring(22, 78, 8.5, 5.5))


def cart():
    body = join(line((6, 18), (20, 18), (31, 62), (78, 62)), Polygon([(24, 32), (91, 32), (81, 55), (30, 55)]).buffer(2))
    return join(body, *[ring(x, 79, 6.5, 5) for x in (38, 72)])


# The same letters as in Shared/CardParts.swift. Every icon is one em wide and high.
ICONS = dict(w=work, e=event, h=heart, m=moon, l=washer, f=flame, s=stopwatch, t=tasks, c=cart)

glyphs = {".notdef": TTGlyphPen(None).glyph()}
for letter, draw in ICONS.items():
    pen, shape = TTGlyphPen(None), draw().simplify(.08)
    for part in getattr(shape, "geoms", [shape]):
        part = orient(part)   # Turning y round makes the outlines clockwise, as TrueType wants them.
        for edge in (part.exterior, *part.interiors):
            points = [(round(x * 10), round(1000 - y * 10)) for x, y in edge.coords[:-1]]
            pen.moveTo(points[0])
            for point in points[1:]: pen.lineTo(point)
            pen.closePath()
    glyphs[letter] = pen.glyph()
font = FontBuilder(1000)
font.setupGlyphOrder(list(glyphs))
font.setupCharacterMap({ord(letter): letter for letter in ICONS})
font.setupGlyf(glyphs)
font.setupHorizontalMetrics({name: (1000, getattr(font.font["glyf"][name], "xMin", 0)) for name in glyphs})
font.setupHorizontalHeader(ascent=1000, descent=0)
font.setupOS2(sTypoAscender=1000, sTypoDescender=0, sTypoLineGap=0, usWinAscent=1000, usWinDescent=0)
font.setupNameTable(dict(familyName="CardIcons", styleName="Regular", uniqueFontIdentifier="CardIcons", fullName="CardIcons", psName="CardIcons", version="1.0"))
font.setupPost()
font.save(Path(__file__).parent.parent / "Fonts" / "CardIcons.ttf")
