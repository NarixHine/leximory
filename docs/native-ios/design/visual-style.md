# Visual style

[Native design principles](../../../apps/leximory-ios/DESIGN.md)

## Appearance

Ordinary app UI uses Apple's semantic colors: system backgrounds, grouped backgrounds and rows, primary/secondary labels and separators. Keep neutral styling scoped to ordinary controls. Text selection handles, selection highlights and insertion cursors use native blue, including inside neutral sheets and browser chrome. Do not set a neutral tint at the app root; keep existing sage accents on membership selection and the wallpaper photo picker. Do not apply a blue tint at the app root, shared sheets, Bookmarks or 设定. This includes My Bookmarks, 设定, forms and sheets. Colors follow light/dark appearance and accessibility contrast. Reserve custom colors for reading themes, highlights, covers, membership artwork and Home cards. Preserve the original paper, shell, cover and border tokens for artwork and reading content. Apply native backgrounds explicitly to ordinary UI screens such as My Bookmarks and Account; never neutralize shared artwork tokens to change a settings screen.

Covers retain the web’s newspaper rules, artwork and identity-derived paper wash. Separate the warm and cool wash with hue while keeping their lightness close. Draw rules above the wash with clearly visible strokes in both appearances. Use the bundled monochrome Noto Emoji for cover artwork; prose keeps native emoji.

## Typography and layout

DESIGN.md defines three families and their scale. Each pairs Latin and CJK faces of the same kind.

| Family | Faces | Surfaces |
| --- | --- | --- |
| Interface | Urbanist + Leximory Hei (方润黑体 subset) | Rows, controls, 继续浏览 recents, topics, metadata, inline loading |
| Display | EB Garamond + 欣意吉祥宋 at 120%; 寒蝉端黑宋 JP for Japanese | Page and navigation titles, library/text titles on cards and reader headers, Home headings, slogans, the sole caption of a loading page |
| Prose | Garamond for Latin scripts; 寒蝉端黑宋 Regular/Bold for Chinese; 寒蝉端黑宋 JP for Japanese, with ruby | Articles, EPUBs, quoted passages, saved words, the learner's writing |
| Annotation | Libre Baskerville + 寒蝉端黑宋; Source Code Pro for IPA/code at 85% | Definitions, headwords, Shortcuts results, review word pills |
| Address | EB Garamond + 寒蝉端黑宋; 寒蝉端黑宋 JP when the string has kana | Address label, placeholder, input and autocomplete |

Content passes its library language, so Japanese titles never take 吉祥宋, and glyphs outside 吉祥宋's GB 2312 set fall back to 寒蝉端黑宋. The address bar keeps its serif: Han, CJK punctuation and full-width forms render at 85% of the 18 pt Garamond size, so mixed-script addresses keep one optical size. Address labels and committed input containing kana use the Japanese serif at 85% for both kanji and kana; autocomplete (17 pt) keeps kana at full size. Latin and emoji keep the requested size. Keep the address text at the same optical size and vertical position as an IME candidate goes from marked to committed, and verify this with the Japanese keyboard and mixed-script field tests. Use `.interfaceFont(.role)`, `.displayFont(.role, language:)` and `.proseFont(size, language:)` or their `LeximoryTypography` UIKit counterparts; never `.font(.custom…)` or system text fonts.

Use real prose italics. Scale with Dynamic Type; titles wrap and containers grow. Keep native label sizes, semantic colors, spacing and dialog structure.

Interface rows use 17 pt body text. Group headers use 15 pt semibold secondary text; footers use 13 pt secondary text. Keep these roles explicit so a container body font cannot override the hierarchy. Interface typography scales in the local Dynamic Type environment. Headings, including empty-state headings such as 选择文库, use primary color. Supporting descriptions, metadata, and library language labels use secondary color. Preserve authored bold prose and dictionary headwords.

`LeximoryLayout` owns measurements: 20 pt page inset and the 640 pt article and My Bookmarks measure.

Article covers and wrapping titles scroll with the prose. Phone titles use the 28 pt display title, wide titles the 34 pt large title. A 22 pt display toolbar title appears after the full title scrolls away. Article prose mirrors EPUB: justified, hyphenated Garamond with first-line indents for Latin scripts. Article paper continues through the bottom safe area.

## Sheets

Use 设定 as the reference for general sheets. Preserve the native sheet background, navigation controls and corners. Do not cover it with a full-sheet paper fill or custom material. `leximorySheetStyle()` applies the scaled 17 pt interface font, neutral primary tint and native Form/List backgrounds and a visible phone grabber. Keep native grouped rows and feature-specific artwork, previews and button accents, with the original sage tint for the wallpaper photo button.

Sheets whose changes already apply, or which only show information, use the shared top-right close button labeled 关闭 for accessibility. Closing must not imply that work is completed. 设定, membership, privacy, article annotation activity and handwriting problems use this pattern. Match explicit close availability to interactive dismissal while an operation must finish.

Draft sheets use a leading xmark for cancel and a trailing checkmark for confirmation. Cancel uses the standard neutral toolbar glass. Confirmation uses `LeximorySheetConfirmButton`, the solid ink circle finished with Liquid Glass from DESIGN.md, which shows a spinner while saving; hide the toolbar's shared background behind it. Give primary content actions such as subscribing their own prominent button when the sheet calls for it. Keep action-specific VoiceOver labels such as 取消, 创建, or 保存. The ad blocking checkmark reads 应用 or 应用并重新载入 according to the change. Disable Apply when nothing changed and there is no failed blocking policy to retry. The standalone full-text editor’s checkmark applies its text to the parent draft. The import review edits its draft directly and uses a checkmark labeled with the commit action. Short folder and shortcut editors can expand to the large detent for keyboard and larger type.

Keep paper reader popovers, annotation trays, and review overlays in their existing task-specific styles. This sheet treatment does not change persistence, draft cancellation or recovery behavior.
