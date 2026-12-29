"""Builds MultitaskTmuxCodex.ttf: the OpenAI logo (openai.svg, from simple-icons; a trademark of its owner, it only names what a tab runs) as three
characters side by side (U+10CA90 .. U+10CA92), the mark of a Codex tab, and MultitaskTmuxSpin.ttf: the same turned by 15, 30 and 45 degrees
(U+10CA93 .. U+10CA9B), for a Codex at work (its six arms are alike: 60 degrees is where it began). Made like make_font.py; needs fontTools and shapely."""
import math
import os
import re
from fontTools.fontBuilder import FontBuilder
from fontTools.pens.recordingPen import RecordingPen
from fontTools.pens.ttGlyphPen import TTGlyphPen
from fontTools.svgLib.path import parse_path
from shapely.geometry import Polygon, box
from shapely.geometry.polygon import orient

HERE = os.path.dirname(os.path.abspath(__file__))
CELL, OVER = 618, 12            # as in make_font.py
SIZE, MIDDLE = 1160, 355        # height of the logo (nearly the whole line), and the middle of the line


def outlines(turn):             # turn: degrees, clockwise; the closed curves of the logo as polygons, in font units
    pen, out = RecordingPen(), []
    with open(os.path.join(HERE, "openai.svg")) as f:
        parse_path(re.search(r'\sd="([^"]+)"', f.read()).group(1), pen)
    for op, pts in pen.value:
        if op == "moveTo":
            out.append([pts[0]])
        elif op == "lineTo":
            out[-1].append(pts[0])
        elif op == "curveTo":
            a, (b, c, d) = out[-1][-1], pts
            for t in (i / 8 for i in range(1, 9)):
                out[-1].append(tuple((1-t)**3*p + 3*(1-t)**2*t*q + 3*(1-t)*t*t*r + t**3*s for p, q, r, s in zip(a, b, c, d)))
    c, s = math.cos(math.radians(turn)) * SIZE / 24, math.sin(math.radians(turn)) * SIZE / 24
    return [[(1.5 * CELL + (x - 12) * c - (y - 12) * s, MIDDLE - (x - 12) * s - (y - 12) * c) for x, y in o] for o in out]


def logo(turn):
    shape = Polygon()
    for o in sorted(map(Polygon, outlines(turn)), key=lambda p: -p.area):      # the biggest is the shape, the others are holes in it
        shape = shape.symmetric_difference(o)
    return shape


def piece(shape, n):                 # what one character shows of it
    strip = box(n * CELL - (OVER if n else 0), -999, (n + 1) * CELL + (OVER if n < 2 else 0), 1999)
    pen, part = TTGlyphPen(None), shape.intersection(strip)
    for p in getattr(part, "geoms", [part]):
        p = orient(p, -1)
        for ring in (p.exterior, *p.interiors):
            pts = [(round(x - n * CELL), round(y)) for x, y in ring.coords[:-1]]
            pen.moveTo(pts[0])
            for q in pts[1:]:
                pen.lineTo(q)
            pen.closePath()
    return pen.glyph()


def build(name, first, turns):
    glyphs = {".notdef": TTGlyphPen(None).glyph()}
    for t in turns:
        shape = logo(t)
        glyphs.update({f"logo{t}_{i}": piece(shape, i) for i in range(3)})
    names = list(glyphs)
    fb = FontBuilder(1000, isTTF=True)
    fb.setupGlyphOrder(names)
    fb.setupCharacterMap({first + i: n for i, n in enumerate(names[1:])})
    fb.setupGlyf(glyphs)
    fb.setupHorizontalMetrics({n: (CELL, glyphs[n].xMin if n != ".notdef" else 0) for n in names})
    fb.setupHorizontalHeader(ascent=950, descent=-240)
    fb.setupNameTable({"familyName": f"MultitaskTmux {name}", "styleName": "Regular", "uniqueFontIdentifier": f"MultitaskTmux{name} 1",
                       "fullName": f"MultitaskTmux {name}", "version": "Version 1.000", "psName": f"MultitaskTmux{name}-Regular"})
    fb.setupOS2(sTypoAscender=950, sTypoDescender=-240, usWinAscent=950, usWinDescent=240, ulCodePageRange1=1)
    fb.setupPost(isFixedPitch=1)
    fb.save(os.path.join(HERE, f"MultitaskTmux{name}.ttf"))


build("Codex", 0x10CA90, [0])
build("Spin", 0x10CA93, [15, 30, 45])
