---
name: Leximory on Apple platforms
description: Paper and ink for reading, native controls for using the app.
---

# Leximory on Apple platforms

## Overview

**Simplicity is the ultimate sophistication. Always present the UI in a CONSIDERATE, intuitive way, and the copy with a user-facing awareness. Consistency (with Leximory's & iOS's design language) is key. You do this by designing intentionally new features in line with existing conventions and adopting a holistic approach (i.e., thinking about how the whole should change) to every local adjustment. Hold yourself to a high bar that Steve Jobs would have set.**

**Leximory must feel native.** Use the platform's controls and interactions, including text selection. Preserve their standard gestures, keyboard, and accessibility behavior. Replacing system behavior requires explicit product approval.

The web app defines Leximory's copy, colors, typography, and product actions. Bring its editorial identity to reading surfaces and artwork. Use Apple conventions for navigation and controls.

## Colors

Use system backgrounds, grouped surfaces, primary and secondary labels, and separators for ordinary app UI. Keep selection highlights, handles, and insertion cursors in system blue. Use paper and reading ink for editorial content, with shell, cover, and border colors for its supporting surfaces. `primary` is Leximory's local sage accent in light mode. Use `dark.primary` in dark mode. Keep the accent off the app root.

```yaml
colors:
  primary: "#5A715A"
  annotation-underline: "#9DB840"
  annotation-underline-dark: "#8E9A62"
  light:
    paper: "#FFFFFF"
    reading-ink: "#434943"
    shell: "#F8FAF8"
    cover: "#F1F5F1"
    border: "#D9E8BF"
  dark:
    primary: "#A1A1AA"
    paper: "#100F0F"
    reading-ink: "#CECDC3"
    shell: "#18181B"
    cover: "#27272A"
    border: "#3F3F46"
```

## Typography

Three families, chosen by what the copy does, not by how important it should look. Each family pairs Latin and CJK faces of the same kind: sans with sans, serif with serif. Never mix families inside one label.

| Family | Latin | Chinese | Japanese | Use for |
| --- | --- | --- | --- | --- |
| **Interface** | Urbanist | Leximory Hei (方润黑体) | Leximory Rounded JP (M PLUS Rounded 1c) in a Japanese interface | Copy you operate or scan |
| **Display** | EB Garamond | 欣意吉祥宋 at 120% | Leximory Display JP (Corporate Mincho) | Copy you look at |
| **Prose** | EB Garamond | 寒蝉端黑宋 | 寒蝉端黑宋 JP, with Leximory Serif JP Bold (Noto Serif JP) for bold | Copy you read |

- **Interface** sets rows, buttons, fields, menus, tabs, toolbars, group headers, footers, captions, metadata, topics, errors and inline loading. Library or text names inside a row, picker, chip or recent item are interface too: a list is a list, whatever it contains.
- **Display** sets page, sheet and navigation titles; library and text titles on cards and reader headers; Home card and panel headings; empty-state titles; slogans; hero numerals; and the only caption on an otherwise empty loading page. Keep it to a line or two. A control takes display type only as an accent for Leximory's signature actions: Home cards, and 猫忆查 and 荧光笔 in the selection menu.
- **Prose** sets articles and EPUBs, passages quoted from texts, saved words, the learner's own writing, and introductory paragraphs. Latin-script languages lead with Garamond. Chinese and Japanese lead with 寒蝉端黑宋, so CJK punctuation keeps its full width, as in EPUB.
- **Annotations keep their own type**: Libre Baskerville with 寒蝉端黑宋 for definitions, headwords and review exercises (word pills, prompts, the keyword, answers and the composer), Source Code Pro for IPA and code. Its open forms stay legible at the 15–18 pt these surfaces use, where Garamond turns faint.
- **The address bar keeps its serif**: Garamond with 寒蝉端黑宋 at 18 pt for the label, placeholder and input, and 17 pt for autocomplete. Han, CJK punctuation and full-width forms set at 85% to match Garamond's optical size. A string with kana takes 寒蝉端黑宋 JP, and its kana shrink too, except in autocomplete. Marked and committed IME text keep one size.

