---
name: Leximory on Apple platforms
description: Paper and ink for reading, native controls for using the app.
---

# Leximory on Apple platforms

## Overview

**Simplicity is the ultimate sophistication. Always present the UI in a CONSIDERATE, intuitive way, and the copy with a user-facing awareness. Consistency is key.**

**Leximory must feel native.** Use the platform's controls and interactions, including text selection. Preserve their standard gestures, keyboard, and accessibility behavior. Replacing system behavior requires explicit product approval.

The web app defines Leximory's copy, colors, typography, and product actions. Bring its editorial identity to reading surfaces and artwork. Use Apple conventions for navigation and controls.

## Colors

Use system backgrounds, grouped surfaces, primary and secondary labels, and separators for ordinary app UI. Keep selection highlights, handles, and insertion cursors in system blue. Use paper and reading ink for editorial content, with shell, cover, and border colors for its supporting surfaces. `primary` is Leximory's local sage accent in light mode. Use `dark.primary` in dark mode. Keep the accent off the app root.

```yaml
colors:
  primary: "#5A715A"
  annotation-underline: "#D8D8A8"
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

Use Urbanist for Latin interface text with the bundled Chill serifs for Chinese and Japanese. Use EB Garamond with the same serif cascade for editorial titles. Reserve 欣意吉祥宋 for fixed Chinese display copy. Use Libre Baskerville for English and French prose, ChillDuanHeiSong for Chinese prose, and ChillDuanHeiSongProJP for Japanese prose. Preserve real italics, bold, and ruby. Use Source Code Pro for IPA and code.

```yaml
typography:
  interface-body: {fontFamily: Urbanist, fontSize: 17px, fontWeight: 400}
  group-heading: {fontFamily: Urbanist, fontSize: 15px, fontWeight: 600}
  inline-loading: {fontFamily: Urbanist, fontSize: 15px, fontWeight: 400}
  footer: {fontFamily: Urbanist, fontSize: 13px, fontWeight: 400}
  prose-compact: {fontFamily: Libre Baskerville, fontSize: 18px}
  prose-wide: {fontFamily: Libre Baskerville, fontSize: 20px}
```

Keep size tied to role. Group headings, footers, and inline loading use secondary label color. Apply Dynamic Type through the shared font styles. Let text wrap and containers grow.

Annotation fields must remain readable in full, including in Shortcuts results. Wrap text and provide scrolling or expansion when space runs out. Never truncate fields or replace content with ellipses. Preserve every field in the returned Markdown and saved annotation.

## Layout

Use a 20 pt page inset for app content. Center long-form reading and My Bookmarks at up to 640 pt. Use the available width on compact screens. Token dimensions use the format's `px` syntax and map to points in the native app.

```yaml
spacing:
  page-inset: 20px
  reading-measure: 640px
```

## Elevation & Depth

Keep paper content opaque. Use native Liquid Glass for floating controls over content. Let the system supply the material and depth for sheets and popovers.

## Shapes

Use circles for standalone floating icon controls and capsules for horizontal control groups. Let system controls, grouped lists and presentations keep their native shapes.

## Motion

Keep native transitions and immediate touch feedback. Honor Reduce Motion and Reduce Transparency. Use the shared 160 ms fade where content needs an entrance. Confirm a completed save on its control: swap the symbol with the native replace effect and let the button swell and settle with a light spring, in step with the success haptic. Skip the swell under Reduce Motion.

## Voice & Content Strategy

Name the action or result in the user's terms. Keep implementation details out of the interface. Use Chinese punctuation in app-authored Chinese and preserve punctuation in imported text. Omit trailing periods from short labels unless needed for meaning.

## Components

- **Buttons and forms.** Use native controls, SF Symbols, visible disabled states, and accessible names for icon-only actions. Primary actions are solid ink finished with Liquid Glass: use `LeximoryProminentButtonStyle`: `.leximoryProminentText` for text buttons, `.leximoryProminent` for custom-sized capsules and `.leximoryProminentCircle` for icon circles. It paints the fill itself, so it stays solid under every system glass appearance; do not rely on tinted glass alone for a solid fill.
- **Sheets and popovers.** Use native presentation. Apply `leximorySheetStyle()` for ordinary sheets with grouped content and 17 pt interface text.
- **Inline loading.** Pair a small system activity indicator with a 15 pt supporting label. Keep its type role when the surrounding content changes.

```yaml
components:
  reading-paper-light: {backgroundColor: "{colors.light.paper}", textColor: "{colors.light.reading-ink}"}
  reading-paper-dark: {backgroundColor: "{colors.dark.paper}", textColor: "{colors.dark.reading-ink}"}
  sheet: {typography: "{typography.interface-body}"}
  inline-loading: {typography: "{typography.inline-loading}"}
```

Shared implementations live in [palette and typography](Shared/LeximoryStyle.swift), [layout and loading](App/LeximoryTheme.swift), and [sheet style](App/LeximorySheetStyle.swift). See the [feature references](../../docs/native-ios/design.md) for screen-specific guidance.
