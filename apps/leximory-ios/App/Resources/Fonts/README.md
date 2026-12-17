# Bundled typography

[DESIGN.md](../../../DESIGN.md) defines the interface, display and prose families. This table maps them to files.

| Role | Native faces | Source |
| --- | --- | --- |
| Interface, Latin | Urbanist Regular and SemiBold | [Urbanist upstream](https://github.com/coreyhu/Urbanist/tree/main/fonts/ttf) |
| Interface, Chinese and Japanese | Leximory Hei Regular and Medium (方润黑体 subset) | [方润黑体](https://howsenliufangrun.pages.dev/#specimen), SIL OFL 1.1; built by `scripts/bundle-fangrun.py` |
| Display and prose, Latin | EB Garamond (variable, wght 400–800) and Italic, with OpenType small caps | Google Fonts `ofl/ebgaramond` |
| Display, Chinese | 欣意吉祥宋 | User-supplied `jixiangsong.ttf`; accompanying notice preserved |
| Prose and Chinese fallback | ChillDuanHeiSongPro Regular and Bold | User-supplied OTF, SIL OFL 1.1 |
| Japanese display, prose and ruby | Leximory Song JP Regular (寒蝉端黑宋Pro JP, fixed) | User-supplied OTF, SIL OFL 1.1; built by `scripts/bundle-chill-jp.py` |
| Interface, Japanese UI | Leximory Rounded JP Regular and Medium (M PLUS Rounded 1c subset) | Google Fonts `ofl/mplusrounded1c`, SIL OFL 1.1; built by `scripts/bundle-japanese-fonts.py` |
| Display, Japanese | Leximory Display JP (Corporate Mincho ver3 subset) | logotype.jp, SIL OFL 1.1; built by `scripts/bundle-japanese-fonts.py` |
| Bold Japanese serif | Leximory Serif JP Bold (Noto Serif JP, static wght 700 subset) | Google Fonts `ofl/notoserifjp`, SIL OFL 1.1; built by `scripts/bundle-japanese-fonts.py` |
| Annotation prose | Libre Baskerville Regular and Italic | Google Fonts `ofl/librebaskerville` |
| IPA and code | Source Code Pro Medium | Google Fonts `ofl/sourcecodepro` |
| Text cover emoji | Noto Emoji regular outlines, renamed | Google Fonts `ofl/notoemoji`, SIL OFL 1.1 |

Each Latin face cascades only to a CJK face of the same kind: Urbanist to Leximory Hei, Garamond to 吉祥宋 or 寒蝉端黑宋. 吉祥宋 is scaled to 120% through its descriptor matrix so Han meets Garamond's capitals; Japanese display text skips it because it has no kana. Garamond weights come from the variation axis: 600 for prose bold and 440 for prose on light paper, matching EPUB print ink.

Leximory Hei is a renamed subset of 方润黑体, as its Reserved Font Name requires. `scripts/bundle-fangrun.py` verifies the upstream SHA-256, keeps Latin, punctuation, CJK symbols, kana, the CJK Unified Ideographs block and full-width forms, converts the outlines to subroutinized CFF and renames the family. This reduces each weight from about 40 MB to about 10 MB. Run it with fontTools and cffsubr installed. Its license is `OFL-LeximoryHei.txt`.

Leximory Song JP is 寒蝉端黑宋Pro JP 1.500 with one fix. Upstream files its "access all alternates" lookups under the GSUB tag `mark`, which Core Text always applies and cannot turn off: full-width （） rendered half-width, ASCII letters, digits and brackets rendered full-width, and about 700 kanji took JIS78/83/90 variant forms. `scripts/bundle-chill-jp.py` verifies the upstream SHA-256, removes that feature and renames the font, since 'DuanHei' and 'Source' are Reserved Font Names. The license is `OFL-ChillDuanHeiSongPro.txt`.

Embedded copyright notices and licenses accompany every file. Native tests verify registration, cascades and the removed faces. SF Symbols, inline emoji and system text-selection controls retain their platform rendering. Dynamic Type scales the app's typography. Reader font changes do not alter canonical UTF-16 text or selection ranges.

Text covers explicitly use `LeximoryNotoEmoji.ttf`, the monochrome Noto Emoji outlines the web loads through `next/font/google` as `EMOJI`. The emoji renders in the web's `text-default-400` family, with the hue nudged toward each cover's identity-derived paper so a collection stays chromatic while every cover varies subtly. The bundling script verifies the upstream Google Fonts SHA-256 and renames the family, so covers work offline and cannot depend on downloaded fonts. The full OFL accompanies the font.

The bundler maps both text and emoji variation selectors to the same monochrome outlines. Upstream declares only the text selector. Without the emoji mapping, Core Text substitutes Apple Color Emoji for sequences such as `☀️`, even when the font explicitly requests Leximory's artwork. The native glyph test and `scripts/check-emoji-choices.swift` verify the resulting asset.

The Japanese faces follow the interface language. A Japanese interface cascades Urbanist to Leximory Rounded JP and then to Hiragino Maru Gothic, never to Leximory Hei, whose Han forms are mainland Chinese. Its display copy cascades EB Garamond to Leximory Display JP and then to Hiragino Mincho, never to 欣意吉祥宋. Japanese content titles use Leximory Display JP in every interface language. Bold Japanese prose and annotations use Leximory Serif JP Bold instead of synthesizing bold from Leximory Song JP. `scripts/bundle-japanese-fonts.py` verifies each upstream SHA-256, subsets to Latin, punctuation, kana, full-width forms and the JIS X 0208 repertoire (with Windows-31J extensions), keeps the shaping, vertical and ruby features, and renames each family. Corporate Mincho carries Adobe's Reserved Font Name "Source", so it must not ship under a name containing it. The widgets do not bundle these faces, so they keep the Chinese cascade. The licenses are `OFL-LeximoryRoundedJP.txt`, `OFL-LeximoryDisplayJP.txt` and `OFL-LeximorySerifJP.txt`.
