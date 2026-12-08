#!/usr/bin/env python3
"""Rebuild 寒蝉端黑宋Pro JP as Leximory's Japanese serif without its mis-tagged feature.

Usage: python3 scripts/bundle-chill-jp.py /path/to/ChillDuanHeiSongProJP_Regular.otf
Requires fontTools.

Upstream 1.500 files its "access all alternates" lookups under the GSUB tag
`mark`. Core Text and HarfBuzz treat `mark` as required, so every renderer
applies them: full-width （） become half-width, ASCII letters, digits and
brackets become full-width, and about 700 kanji take JIS78/83/90 or NLC
variant forms. Core Text ignores requests to turn `mark` off, so the feature
is removed from the font. Its lookups stay in place, unreferenced.

SIL OFL 1.1 reserves "DuanHei" and "Source", so the modified font ships under
the family name "Leximory Song JP" (PostScript LeximorySongJP-Regular).
"""
import argparse
import hashlib
from pathlib import Path

from fontTools.ttLib import TTFont

DIGEST = "29629e5b00a3ef72673eccffcadd6f726105616c1cae326e0c27f6c82081f725"
FAMILY, STYLE, POSTSCRIPT = "Leximory Song JP", "Regular", "LeximorySongJP-Regular"

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("source", type=Path, help="upstream ChillDuanHeiSongProJP_Regular.otf")
parser.add_argument("--output", type=Path,
                    default=Path(__file__).resolve().parents[1] / f"App/Resources/Fonts/{POSTSCRIPT}.otf")
args = parser.parse_args()

if hashlib.sha256(args.source.read_bytes()).hexdigest() != DIGEST:
    parser.error(f"Unexpected upstream {args.source.name}. Review the font and update the pinned digest before bundling.")

font = TTFont(args.source)

# Drop every `mark` feature record from GSUB and renumber the language systems.
gsub = font["GSUB"].table
records = gsub.FeatureList.FeatureRecord
kept = [index for index, record in enumerate(records) if record.FeatureTag != "mark"]
if len(kept) == len(records):
    parser.error("GSUB has no `mark` feature; upstream may have fixed it. Bundle the original instead.")
renumber = {old: new for new, old in enumerate(kept)}
gsub.FeatureList.FeatureRecord = [records[index] for index in kept]
gsub.FeatureList.FeatureCount = len(kept)
for script in gsub.ScriptList.ScriptRecord:
    systems = [script.Script.DefaultLangSys] if script.Script.DefaultLangSys else []
    systems += [record.LangSys for record in script.Script.LangSysRecord]
    for system in systems:
        system.FeatureIndex = [renumber[index] for index in system.FeatureIndex if index in renumber]
        system.FeatureCount = len(system.FeatureIndex)
        if system.ReqFeatureIndex != 0xFFFF:
            system.ReqFeatureIndex = renumber.get(system.ReqFeatureIndex, 0xFFFF)

# Rename every naming record that carries a Reserved Font Name; keep the copyright notices.
names = font["name"]
names.names = [record for record in names.names if record.nameID not in (1, 2, 3, 4, 6, 10, 16, 17)]
for platform in ((3, 1, 0x409), (1, 0, 0)):
    names.setName(FAMILY, 1, *platform)
    names.setName(STYLE, 2, *platform)
    names.setName(f"1.500;LEXI;{POSTSCRIPT}", 3, *platform)
    names.setName(f"{FAMILY} {STYLE}", 4, *platform)
    names.setName(POSTSCRIPT, 6, *platform)
names.setName(
    "Modified from 寒蝉端黑宋Pro JP 1.500 by ChillType (based on Adobe Source Han Serif): removes the "
    "mis-tagged GSUB mark feature; renamed under SIL OFL 1.1 Reserved Font Name terms.",
    10, 3, 1, 0x409,
)

cff = font["CFF "].cff
cff.fontNames = [POSTSCRIPT]
top = cff.topDictIndex[0]
top.FullName = f"{FAMILY} {STYLE}"
top.FamilyName = FAMILY
for fd in getattr(top, "FDArray", []):
    fd.FontName = POSTSCRIPT

font.save(args.output)
print(f"Wrote {args.output} ({args.output.stat().st_size / 1_048_576:.1f} MB)")