Content passes its library language. Japanese display copy swaps 吉祥宋 for Leximory Display JP, since 吉祥宋 has no kana and draws mainland forms. The interface language picks the CJK faces for copy without a content language: a Japanese interface never reaches Leximory Hei or 吉祥宋, and rare kanji fall back to Hiragino, not to Chinese faces. Characters outside 吉祥宋's GB 2312 set fall back to 寒蝉端黑宋, keeping serif with serif. A bookmark folder title with any letter outside that set sets all its Han and kana in 寒蝉端黑宋, so one title never mixes two CJK serifs.

**Weight.** Interface uses Regular, plus Semibold (Urbanist SemiBold with Hei Medium) only for group headers, prominent button labels, plan names and badges; never for sentences. Display is always Regular: emphasize it with size, Latin italic or ink, never bold. Prose bold is Garamond 600 or 寒蝉端黑宋 Bold, and italic is Garamond Italic; CJK is never slanted or faux-bolded. Latin prose on light paper sets at weight 440 to match print ink, as EPUB does.

**Size.** Each role has fixed steps and scales with Dynamic Type through its text style. 吉祥宋 sets at 120% so Han meets Garamond's capitals; the display headline therefore shares the 17 pt interface body size and still reads as a heading. Display tightens by 1.5% from 28 pt up; interface tracking stays at default, apart from all-caps eyebrows.

```yaml
typography:
  interface: {fontFamily: Urbanist + Leximory Hei, weights: [400, 600]}
  interface-body: {fontSize: 17px}       # rows, buttons, sheet text
  interface-callout: {fontSize: 16px}
  interface-subheadline: {fontSize: 15px} # group headers (600), inline loading, secondary rows
  interface-footnote: {fontSize: 13px}   # footers, metadata
  interface-caption: {fontSize: 12px}    # topics, bylines
  interface-caption2: {fontSize: 11px}   # badges (600)
  display: {fontFamily: EB Garamond + 欣意吉祥宋, fontWeight: 400}
  display-hero: {fontSize: 40px}         # wordmark
  display-large-title: {fontSize: 34px}  # page titles, hero text titles
  display-title: {fontSize: 28px}        # reader title, library cards and header, sheet heroes
  display-title2: {fontSize: 24px}       # empty states, account name
  display-title3: {fontSize: 22px}       # text cards, toolbar title
  display-headline: {fontSize: 17px}     # navigation titles, Home cards and panels, loading page caption
  prose-latin: {fontFamily: EB Garamond, fontSize: 19px compact / 24px wide, lineHeight: 1.3 / 1.45}
  prose-chinese: {fontFamily: 寒蝉端黑宋, fontSize: 18px compact / 20px wide, lineHeight: 1.6}
  prose-passage: {fontSize: 17px}        # quotes, answers, word pills
```

**Reading.** Articles mirror EPUB. Latin text is justified and hyphenated. Every paragraph, including the first, gets a 1.5 em first-line indent and 0.22 em of space, and headings use Garamond at 1.55, 1.3 and 1.15 em with 1.18 leading, left-aligned. Chinese and Japanese text uses natural alignment with 0.6 em paragraph space. Preserve real italics, bold and ruby.

**Color.** Interface primary copy uses label and its supporting copy uses secondaryLabel. Display uses primary ink, and prose uses the reading ink. Show hierarchy through size and color, never a lighter weight.

Annotation fields must remain readable in full, including in Shortcuts results. Wrap text and provide scrolling or expansion when space runs out. Never truncate fields or replace content with ellipses. Preserve every field in the returned Markdown and saved annotation.

## Layout

