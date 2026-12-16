# Leximory for Android: port plan

Status: revision 2 · 2026-12-16
Scope: feature parity with `apps/leximory-ios`, excluding iOS-only features. Android-native design language: Material 3 Expressive (M3E).

## 0. Constraints and decisions

Constraints set by the product owner:

- **No database changes from the port.** The Android work must not touch the schema or data with side effects.
- **No billing.** The app reads each account's existing tier from the API and applies its limits. It has no purchase flow.
- **Not distributed through Google Play.** No Google Play services dependency.
- **Deferred:**
  - Ruby in the native article reader
  - Mixed-script optical sizing (吉祥宋 at 120%, CJK at 85% in the address bar)
  - The browser ad blocker

Technical decisions taken for this plan:

| Decision | Choice | Reason |
| --- | --- | --- |
| Distribution | Signed APK (split per ABI) downloaded from the Leximory site. Chinese Android stores can come later without code changes | Not using Play rules out Play Asset Delivery, Play Billing and Play services |
| Updates | In-app update check against a static `android/latest.json` on the web app. The download is installed via `PackageInstaller` with user consent | The only parity gap left by not using a store. No database involved |
| Google Play services | Not used. ML Kit uses its **bundled** models, there's no Firebase, and no Google sign-in | Builds must work on devices without Google Play services (common in China) |
| minSdk / target | 29 (Android 10) / latest | `Typeface.CustomFallbackBuilder` (Latin→CJK font pairing), modern WebView APIs |
| UI | Jetpack Compose, Material 3 Expressive, Navigation 3, M3 adaptive | Native M3E; tablets and foldables replace iPad layouts |
| DI / state | Hilt; ViewModel + `StateFlow`; coroutines `Flow` for streams | Standard, testable |
| Networking | Generated from `openapi.json` (openapi-generator `jvm-okhttp4` + kotlinx.serialization). Streaming endpoints are hand-written on OkHttp | Same contract as iOS; no API changes |
| Auth | `supabase-kt` (auth-kt), session in Keystore-backed storage | Email/password + guest, as iOS |
| Offline | Room + WorkManager (queued mutations), `ConnectivityManager.NetworkCallback` owns connectivity | Mirrors `LocalReadingStore`, `MutationRetry` and the iOS rule that network-path observation owns connectivity |
| Article reader | `TextView` in `AndroidView` over a `Spannable`, with justification, hyphenation, and custom spans for annotations | Compose `Text` lacks the selection and layout control this needs |
| EPUB | Existing `ebook-reader.html` + epub.js in WebView with a `WebViewCompat.addWebMessageListener` bridge | Full reuse. WebView renders EPUB ruby natively, so EPUBs keep it |
| PDF | PDFium (Apache-licensed Android binding) for rendering and text; port `PDFIncrementalEditor` for writes | `androidx.pdf` needs a higher minSdk and offers less control |
| Drawing | Jetpack Ink (`androidx.ink`) | Low-latency stylus and finger ink |
| OCR | ML Kit Text Recognition v2, bundled Chinese/Japanese/Latin models | Works without Play services |
| Audio | Media3 ExoPlayer + `MediaSessionService` | Background playback, system media controls |
| Tests | JUnit5 + Robolectric, Compose UI tests, Roborazzi screenshots, MockWebServer loopback for transport | Port of the Swift suites; keeps the iOS real-transport rule |

## 1. What we are porting

Measured from `apps/leximory-ios`:

| Area | Swift LOC | Files | Notes |
| --- | ---: | ---: | --- |
| `App/` (SwiftUI + UIKit) | 28,000 | 99 | Reader 11k, Browser 9.5k, Review 2k, account/settings/membership 3.5k |
| `Core/` | 10,600 | 74 | API client, offline store, sync, PDF editor, semantics engine; ~2.5k LOC of tests inside |
| `Shared/`, `Widgets/`, `ShareExtension/` | 900 | 7 | Widget view, styles, share hand-off |
| `Tests/` + `UITests/` | 14,700 | 49 | Unit and UI tests |

The deferred and excluded items remove about 3k LOC of production code: the ad blocker, StoreKit membership purchase, ruby and address-bar optical sizing, the Shortcuts/Back Tap setup guide, and Catalyst. Expected Android size: **about 37–40k LOC of Kotlin plus 11–13k LOC of tests (~50k in total)**.

