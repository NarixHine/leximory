#!/usr/bin/env python3
"""Subset 柳皓升方润黑体 into Leximory's interface CJK face.

Usage: python3 scripts/bundle-fangrun.py /path/to/HowsenLiuFangrun-Static-TTF/
Requires fontTools and cffsubr. Upstream: HowsenLiuFangrun-Static-TTF.zip from
https://github.com/HowsenLiu/HowsenLiuFangrun/releases (specimen:
https://howsenliufangrun.pages.dev). SIL OFL 1.1 with Reserved Font Names, so
the modified (subset) fonts ship under the family name "Leximory Hei".

Keeps Latin, punctuation, CJK symbols, kana and the CJK Unified Ideographs
block; drops Hangul and rare extensions. Outlines are converted to subroutinized
CFF, which halves the size of the rounded TrueType outlines.
"""
import argparse
import hashlib
from pathlib import Path

import cffsubr
from fontTools import subset
from fontTools.fontBuilder import FontBuilder
from fontTools.pens.qu2cuPen import Qu2CuPen
from fontTools.pens.t2CharStringPen import T2CharStringPen
from fontTools.ttLib import TTFont

WEIGHTS = {
    # Pairs with Urbanist Regular and SemiBold. CJK reads heavier than Latin at
    # the same nominal weight, so SemiBold Latin meets Medium Han.
    "Regular": "a20d031d10af4e2e13e69e902b308cc347d75620c9881a55a984663b4408538a",
    "Medium": "cd2f1ed2ac4e3ee24ce0a3ee9856d394ad67e9622ab02d51fa86824576d8b9b8",
}
UNICODES = (
    "U+0020-024F,U+0300-036F,U+0370-03FF,U+2000-206F,U+20A0-20CF,U+2100-218F,"
    "U+2190-21FF,U+2460-24FF,U+25A0-25FF,U+2600-26FF,U+3000-303F,U+3040-30FF,"
    "U+31F0-31FF,U+3200-32FF,U+3300-33FF,U+4E00-9FFF,U+F900-FAFF,U+FE30-FE4F,U+FF00-FFEF"
)

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("source", type=Path, help="directory holding HowsenLiuFangrun-{Regular,Medium}.ttf")
parser.add_argument("--output", type=Path, default=Path(__file__).resolve().parents[1] / "App/Resources/Fonts")
args = parser.parse_args()

for weight, digest in WEIGHTS.items():
    source = args.source / f"HowsenLiuFangrun-{weight}.ttf"
    if hashlib.sha256(source.read_bytes()).hexdigest() != digest:
        parser.error(f"Unexpected upstream {source.name}. Review the font and update the pinned digest before bundling.")

    options = subset.Options()
    options.layout_features = ["*"]
    options.name_IDs = ["*"]
    options.name_languages = ["*"]
    options.hinting = False
    options.notdef_outline = True
    font = TTFont(source)
    subsetter = subset.Subsetter(options)
    subsetter.populate(unicodes=subset.parse_unicodes(UNICODES))
    subsetter.subset(font)

    glyphs = font.getGlyphSet()
    charstrings = {}
    for name in font.getGlyphOrder():
        pen = T2CharStringPen(font["hmtx"][name][0], glyphs)
        glyphs[name].draw(Qu2CuPen(pen, max_err=1.0, all_cubic=True))
        charstrings[name] = pen.getCharString()
    for table in ("glyf", "loca", "fpgm", "prep", "cvt ", "gasp"):
        if table in font:
            del font[table]

    family, postscript = "Leximory Hei", f"LeximoryHei-{weight}"
    names = font["name"]
    keep = [record for record in names.names if record.nameID not in (1, 2, 3, 4, 6, 16, 17)]
    names.names = keep
    names.setName(family, 1, 3, 1, 0x409)
    names.setName(weight, 2, 3, 1, 0x409)
    names.setName(f"1.000;LEXI;{postscript}", 3, 3, 1, 0x409)
    names.setName(f"{family} {weight}", 4, 3, 1, 0x409)
    names.setName(postscript, 6, 3, 1, 0x409)
    names.setName(family, 16, 3, 1, 0x409)
    names.setName(weight, 17, 3, 1, 0x409)
    names.setName(
        "Subset of 柳皓升方润黑体 HowsenLiu Fangrun by Howsen Liu, renamed under SIL OFL 1.1 Reserved Font Name terms.",
        10, 3, 1, 0x409,
    )

    builder = FontBuilder(font=font)
    builder.isTTF = False
    builder.setupCFF(postscript, {"FullName": f"{family} {weight}", "FamilyName": family, "Weight": weight}, charstrings, {})
    font["maxp"].tableVersion = 0x00005000
    font.sfntVersion = "OTTO"
    cffsubr.subroutinize(font)
    output = args.output / f"{postscript}.otf"
    font.save(output)
    print(output, output.stat().st_size)