Use a 20 pt page inset for app content. Center long-form reading and My Bookmarks at up to 640 pt. Use the available width on compact screens. My Bookmarks stacks three sections under display headings: 最近访问 (a scrolling row of recently opened texts on the same paper they sit on in their folder's desk, with the folder named beneath), 书签文件夹, and a collapsed 已归档. Folder size follows the available width, never the number of folders. Archived folders are always smaller and packed more densely than active ones. Token dimensions use the format's `px` syntax and map to points in the native app.

```yaml
spacing:
  page-inset: 20px
  reading-measure: 640px
```

## Elevation & Depth

Keep paper content opaque. Use native Liquid Glass for floating controls over content. Let the system supply the material and depth for sheets and popovers. Do not add drop shadows to content: folders, papers, chips and cards sit flat, and a hairline edge separates paper from the ground.

## Shapes

Use circles for standalone floating icon controls and capsules for horizontal control groups. Let system controls, grouped lists and presentations keep their native shapes.

## Motion

Keep native transitions and immediate touch feedback. Honor Reduce Motion and Reduce Transparency. Use the shared 160 ms fade where content needs an entrance. Confirm a completed save on its control: swap the symbol with the native replace effect and let the button swell and settle with a light spring, in step with the success haptic. Skip the swell under Reduce Motion.

## Voice & Content Strategy

Name the action or result in the user's terms. Keep implementation details out of the interface. Use Chinese punctuation in app-authored Chinese and preserve punctuation in imported text. Omit trailing periods from short labels unless needed for meaning.

## Components

- **PDF contents.** Keep the sheet title centered and actions in a separate row that scrolls with the chapters. When the AI annotation allowance runs out, center the allowance notice and replace Generate with a primary Upgrade button for free accounts. Refresh eligibility after an upgrade. Keep pending saves retryable.

- **Buttons and forms.** Use native controls, SF Symbols, visible disabled states, and accessible names for icon-only actions. Primary actions are solid ink finished with Liquid Glass: use `LeximoryProminentButtonStyle`: `.leximoryProminentText` for text buttons, `.leximoryProminent` for custom-sized capsules and `.leximoryProminentCircle` for icon circles. It paints the fill itself, so it stays solid under every system glass appearance; do not rely on tinted glass alone for a solid fill.
- **Sheets and popovers.** Use native presentation. Apply `leximorySheetStyle()` for ordinary sheets with grouped content and 17 pt interface text. A form sheet that loads first shows its loading scene or failure page in `LeximorySheetPlaceholder`, over the same grouped background as the form, never on a plain background or as a spinner row in the form.
- **Loading pages.** Any page, sheet or editor that has nothing to show until it loads uses `ReadingLoadingIndicator`: the cat running on the watercolor lawn above a display-headline caption naming what is opening. Never leave an empty screen with a lone spinner or a centered Liquid Glass spinner. Only webpages in the browser keep their glass spinner. A load that covers another page passes `background:` so the scene replaces it; consecutive loading pages hand the cat's run over instead of restarting it.
- **Article editor.** Set the article exactly as the reader does: the same faces, ink, indents, headings and annotation underline. Formatting appears only while the article has the caret, as a Liquid Glass bar riding the keyboard: a paragraph-style menu that names the current style, bold and italic toggles that show their state, and undo and redo.
- **Composers.** A message field rests at its send button's height, grows a line at a time as text wraps, and scrolls once it reaches its limit.
- **Inline loading.** Pair a small system activity indicator with a 15 pt interface label. Keep its type role when the surrounding content changes.
- **Home cards.** In dark mode the 固定, 继续浏览 and 词汇足迹 cards take the opaque surface of a system sheet (elevated system background); in light mode they stay frosted glass over the wallpaper. The 词汇足迹 heat map grows from pale new-shoot to young-leaf yellow-green.
- **Type APIs.** Use `.interfaceFont(.role)`, `.displayFont(.role, language:)` and `.proseFont(size, language:)`, with their `LeximoryTypography` UIKit counterparts; the address bar uses `.addressFont()` with `addressText`, `addressSuggestion` and `addressInput`. Do not call `.font(.custom…)`, `.font(.body)` or `.system(size:)` for text; SF Symbols may keep system sizing.

```yaml
components:
  reading-paper-light: {backgroundColor: "{colors.light.paper}", textColor: "{colors.light.reading-ink}"}
  reading-paper-dark: {backgroundColor: "{colors.dark.paper}", textColor: "{colors.dark.reading-ink}"}
  sheet: {typography: "{typography.interface-body}"}
  inline-loading: {typography: "{typography.interface-subheadline}"}
```

Shared implementations live in [palette and typography](Shared/LeximoryStyle.swift), [layout and loading](App/LeximoryTheme.swift), and [sheet style](App/LeximorySheetStyle.swift). See the [feature references](../../docs/native-ios/design.md) for screen-specific guidance.
