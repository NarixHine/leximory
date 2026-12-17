#!/usr/bin/env python3
"""Build the Japanese interface, display and bold serif faces (docs/native-ios/i18n-plan.md, 3.6).

Usage: python3 scripts/bundle-japanese-fonts.py SOURCE_DIR
Requires fontTools.

SOURCE_DIR holds the pinned upstream files:
  MPLUSRounded1c-Regular.ttf, MPLUSRounded1c-Medium.ttf
      github.com/google/fonts/raw/main/ofl/mplusrounded1c/
  Corporate-Mincho-ver3.otf
      from logotype.jp/wp-content/uploads/2022/10/Corporate-Mincho-ver3.zip
      (zip SHA-256 3cf0fbf3fb072e53e51b10a4264adc99c2ad2640a64d1ef3c88a0cb8df7b0b8a)
  NotoSerifJP[wght].ttf
      github.com/google/fonts/raw/main/ofl/notoserifjp/

Every face is subset to Latin, punctuation, kana, full-width forms and the JIS X 0208 repertoire (with Windows-31J extensions),
keeping the shaping, spacing, vertical and ruby features (see FEATURES), then renamed: Corporate Mincho carries Adobe's
Reserved Font Name "Source", and renaming the others keeps the modified subsets distinct from upstream.
Rare kanji outside the subset fall back to Hiragino, never to Leximory Hei, whose forms are mainland Chinese.
"""
import argparse
import hashlib
from pathlib import Path

from fontTools import subset
from fontTools.ttLib import TTFont
from fontTools.varLib import instancer

SOURCES = {
    "MPLUSRounded1c-Regular.ttf": "fd003ca21668b7f1ab5665accd1a785587b75e18b8edff65c663fa6facefd882",
    "MPLUSRounded1c-Medium.ttf": "8c4bf1b2b3ec7eb1956b0603197a95dafa5981e4b17053f7948d149ecc37972d",
    "Corporate-Mincho-ver3.otf": None,  # verified through its zip; see the module docstring
    "NotoSerifJP[wght].ttf": "2fd527ba12b6a44ec30d796d633360da0aeba6c5d4af1304ce12bb4dc15a7dfc",
}
CORPORATE_MINCHO_OTF = "2ed685b90b06d2a4cdd81523bcdbf7d76f2c7eb784acc4da10b83f65b0dcded8"  # the .otf inside the pinned zip

# (source, family, style, PostScript name, extension, note)
OUTPUTS = [
    ("MPLUSRounded1c-Regular.ttf", "Leximory Rounded JP", "Regular", "LeximoryRoundedJP-Regular", "ttf",
     "Subset of M PLUS Rounded 1c 1.060 by the Rounded M+ Project Authors"),
    ("MPLUSRounded1c-Medium.ttf", "Leximory Rounded JP", "Medium", "LeximoryRoundedJP-Medium", "ttf",
     "Subset of M PLUS Rounded 1c 1.060 by the Rounded M+ Project Authors"),
    ("Corporate-Mincho-ver3.otf", "Leximory Display JP", "Regular", "LeximoryDisplayJP-Regular", "otf",
     "Subset of Corporate Mincho ver3 by LOGOTYPE.JP (based on Adobe Source Han Serif)"),
    ("NotoSerifJP[wght].ttf", "Leximory Serif JP", "Bold", "LeximorySerifJP-Bold", "ttf",
     "Static Bold (wght 700) subset of Noto Serif JP 2.003 by Adobe"),
]


# Shaping, spacing, vertical writing and ruby. Variant-form features (jp78, jp83, jp90, nlck, aalt…)
# would keep thousands of alternate kanji that Leximory never requests.
FEATURES = ["ccmp", "locl", "liga", "calt", "kern", "vkrn", "palt", "vpal", "halt", "vhal", "vert", "vrt2",
            "vkna", "ruby", "fwid", "hwid", "pwid", "frac", "sups", "subs"]


