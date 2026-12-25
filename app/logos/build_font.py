#!/usr/bin/env python3
"""Draws "MX Tmux Logos.ttf" from the SVG logos next to it: each logo is two characters (left half, right half) so that it
fills two terminal cells and reads as a logo in a one-line title bar. Only needed when a logo changes:
    uv run --with fonttools --with skia-pathops app/logos/build_font.py
Sources: simple-icons (Claude, Gemini, Perplexity), lobehub icons (Codex, Mistral, DeepSeek, Ollama, Grok), typesafe.ai (Jev). The logos are trademarks of their owners and only
name the program a tab runs."""
import pathlib
import re

import pathops
from fontTools.fontBuilder import FontBuilder
from fontTools.pens.cu2quPen import Cu2QuPen
from fontTools.pens.transformPen import TransformPen
from fontTools.pens.ttGlyphPen import TTGlyphPen
from fontTools.svgLib.path import parse_path

D = pathlib.Path(__file__).parent
# Two characters per logo; mt.zsh uses the same ones. macOS never takes private-use characters from an installed font, so these are
# rare symbols (Unicode "large type pieces") that no font of macOS draws. weight: extra line width in SVG units (24 = the logo)
LOGOS = {"claude": (0x1CE1A, 0), "codex": (0x1CE1C, 0), "gemini": (0x1CE1E, 0), "perplexity": (0x1CE20, .7),
         "mistral": (0x1CE22, 0), "deepseek": (0x1CE24, 0), "ollama": (0x1CE26, .5), "jev": (0x1CE28, 0), "grok": (0x1CE2A, 0)}
EM, CELL = 2048, 1266                # SF Mono's cell: Terminal's default font; Menlo's differs by 2 %
SIZE, MIDDLE = 2440, 728             # height of a logo (a whole line: more would be cut off), and the middle of the line


def outline(name, weight):
    path = pathops.Path()
    s = SIZE / 24
    pen = TransformPen(path.getPen(), (s, 0, 0, -s, CELL - SIZE / 2, MIDDLE + SIZE / 2))
    for d in re.findall(r'<path[^>]*?\sd="([^"]+)"', (D / f"{name}.svg").read_text()):
        parse_path(d, pen)
    path.fillType = pathops.FillType.EVEN_ODD
    path.simplify()
    if weight:
        fat = pathops.Path(path)
        fat.stroke(weight * s, pathops.LineCap.BUTT_CAP, pathops.LineJoin.MITER_JOIN, 4)
        path = pathops.op(path, fat, pathops.PathOp.UNION)
    return path


def half(path, x0, x1):
    box = pathops.Path()
    p = box.getPen()
    p.moveTo((x0, -2000)), p.lineTo((x1, -2000)), p.lineTo((x1, 4000)), p.lineTo((x0, 4000)), p.closePath()
    cut = pathops.op(path, box, pathops.PathOp.INTERSECTION)
    out = TTGlyphPen(None)
    cut.draw(TransformPen(Cu2QuPen(out, 1.0, reverse_direction=False), (1, 0, 0, 1, -x0, 0)))
    return out.glyph()


glyphs, cmap = {".notdef": TTGlyphPen(None).glyph()}, {}
for name, (code, weight) in LOGOS.items():
    path = outline(name, weight)
    for i, side in enumerate(("left", "right")):
        glyphs[f"{name}.{side}"] = half(path, i * CELL, (i + 1) * CELL)
        cmap[code + i] = f"{name}.{side}"
fb = FontBuilder(EM, isTTF=True)
fb.setupGlyphOrder(list(glyphs))
fb.setupCharacterMap(cmap)
fb.setupGlyf(glyphs)
fb.setupHorizontalMetrics({g: (CELL, glyphs[g].xMin if hasattr(glyphs[g], "xMin") else 0) for g in glyphs})
fb.setupHorizontalHeader(ascent=1950, descent=-494)
fb.setupNameTable({"familyName": "MX Tmux Logos", "styleName": "Regular", "psName": "MXTmuxLogos-Regular",
                   "uniqueFontIdentifier": "MXTmuxLogos 1.3", "fullName": "MX Tmux Logos", "version": "Version 1.3"})
fb.setupOS2(sTypoAscender=1950, sTypoDescender=-494, usWinAscent=1950, usWinDescent=494)
fb.setupPost(isFixedPitch=1)
fb.save(D / "MXTmuxLogos.ttf")
print("built", D / "MXTmuxLogos.ttf")
