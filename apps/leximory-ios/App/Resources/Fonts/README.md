# Bundled typography

[DESIGN.md](../../../DESIGN.md) defines the interface, display and prose families. This table maps them to files.

| Role | Native faces | Source |
| --- | --- | --- |
| Interface, Latin | Urbanist Regular and SemiBold | [Urbanist upstream](https://github.com/coreyhu/Urbanist/tree/main/fonts/ttf) |
| Interface, Chinese and Japanese | Leximory Hei Regular and Medium (方润黑体 subset) | [方润黑体](https://howsenliufangrun.pages.dev/#specimen), SIL OFL 1.1; built by `scripts/bundle-fangrun.py` |
| Display and prose, Latin | EB Garamond (variable, wght 400–800) and Italic, with OpenType small caps | Google Fonts `ofl/ebgaramond` |
| Display, Chinese | 欣意吉祥宋 | User-supplied `jixiangsong.ttf`; accompanying notice preserved |
| Prose and Chinese fallback | ChillDuanHeiSongPro Regular and Bold | User-supplied OTF, SIL OFL 1.1 |
| Japanese display, prose and ruby | ChillDuanHeiSongProJP Regular | User-supplied OTF, SIL OFL 1.1 |
| Annotation prose | Libre Baskerville Regular and Italic | Google Fonts `ofl/librebaskerville` |
| IPA and code | Source Code Pro Medium | Google Fonts `ofl/sourcecodepro` |
| Text cover emoji | Noto Emoji regular outlines, renamed | Google Fonts `ofl/notoemoji`, SIL OFL 1.1 |

Each Latin face cascades only to a CJK face of the same kind: Urbanist to Leximory Hei, Garamond to 吉祥宋 or 寒蝉端黑宋. 吉祥宋 is scaled to 120% through its descriptor matrix so Han meets Garamond's capitals; Japanese display text skips it because it has no kana. Garamond weights come from the variation axis: 600 for prose bold and 440 for prose on light paper, matching EPUB print ink.

Leximory Hei is a renamed subset of 方润黑体, as its Reserved Font Name requires. `scripts/bundle-fangrun.py` verifies the upstream SHA-256, keeps Latin, punctuation, CJK symbols, kana, the CJK Unified Ideographs block and full-width forms, converts the outlines to subroutinized CFF and renames the family. This reduces each weight from about 40 MB to about 10 MB. Run it with fontTools and cffsubr installed. Its license is `OFL-LeximoryHei.txt`.

Embedded copyright notices and licenses accompany every file. Native tests verify registration, cascades and the removed faces. SF Symbols, inline emoji and system text-selection controls retain their platform rendering. Dynamic Type scales the app's typography. Reader font changes do not alter canonical UTF-16 text or selection ranges.

Text covers explicitly use `LeximoryNotoEmoji.ttf`, the monochrome Noto Emoji outlines the web loads through `next/font/google` as `EMOJI`. The emoji renders in the web's `text-default-400` family, with the hue nudged toward each cover's identity-derived paper so a collection stays chromatic while every cover varies subtly. The bundling script verifies the upstream Google Fonts SHA-256 and renames the family, so covers work offline and cannot depend on downloaded fonts. The full OFL accompanies the font.

The bundler maps both text and emoji variation selectors to the same monochrome outlines. Upstream declares only the text selector. Without the emoji mapping, Core Text substitutes Apple Color Emoji for sequences such as `☀️`, even when the font explicitly requests Leximory's artwork. The native glyph test and `scripts/check-emoji-choices.swift` verify the resulting asset.
