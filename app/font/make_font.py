"""Builds MultitaskTmuxMark.ttf: Claude's mascot as three characters side by side (U+10CA40 .. U+10CA42), for the tab titles and
the boards bar. A terminal takes a character its own font lacks from any installed font
(macOS does this for the private characters of plane 16, not for U+E000 .. U+F8FF). Needs fontTools: python3 make_font.py"""
import os
from fontTools.fontBuilder import FontBuilder
from fontTools.pens.ttGlyphPen import TTGlyphPen

ROWS = ["..############..", "..############..", "..##.######.##..", "..##.######.##..", "################",
        "################", "..############..", "..############..", "...#.#....#.#...", "...#.#....#.#..."]
CELL = 618                      # width of a character of SF Mono, in 1/1000 em (Menlo: 602)
PX, PY, BOTTOM = 3 * CELL / 16, 112, -205
OVER = 12                       # the pieces overlap a little: no hairline between two characters


def piece(n):
    pen, left, right = TTGlyphPen(None), n * CELL - (OVER if n else 0), (n + 1) * CELL + (OVER if n < 2 else 0)
    for r, row in enumerate(ROWS):
        c = 0
        while c < 16:
            if row[c] != "#":
                c += 1
                continue
            e = c
            while e < 16 and row[e] == "#":
                e += 1
            a, b = max(c * PX, left) - n * CELL, min(e * PX, right) - n * CELL
            if b > a:
                top = BOTTOM + (10 - r) * PY
                low = top - PY - (4 if r < 9 else 0)
                pts = [(a, low), (a, top), (b, top), (b, low)]
                pen.moveTo(tuple(map(round, pts[0])))
                for p in pts[1:]:
                    pen.lineTo(tuple(map(round, p)))
                pen.closePath()
            c = e
    return pen.glyph()


names = [".notdef", "mark1", "mark2", "mark3"]
fb = FontBuilder(1000, isTTF=True)
fb.setupGlyphOrder(names)
fb.setupCharacterMap({0x10CA40: "mark1", 0x10CA41: "mark2", 0x10CA42: "mark3"})
glyphs = {".notdef": TTGlyphPen(None).glyph(), **{f"mark{i + 1}": piece(i) for i in range(3)}}
fb.setupGlyf(glyphs)
fb.setupHorizontalMetrics({n: (CELL, glyphs[n].xMin if n != ".notdef" else 0) for n in names})
fb.setupHorizontalHeader(ascent=950, descent=-240)
fb.setupNameTable({"familyName": "MultitaskTmux Mark", "styleName": "Regular", "uniqueFontIdentifier": "MultitaskTmuxMark 1",
                   "fullName": "MultitaskTmux Mark", "version": "Version 1.000", "psName": "MultitaskTmuxMark-Regular"})   # without a psName macOS ignores it
fb.setupOS2(sTypoAscender=950, sTypoDescender=-240, usWinAscent=950, usWinDescent=240, ulCodePageRange1=1)
fb.setupPost(isFixedPitch=1)
fb.save(os.path.join(os.path.dirname(os.path.abspath(__file__)), "MultitaskTmuxMark.ttf"))