Assets that carry over unchanged:

- `openapi.json`, which drives the Kotlin client.
- The mobile API routes, which need no change.
- `ebook-reader.html`, `editor.html`/`editor.js` (Tiptap) and `defuddle.js`.
- Fonts, artwork and fixtures.
- The Swift tests and the rules in `DESIGN.md`, `AGENTS.md` and `README.md`. Each area's Swift tests are ported before its code, as the acceptance spec.

## 2. Parity matrix

✅ direct equivalent · 🔁 Android-native replacement · ⏸ deferred · ⛔ excluded

| iOS feature | Android implementation | |
| --- | --- | --- |
| Auth, guest session, account claim, deletion with receipts | `supabase-kt`, same endpoints | ✅ |
| Catalog, archive, folders, rename | Compose lists, Paging 3, Room cache keyed by library identity | ✅ |
| Offline store, mutation retry, read coalescing | Room + WorkManager + NetworkCallback | ✅ |
| Article reader: justified, hyphenated prose, touch-down annotation highlight, in-place edits | `TextView` + spans (`justificationMode`, `hyphenationFrequency`, `LineBackgroundSpan`) | ✅ |
| Ruby in the native article reader | Base text only for now | ⏸ |
| Selection menu with 猫忆查 / 荧光笔 | `ActionMode.Callback2` custom items | ✅ |
| Definition tray, streaming, 参考, haptics | `ModalBottomSheet`, OkHttp streaming, `HapticFeedbackConstants` | ✅ |
| 朗读全文, playback bar, background audio | Media3 | ✅ |
| EPUB reader, preannotation, highlights, positions, Japanese books | Existing HTML reader in WebView | ✅ |
| PDF reader, outline (incl. AI generation), notes, highlights | PDFium + ported incremental editor | 🔁 |
| PencilKit drawing | Jetpack Ink | 🔁 |
| Apple Pencil Scribble lookup | Stylus gestures (`TOOL_TYPE_STYLUS`, stylus button) | 🔁 |
| PDF text repair OCR | ML Kit bundled | 🔁 |
| `NaturalLanguage` tokenization | ICU `BreakIterator` + ported English tables | 🔁 |
| Browser: tabs, overview, address bar, folders, per-site rules, dark mode, PDF/ebook download | WebView per tab (pooled), algorithmic darkening, `DownloadListener` | ✅ |
| Address-bar mixed-script optical sizing | Plain font fallback for now | ⏸ |
| Browser ad blocker | — | ⏸ |
| Home bento, pins, video wallpaper, wallpaper editor | Compose, Media3, Photo Picker | ✅ |
| Article import + Tiptap editor | Same `editor.html` in WebView | ✅ |
| Review timeline, sessions, exercises, cat/meadow scenes | Compose Canvas charts and animation | ✅ |
| Vocabulary level test | Compose | ✅ |
| Saved-words widget | Jetpack Glance | ✅ |
| Share extension (URL, PDF, EPUB) | `ACTION_SEND` / `ACTION_VIEW` intent filters | 🔁 |
| Shortcuts 保存词汇 | App shortcut + Quick Settings tile → compact save sheet | 🔁 |
| Shortcuts 猫忆查 screenshot | `ACTION_PROCESS_TEXT` (猫忆查 in every app's selection menu) + sharing a screenshot image to the existing endpoint | 🔁 |
| Membership | Read-only: current tier, its allowances and reset dates from the existing account API. No 升级 or purchase actions. The allowance-exhausted notice and ebook-size guidance keep their text without the 升级 action | 🔁 |
| StoreKit purchase, App Store receipts | — | ⛔ |
| Mac Catalyst, Back Tap / Action button guide, Shortcuts iCloud link | — | ⛔ |
| App Store updates | In-app update check + `PackageInstaller` | 🔁 |

## 3. Design system: M3E with Leximory's identity

Write `apps/leximory-android/DESIGN.md` as the counterpart to the iOS file. **The platform owns the chrome; Leximory owns paper, ink and type.**

- **Theme.** `MaterialExpressiveTheme` + `MotionScheme.expressive()`. Ordinary UI uses dynamic color on Android 12+, otherwise a scheme seeded from sage `#5A715A`. Reading surfaces, covers, highlights, membership artwork and Home cards keep the fixed `paper / reading-ink / shell / cover / border` tokens in light and dark.
- **M3E components.**
  - Navigation: `NavigationSuiteScaffold` (bar → `WideNavigationRail` on wide screens).
  - Reader and browser tools: `HorizontalFloatingToolbar`.
  - Option sets: `ButtonGroup` / connected toggles.
  - Loading: `LoadingIndicator`.
  - Titles: `LargeFlexibleTopAppBar` for the display title that collapses to the toolbar title.
  - Visual detail: the expressive shape scale and press shape-morphing.
- **Type.** `CustomFallbackBuilder` families pair Urbanist→Leximory Hei, EB Garamond→寒蝉端黑宋, and Garamond→吉祥宋 / 寒蝉端黑宋 JP by library language. A `LeximoryTypography` of M3 `TextStyle`s defines the roles (interface, display, prose, annotation). Font scale stands in for Dynamic Type. The optical-size span pass is deferred.
- **Rules that carry over verbatim:**
  - Failures with automatic recovery stay silent; notify only when the user must act, and never insert error labels into content.
  - No infrastructure UI.
  - Editing buttons are disabled rather than hidden.
  - Prose runs edge to edge.
  - Annotations highlight on touch-down and open on touch-up.

## 4. Architecture

```
apps/leximory-android/            Gradle (Kotlin DSL, version catalog)
  app/                            Compose UI, Navigation 3, Hilt, feature packages
  core/                           pure Kotlin/JVM: API client, models, sync logic, PDF editor, review, vocabulary check
  core-android/                   Room, WorkManager, connectivity, Keystore, Media3 glue, updater
  semantics/                      Kotlin port of LeximorySemantics + resources
  design/                         theme, typography, tokens, shared components
  web-bridges/                    WebView bridges: epub, editor, defuddle
  widget/                         Glance widget
  baselineprofile/
```

- Add a thin `package.json` so `turbo check-types` runs `./gradlew lint test`. Add a Gradle `checkOpenApi` task that fails when the spec drifts from `@repo/api`.
- `core/` stays free of Android dependencies, so it could become a Kotlin Multiplatform module later. That is out of scope here.
- Release signing key in CI secrets. APKs are split per ABI. Fonts stay bundled; at about 60 MB they set the APK size, and the 24 MB ad-block lists are no longer shipped.

## 5. Phases

Each phase ports that area's Swift tests first.

| # | Phase | Scope | Weeks* |
| --- | --- | --- | ---: |
| 0 | Foundations | Gradle skeleton, CI + signing, codegen, auth, `:design` (theme, font fallback, typography), Roborazzi harness, Android `DESIGN.md`/`AGENTS.md`, reader text-engine spike | 1 |
| 1 | Core | API client, Room store, mutation retry, connectivity, definition streaming, resumable TUS upload, PDF incremental editor, PDF notes sync, review/vocabulary-check models, Semantics port, MockWebServer transport tests | 2 |
| 2 | Shell & account | Adaptive navigation, catalog, account, guest mode, settings, deletion, avatar, read-only membership, vocabulary level test, allowance notices | 1.5 |
| 3 | Reader | Article reader (TextView engine, annotations, Japanese base text), definition tray, vocabulary editor, audio, EPUB bridge, PDF reader + ink + notes + outline + OCR repair, export | 3 |
| 4 | Browser | Tab workspace, address bar, dark mode, per-site rules, semantic selection, home bento/pins/wallpaper, folders, import (URL/ebook/PDF), Tiptap editor | 2 |
| 5 | Review | Timeline + chart, session, exercises, cat/meadow scenes | 1.5 |
| 6 | System entry points | Glance widget, share intents, PROCESS_TEXT 猫忆查, save-word tile/shortcut, in-app updater | 1 |
| 7 | Hardening & release | Phone/tablet/foldable, dark, font scale 200%, TalkBack, offline matrix, process-death restore, Baseline Profiles, OEM ROM check (Pixel, Samsung, one Chinese ROM without Play services), signed release | 1.5 |
| | **Total** | | **~12.5 weeks** |

\*Calendar weeks with Claude Code implementing and one engineer directing, reviewing and testing on devices. Phases 3–5 overlap once Phase 2 lands. With two parallel agent sessions in separate worktrees: **about 8–10 weeks**. A senior Android engineer without an agent would need about **5–7 months**.

Critical path: Core, then the reader text engine. With the ad blocker and ruby deferred, that engine is the only area where Android lacks an iOS primitive, so it is spiked in week 1.

## 6. Server and hosted resources

**No database changes, and none are needed.** Tiers, quotas, uploads and AI endpoints are reused as they are.

| Item | Change | Verification |
| --- | --- | --- |
| `/.well-known/assetlinks.json` (static, web app) | New file with the release signing certificate's SHA-256 so Android verifies App Links (`leximory://browse`, shared article links) | Read-only: `curl` the deployed file and check its JSON against the keystore fingerprint. A build check fails when the fingerprint env var is missing |
| `android/latest.json` + APK hosting (static) | Version code, URL, SHA-256 of the APK | Read-only fetch + hash check in the release script |

## 7. Risks

| Risk | Mitigation |
| --- | --- |
| Reader text engine: in-place edits and stable glyph position without TextKit 2 | Week-0 spike on the long-reader and Japanese fixtures, with a continuity test modeled on `check-article-continuity.sh` |
| Selection UX differs across OEM skins | Test on Pixel, Samsung and a Chinese ROM; never replace platform selection |
| Devices without Play services (WebView updates, ML Kit) | Bundled ML Kit models; a minimum WebView version check with a designed page state if too old |
| Sideload install friction and updates | One-tap update from inside the app; Chinese store listings later need no code change |
| Background WebView, audio and process death | `SavedStateHandle`, Media3 session, process-death tests |
| Parity drift while iOS keeps shipping | Swift tests and the OpenAPI spec as the contract; iOS feature PRs get an Android parity issue |

## 8. Token and cost estimate (Claude Code)

Planning rates per 1k LOC of finished, tested Kotlin, including reading the Swift source, writing, building, testing and fixing:

- ~12M cache-read tokens
- ~1M cache-write / fresh input tokens
- ~120k output tokens

The rates are multiplied by 1.4 for visual verification and rework; this is lower than revision 1 because the two riskiest subsystems are deferred. Applied to ~50k LOC:

| Bucket | Tokens | Opus 5.5 ($4 in / $20 out / $0.20 cache read / ~$5 cache write per MTok) | Sonnet 5.5 ($2 / $10 / $0.10 / ~$2.50) |
| --- | ---: | ---: | ---: |
| Cache reads | ~840 M | ~$170 | ~$85 |
| Cache writes + fresh input | ~70 M | ~$350 | ~$175 |
| Output | ~8.5 M | ~$170 | ~$85 |
| **Expected** | **~0.9 B processed** | **~$700** | **~$350** |
| Range | 0.6–1.7 B | $450–1,300 | $225–650 |

Notes:

- Prices are API list prices; the cache-write rate assumes 1.25× input. On a Claude Max or Team plan this usage counts against plan limits instead; expect to reach weekly limits several times over the project.
- About 65% of spend lands in the reader and browser phases.
- Mixed use, with Opus for the reader, browser and design system and Sonnet for catalog, account, review and test ports, comes to about **$480–550**.
- These are model costs only; they exclude engineer time and devices.

Change from revision 1: −2.5 weeks and about −$100 expected (−$300 at the top of the range). Removed: billing and its server/schema work, the Play release pipeline and Play Asset Delivery, the ad-block engine, and the ruby and optical-sizing span work. Added: the in-app updater and the no-Play-services device matrix.

## 9. Definition of done

- Every ✅/🔁 row in §2 is implemented, and the ported tests pass in CI (`./gradlew test connectedCheck` on API 29 and the latest API).
- Screenshot suites cover compact, medium and expanded widths, light and dark, and font scale 1.0 and 2.0.
- End-to-end verification on an authorized isolated deployment covers: tier limits applied (free 4.5 MB and paid 15 MB ebook import), 猫忆查 from another app's selection menu, widget update, App Link verification, and an update from the previous APK. Report it separately from fixture test results.
- The handoff APK runs in normal account mode with no fixture data. Nothing is installed on a personal device without authorization.