def repertoire() -> str:
    characters = {chr(code) for code in range(0x20, 0x7F)}
    ranges = [(0xA0, 0x17F), (0x2000, 0x206F), (0x2100, 0x21FF), (0x2460, 0x24FF), (0x2500, 0x25FF),
              (0x2600, 0x26FF), (0x3000, 0x30FF), (0x31F0, 0x31FF), (0x3200, 0x33FF), (0xFF00, 0xFFEF)]
    for start, end in ranges:
        characters.update(chr(code) for code in range(start, end + 1))
    # Every two-byte Windows-31J code: JIS X 0208 (all 6,355 level-1 and level-2 kanji) with the NEC
    # and IBM extensions that Japanese text commonly uses (髙, 﨑, ①…).
    for lead in [*range(0x81, 0xA0), *range(0xE0, 0xFD)]:
        for trail in [*range(0x40, 0x7F), *range(0x80, 0xFD)]:
            try:
                characters.update(bytes([lead, trail]).decode("cp932"))
            except UnicodeDecodeError:
                pass
    return "".join(sorted(characters))


def rename(font: TTFont, family: str, style: str, postscript: str, note: str) -> None:
    names = font["name"]
    version = names.getDebugName(5) or "Version 1.000"
    names.names = [record for record in names.names if record.nameID not in (1, 2, 3, 4, 6, 10, 16, 17, 21, 22, 25)]
    typographic = style not in ("Regular", "Bold")
    for platform in ((3, 1, 0x409), (1, 0, 0)):
        names.setName(family if not typographic else f"{family} {style}", 1, *platform)
        names.setName(style if not typographic else "Regular", 2, *platform)
        names.setName(f"{version};LEXI;{postscript}", 3, *platform)
        names.setName(f"{family} {style}", 4, *platform)
        names.setName(postscript, 6, *platform)
        if typographic:
            names.setName(family, 16, *platform)
            names.setName(style, 17, *platform)
    names.setName(f"{note}; renamed under SIL OFL 1.1.", 10, 3, 1, 0x409)
    if "CFF " in font:
        cff = font["CFF "].cff
        cff.fontNames = [postscript]
        top = cff.topDictIndex[0]
        top.FullName = f"{family} {style}"
        top.FamilyName = family
        for fd in getattr(top, "FDArray", []):
            fd.FontName = postscript
    if style == "Bold":
        font["OS/2"].usWeightClass = 700
        font["OS/2"].fsSelection = (font["OS/2"].fsSelection & ~0b1000001) | 0b100000
        font["head"].macStyle |= 1


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("source", type=Path, help="directory holding the upstream files")
    parser.add_argument("--output", type=Path, default=Path(__file__).resolve().parents[1] / "App/Resources/Fonts")
    args = parser.parse_args()

    for name, digest in SOURCES.items():
        path = args.source / name
        if not path.exists():
            parser.error(f"Missing {path}")
        actual = hashlib.sha256(path.read_bytes()).hexdigest()
        expected = digest or CORPORATE_MINCHO_OTF
        if actual != expected:
            parser.error(f"Unexpected upstream {name} ({actual}). Review the font and update the pinned digest.")

    text = repertoire()
    for source, family, style, postscript, extension, note in OUTPUTS:
        font = TTFont(args.source / source)
        if "fvar" in font:
            font = instancer.instantiateVariableFont(font, {"wght": 700}, updateFontNames=False)
        options = subset.Options()
        options.layout_features = FEATURES
        options.name_IDs = ["*"]
        options.name_languages = ["*"]
        options.notdef_outline = True
        options.glyph_names = False
        options.hinting = False
        subsetter = subset.Subsetter(options)
        subsetter.populate(text=text)
        subsetter.subset(font)
        rename(font, family, style, postscript, note)
        output = args.output / f"{postscript}.{extension}"
        font.save(output)
        print(f"Wrote {output.name} ({output.stat().st_size / 1_048_576:.1f} MB, {len(font.getGlyphOrder())} glyphs)")


if __name__ == "__main__":
    main()
