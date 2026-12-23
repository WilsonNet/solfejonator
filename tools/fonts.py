# /// script
# requires-python = ">=3.11"
# dependencies = ["fonttools"]
# ///
"""Fits the ♭ ♮ ♯ of Noto Music to Nunito Sans: capital height, standing on the baseline.

    uv run tools/fonts.py NotoMusic-Regular.ttf assets/fonts/NotoMusic-Accidentals.ttf
"""

import sys

from fontTools import subset
from fontTools.misc.transform import Transform
from fontTools.pens.boundsPen import BoundsPen
from fontTools.pens.transformPen import TransformPen
from fontTools.pens.ttGlyphPen import TTGlyphPen
from fontTools.ttLib import TTFont

CAP = 0.76  # a little over the capitals of Nunito
WIDE = 1.5  # thickens the stems, to stand next to a bold face

font = TTFont(sys.argv[1])
s = subset.Subsetter(subset.Options(layout_features=[], notdef_outline=True))
s.populate(unicodes=[0x266D, 0x266E, 0x266F])
s.subset(font)
glyphs = font.getGlyphSet()
em = font["head"].unitsPerEm
done = {}
for name in font.getBestCmap().values():
    box = BoundsPen(glyphs)
    glyphs[name].draw(box)
    x0, y0, x1, y1 = box.bounds
    k = CAP * em / (y1 - y0)
    side = 0.05 * em
    pen = TTGlyphPen(None)
    glyphs[name].draw(TransformPen(pen, Transform(k * WIDE, 0, 0, k, side - x0 * k * WIDE, -0.03 * em - y0 * k)))
    done[name] = (pen.glyph(), round((x1 - x0) * k * WIDE + 2 * side))
for name, (glyph, width) in done.items():
    font["glyf"][name] = glyph
    font["hmtx"][name] = (width, round(0.05 * em))
font.save(sys.argv[2])
