# Visual style

[Native design principles](../../../apps/leximory-ios/DESIGN.md)

## Appearance

Ordinary app UI uses Apple's semantic colors: system backgrounds, grouped backgrounds and rows, primary/secondary labels and separators. Keep neutral styling scoped to ordinary controls. Text selection handles, selection highlights and insertion cursors use native blue, including inside neutral sheets and browser chrome. Do not set a neutral tint at the app root; keep existing sage accents on membership selection and the wallpaper photo picker. Do not apply a blue tint at the app root, shared sheets, Bookmarks or Account. This includes My Bookmarks, account settings, forms and sheets. Colors follow light/dark appearance and accessibility contrast. Reserve custom colors for reading themes, highlights, covers, membership artwork and Home cards. Preserve the original paper, shell, cover and border tokens for artwork and reading content. Apply native backgrounds explicitly to ordinary UI screens such as My Bookmarks and Account; never neutralize shared artwork tokens to change a settings screen.

Covers retain the web’s newspaper rules, artwork and identity-derived paper wash. Separate the warm and cool wash with hue while keeping their lightness close. Draw rules above the wash with clearly visible strokes in both appearances. Use the bundled monochrome Noto Emoji for cover artwork; prose keeps native emoji.

## Typography and layout

Chinese UI uses the original bundled ChillDuanHeiSong serif, with explicit Regular/Bold faces, regardless of device language. Latin UI keeps Urbanist. Garamond pairs with Chill for library names, text titles, topics, browser labels and other user/imported content; known Japanese content uses the bundled Japanese serif and other scripts keep native fallbacks. Article body fonts are unchanged.

Reserve 欣意吉祥宋 for fixed Chinese UI display copy: Home card and section headings, app page headings and fixed promotional slogans. Its separate `displayFont`/`displayUI` API applies the 120% optical correction. Never use that API or font in library/text titles, user names, imported headings, search results, recents or any text that may contain Japanese or other languages. Home card titles use a closed enum of fixed UI strings. Ordinary `editorialFont` and `interfaceFont` never include 吉祥宋 in their cascades. Address labels, address input, autocomplete and recent titles use Garamond with the original Chinese and Japanese serif cascade. Han characters and Chinese or full-width punctuation render at 85% of the Garamond size, including the address placeholder. Continue-reading titles, address labels and committed address input containing kana use the Japanese serif at 85% for both kanji and kana. Autocomplete keeps kana at the requested size. Latin and emoji keep the requested size throughout. Preserve address selection and native IME candidate controls. Keep the address text at the same optical size and vertical position as a candidate goes from marked to committed. Verify this transition with the Japanese keyboard and mixed-script field tests.

| Role | Face | Default |
| --- | --- | --- |
| Library eyebrow | Urbanist | 12 pt, 1.2 tracking |
| 我的文库 | 欣意吉祥宋 | 30 pt |
| Library/text titles | EB Garamond with original Chill serif cascade | 20–36 pt by role |
| English/French prose | Libre Baskerville | 18 pt phone, 20 pt wide |
| Chinese prose | ChillDuanHeiSong | Bundled Regular and Bold OTF; choose Bold explicitly |
| Japanese prose | ChillDuanHeiSongProJP | Bundled Regular OTF, with ruby |
| Interface text | Urbanist with original Chill serif cascade | 12–17 pt |
| Chinese navigation/topics | Original bundled serif | 12–13 pt topics |
| IPA/code | Source Code Pro | 85% of prose |

Use real prose italics. Scale with Dynamic Type; titles wrap and containers grow. Keep Urbanist for Latin controls, Garamond for Latin content titles, and the original Chinese/Japanese serif for ordinary text. Fixed Chinese display labels opt into 吉祥宋 separately. Keep native label sizes, semantic colors, spacing and dialog structure. IPA and code retain their specialized faces.

Interface rows use 17 pt body text. Group headers use 15 pt semibold secondary text; footers use 13 pt secondary text. Keep these roles explicit so a container body font cannot override the hierarchy. Interface typography scales in the local Dynamic Type environment. Headings, including empty-state headings such as 选择文库, use primary color. Supporting descriptions, metadata, and library language labels use secondary color. Preserve authored bold prose and dictionary headwords.

`LeximoryLayout` owns measurements: 20 pt page inset, 640 pt article/library measure and 880 pt gallery measure. Library cards use 46 pt outer and 32 pt inner corners. Phones use compact text rows with newspaper thumbnails. Wide galleries show a featured cover and up to five supporting entries in landscape or three in portrait. Archived libraries are compact chips.

Article covers and wrapping titles scroll with the prose. Phone titles use 28 pt Garamond, wide titles 32 pt. A 22 pt toolbar title appears after the full title scrolls away. Article paper continues through the bottom safe area.

## Sheets

Use the wallpaper editor as the reference for general sheets. Preserve the native sheet background, navigation controls and corners. Do not cover it with a full-sheet paper fill or custom material. `leximorySheetStyle()` applies the scaled 17 pt interface font, neutral primary tint and native Form/List backgrounds and a visible phone grabber. Keep native grouped rows and feature-specific artwork, previews and button accents, with the original sage tint for the wallpaper photo button.

Sheets whose changes already apply, or which only show information, use the shared top-right close button labeled 关闭 for accessibility. Closing must not imply that work is completed. Wallpaper, membership, privacy, article annotation activity and handwriting problems use this pattern. Match explicit close availability to interactive dismissal while an operation must finish.

Draft sheets use a leading xmark for cancel and a trailing checkmark for confirmation. Use the standard neutral toolbar glass for both glyphs. Give primary content actions such as subscribing their own prominent button when the sheet calls for it. Keep action-specific VoiceOver labels such as 取消, 创建, or 保存. The ad blocking checkmark reads 应用 or 应用并重新载入 according to the change. Disable Apply when nothing changed and there is no failed blocking policy to retry. The standalone full-text editor’s checkmark applies its text to the parent draft. The import review edits its draft directly and uses a checkmark labeled with the commit action. Short folder and shortcut editors can expand to the large detent for keyboard and larger type.

Keep paper reader popovers, annotation trays, and review overlays in their existing task-specific styles. This sheet treatment does not change persistence, draft cancellation or recovery behavior.
