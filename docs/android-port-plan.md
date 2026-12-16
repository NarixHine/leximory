# Leximory for Android: port plan

Status: proposal · 2026-12-16
Scope: 1:1 feature parity with `apps/leximory-ios`, excluding iOS-only features. Android-native design language: Material 3 Expressive (M3E).

## 1. What we are porting

Measured from `apps/leximory-ios`:

| Area | Swift LOC | Files | Notes |
| --- | ---: | ---: | --- |
| `App/` (SwiftUI + UIKit) | 28,000 | 99 | Reader 11k, Browser 9.5k, Review 2k, account/settings/membership 3.5k |
| `Core/` (LeximoryCore + LeximorySemantics) | 10,600 | 74 | API client, offline store, sync, PDF editor, semantics engine; about 2.5k LOC of tests inside |
| `Shared/`, `Widgets/`, `ShareExtension/` | 900 | 7 | Widget view, styles, share hand-off |
| `Tests/` + `UITests/` | 14,700 | 49 | Unit and UI tests |
| **Total** | **~54,000** | | Plus 110 MB of resources (61 MB fonts, 24 MB ad-block rules, 22 MB assets) |

Expected Android size: about 40–45k LOC of Kotlin plus 12–15k LOC of tests. Compose and SwiftUI are roughly as dense as each other. Kotlin saves some code in Core, and Android's text stack costs some back in the reader.

Assets that carry over unchanged:

- **API contract.** `Core/Sources/LeximoryCore/openapi.json` (71 operations, generated from `@repo/api`) generates the Kotlin client. The 71 mobile routes under `apps/leximory/app/api/mobile/v1` need no change, except for billing (§6).
- **Web payloads.** `ebook-reader.html` + epub.js + jszip (EPUB), `editor.html`/`editor.js` (Tiptap article editor), and `defuddle.js` (article extraction) run as they are in Android WebView. Only the bridge layer is rewritten.
- **Fonts, artwork, fixtures, ad-block rule JSON, the vocabulary bank.**
- **Behavioral spec.** The Swift tests, `DESIGN.md`, `apps/leximory-ios/AGENTS.md` and `README.md` (quotas, upload limits, failure-recovery rules). Port the tests before the code they cover, so each one serves as an acceptance spec.

## 2. Parity matrix

✅ direct equivalent · 🔁 Android-native replacement · ⛔ excluded (iOS-only)

| iOS feature | Android implementation | |
| --- | --- | --- |
| Email/password auth, guest session, account claim, deletion with receipts | `supabase-kt` (auth-kt), same mobile endpoints, `EncryptedSharedPreferences`/DataStore + Keystore for tokens | ✅ |
| Library/text catalog, archive, folders, rename | Compose lists, Paging 3 over the cursor API, Room cache keyed by library identity | ✅ |
| Offline store (`LocalReadingStore`), mutation retry, read coalescing | Room + WorkManager for queued mutations. `ConnectivityManager.NetworkCallback` owns connectivity, as `NWPathMonitor` does on iOS | ✅ |
| Article reader (TextKit 2 `ReadingTextView`): justified, hyphenated prose, annotation highlights, in-place edits, ruby | `TextView` in `AndroidView` with a `Spannable` model: `justificationMode=INTER_WORD`, `hyphenationFrequency`, a custom `ReplacementSpan` for ruby, `LineBackgroundSpan` for annotations, touch-down highlight in `onTouchEvent`. Compose `Text` lacks the selection and layout control this needs | 🔁 |
| Native selection menu with 猫忆查 / 荧光笔 | `ActionMode.Callback2` floating toolbar with custom items. M3E styling only where the platform allows | ✅ |
| Definition tray with streaming, 参考 follow-up, haptics | `ModalBottomSheet`, OkHttp SSE / streaming body, `HapticFeedbackConstants` | ✅ |
| Article audio (朗读全文), playback bar, background audio | Media3 ExoPlayer + `MediaSessionService`, with the system media notification | ✅ |
| EPUB reader, preannotation, highlights, positions, Japanese vertical text | Same `ebook-reader.html` in WebView, `WebViewCompat.addWebMessageListener` bridge, `WebViewAssetLoader` | ✅ |
| PDF reader, outline, notes, highlights, AI outline generation | PDFium (Apache-licensed Android binding) for render and text. Port `PDFIncrementalEditor` for writes, since it is pure logic | 🔁 |
| PencilKit drawing on PDFs | Jetpack Ink (`androidx.ink`) for low-latency stylus and finger ink. Serialize to the same PDF annotations | 🔁 |
| Apple Pencil Scribble lookup (`PencilIntent`, `ScribbleLookup`) | Stylus gestures via `MotionEvent.TOOL_TYPE_STYLUS` and the stylus button. Circle or underline triggers lookup | 🔁 |
| PDF text repair OCR (Vision) | ML Kit Text Recognition v2 (bundled Chinese/Japanese/Latin models) | 🔁 |
| `NaturalLanguage` tokenization in Semantics / HighlightPassages | ICU `BreakIterator` (android.icu) + the ported English morphology tables | 🔁 |
| In-app browser: tabs, tab overview, address bar, folders, rules, dark mode, PDF/ebook download | WebView per tab (pooled), `WebSettingsCompat.setAlgorithmicDarkeningAllowed`, `DownloadListener` | ✅ |
| Content-blocking ad blocker (`WKContentRuleList`) | No platform equivalent: compile the same rule JSON into a domain trie plus regex matcher, block in `shouldInterceptRequest`, inject cosmetic CSS. **Highest-risk subsystem for performance** | 🔁 |
| Browser home bento, pins, video wallpaper, wallpaper editor | Compose + Media3 for the mp4 loops, Photo Picker | ✅ |
| Article import + Tiptap editor | Same `editor.html` in WebView | ✅ |
| Review: timeline (Charts), sessions, exercises, cat and meadow scenes | Compose Canvas charts (or Vico), Compose animation for the cat frames | ✅ |
| Vocabulary level test | Compose | ✅ |
| Saved-words Home Screen widget (WidgetKit) | Jetpack Glance widget fed by the same snapshot | ✅ |
| Share extension (URL, PDF, EPUB) | `ACTION_SEND` / `ACTION_VIEW` intent filters straight into the app; no extension process | 🔁 |
| Shortcuts 保存词汇 (`SaveWordIntent`) | App shortcut + Quick Settings tile that opens a compact save-word sheet; `ACTION_PROCESS_TEXT` handler | 🔁 |
| Shortcuts 猫忆查 screenshot (`ScreenAnnotationIntent`) | **`ACTION_PROCESS_TEXT`** puts 猫忆查 in every app's text-selection menu, which is more direct than a screenshot. For non-selectable text, share a screenshot (image `ACTION_SEND`) to the existing screen-annotation endpoint | 🔁 |
| StoreKit membership | Google Play Billing (needs a server endpoint; see §6) | 🔁 |
| Account avatar (PhotosUI) | Photo Picker | ✅ |
| iPad layouts | Tablets, foldables and desktop windowing via M3 adaptive (`NavigationSuiteScaffold`, `ListDetailPaneScaffold`, window size classes) | ✅ |
| Mac Catalyst, Back Tap / Action button setup guide, Shortcuts iCloud link, App Store receipts | — | ⛔ |

## 3. Design system: M3E with Leximory's identity

Write `apps/leximory-android/DESIGN.md` as the counterpart to the iOS file. The rule carries over: **the platform owns the chrome, and Leximory owns paper, ink and type.**

- **Theme.** `MaterialExpressiveTheme` with `MotionScheme.expressive()`. Ordinary UI uses an M3 color scheme: dynamic color (Material You) on Android 12+, otherwise a scheme generated from sage `#5A715A`. This mirrors iOS using system semantic colors for ordinary UI. Reading surfaces, covers, highlights, membership artwork and Home cards keep the fixed `paper / reading-ink / shell / cover / border` tokens from `DESIGN.md`, for light and dark.
- **M3E components.**
  - Navigation: `FlexibleBottomAppBar` / `NavigationSuiteScaffold`, with `WideNavigationRail` on expanded widths.
  - Reader and browser tools: `HorizontalFloatingToolbar` with a FAB.
  - Option sets: `ButtonGroup` and connected toggle buttons (reading options, plan picker).
  - Loading: `LoadingIndicator` with its morphing shapes, in place of spinners.
  - Long-press affordances: split buttons.
  - Large titles: `LargeFlexibleTopAppBar`, for the display-title behavior that collapses to the 22 pt toolbar title.
  - Visual detail: shape morphing on press, and the expressive shape scale for cards and pills.
- **Type.** Compose `FontFamily` cannot chain per-script fallback, so build `android.graphics.Typeface.CustomFallbackBuilder` (API 29+) families: Urbanist→Leximory Hei, EB Garamond→寒蝉端黑宋, Garamond→吉祥宋. Expose them as a `LeximoryTypography` of M3 `TextStyle`s per role (interface/display/prose/annotation/address). The 120% 吉祥宋 and 85% CJK-in-address scalings need a span pass (`RelativeSizeSpan` per script run). Write it once in `:design` and test it with screenshot tests. Font scale replaces Dynamic Type.
- **Rules that carry over verbatim:** failure handling (no error labels in content, retry silently, notify only when the user must act), no infrastructure UI, editing buttons disabled rather than hidden, prose flowing to the bottom edge with edge-to-edge insets, and annotations that highlight on touch-down and open on touch-up.

## 4. Architecture

```
apps/leximory-android/            Gradle (Kotlin DSL, version catalog), not a pnpm workspace member
  app/                            Compose UI, navigation, DI (Hilt), feature packages
  core/                           pure Kotlin/JVM: API client, models, sync, PDF editor, review, vocabulary check
  core-android/                   Room store, WorkManager, connectivity, Keystore, Media3 glue
  semantics/                      pure Kotlin port of LeximorySemantics + resources
  design/                         theme, typography, tokens, shared M3E components
  reader-web/                     WebView bridges: epub, editor, defuddle, ad-block engine
  widget/                         Glance widget
  baselineprofile/, benchmark/
```

- **Client.** Generate from `openapi.json` with openapi-generator `kotlin` (`jvm-ktor` or `jvm-okhttp4` + kotlinx.serialization). Hand-write the streaming endpoints (definitions, review updates) on OkHttp, as Swift does. Add a Gradle `checkOpenApi` task that fails the build when the spec drifts from `@repo/api`, alongside `pnpm --filter @repo/api check`.
- **State.** One ViewModel per screen with `StateFlow` (the equivalent of `@Observable` models). Kotlin coroutines `Flow` replaces `AsyncThrowingStream`.
- **Turbo integration.** Add a thin `package.json` with `check-types` → `./gradlew lint test` so `turbo check-types` covers Android.
- **Keep `core/` free of Android dependencies** so it can become a Kotlin Multiplatform module later. KMP sharing with iOS is out of scope.
- **minSdk 29** (Android 10), needed for `CustomFallbackBuilder` and modern WebView APIs. Target the latest SDK.

## 5. Phases

Each phase starts by porting that area's Swift tests to JUnit/Robolectric/Compose UI tests.

| # | Phase | Scope | Weeks* |
| --- | --- | --- | ---: |
| 0 | Foundations | Decisions in §7, Gradle skeleton, CI, codegen, auth, `:design` (theme, fonts, typography span pass), screenshot-test harness (Roborazzi), Android `DESIGN.md` and `AGENTS.md` | 1 |
| 1 | Core | API client, Room store, mutation retry, connectivity, definition streaming, resumable TUS upload, PDF incremental editor, PDF notes sync, review/vocabulary-check models, Semantics port; MockWebServer loopback tests (the iOS transport rule) | 2 |
| 2 | Shell & account | Adaptive navigation, catalog, account, guest mode, settings, deletion, avatar, vocabulary level test, allowance-exhausted notices | 1.5 |
| 3 | Reader | Article reader (TextView engine, annotations, ruby, Japanese), definition tray, vocabulary editor, audio, EPUB bridge, PDF reader + ink + notes + outline + OCR repair, export | 3.5 |
| 4 | Browser | Tab workspace, address bar typography, ad-block engine + benchmarks, dark mode, semantic selection, home bento/pins/wallpaper, folders, import (URL/ebook/PDF), Tiptap editor | 2.5 |
| 5 | Review | Timeline + chart, session, exercises, cat/meadow scenes | 1.5 |
| 6 | Membership & system entry points | Play Billing + server endpoint, Glance widget, share intents, PROCESS_TEXT 猫忆查, save-word tile/shortcut | 1.5 |
| 7 | Hardening & release | Phone/tablet/foldable, dark, font scale 200%, TalkBack, offline matrix, Baseline Profiles, APK/AAB size (Play Asset Delivery for fonts and ad-block lists), Play Console listing, internal → closed testing | 2 |
| | **Total** | | **~15 weeks** |

\*Calendar weeks with Claude Code writing the implementation and one engineer directing, reviewing and testing on devices. Phases 3–5 can overlap once Phase 2 lands. With two parallel agent sessions on separate worktrees, plan **about 10–12 weeks**. A senior Android engineer working without an agent would need about **6–8 months**, at roughly 400 reviewed LOC a day over 55k LOC plus design and QA.

The critical path runs through Phase 1 (Core), then the reader text engine, then the ad-block engine. Prototype the TextView reader and the ad-block matcher in week 1 as spikes, since they are the two places where Android lacks an iOS primitive.

## 6. Server and hosted-resource work

Per the root `AGENTS.md`, list setup steps, verify the target read-only, make the build fail when a dependency is missing, and keep DB changes behind explicit authorization.

1. **Google Play purchases.** Add `POST /api/mobile/v1/account/google-purchase` (the `apple-transaction` analog) to `@repo/api`. Verify through the Play Developer API (`purchases.subscriptionsv2`) and acknowledge the purchase. Add a Real-Time Developer Notifications (Pub/Sub push) route for renewals and revocations. Entitlement storage probably needs a purchase-token column or table. **That is a schema change and needs your authorization; it is not made directly.**
2. **Hosted setup.** Play Console app, service account with the Android Publisher API, Pub/Sub topic and subscription, and an `@repo/env` variable for the service-account key. Add a read-only `check:play-billing` script that runs in the Vercel build outside Turbo caching, like `check:ebook-storage`.
3. **Deep links.** `/.well-known/assetlinks.json` on the web domain for Android App Links (the `leximory://browse` and article-link flows).
4. Everything else, including uploads, quotas, the screen-annotation model allowlist and Shortcuts endpoints, is reused unchanged.

## 7. Decisions needed before Phase 0

1. **Distribution channel.** Google Play only, or also Chinese Android stores (Huawei AppGallery, Xiaomi, OPPO/vivo) where Google Play services are absent? Non-Play builds cannot use Play Billing and need a payment fallback, such as the existing web checkout (`account/checkout`) where store policy allows. Use bundled ML Kit models, not the Play services variants, in every build. This decision adds about 1–1.5 weeks if both flavors ship.
2. **Play Billing vs external checkout** for Play builds: user-choice billing where eligible, or Play Billing only.
3. **PDF engine.** Recommended: PDFium + the ported `PDFIncrementalEditor`. The alternative is `androidx.pdf`, which is simpler but less capable and needs a higher minSdk.
4. **minSdk 29.** Confirm against your audience's device mix. Going lower costs the per-script font fallback.

## 8. Risks

| Risk | Mitigation |
| --- | --- |
| Reader text engine: ruby, mixed-script sizing and in-place edits without a TextKit 2 equivalent | Week-1 spike on the long-reader and Japanese fixtures. Fall back to a custom `StaticLayout` renderer for ruby-heavy blocks |
| Ad blocking via `shouldInterceptRequest` adds per-request latency | Precompiled matcher in assets, benchmarked under 0.1 ms per request; cosmetic rules by CSS injection |
| Selection UX differs across OEM skins | Test on Pixel, Samsung One UI and a Chinese OEM ROM; never replace platform selection |
| Bundle size: ~110 MB of resources | AAB + Play Asset Delivery for fonts and filter lists; subset CJK fonts as iOS does |
| Background WebView, audio and process death | `SavedStateHandle`, Media3 session, and tests that restore the reader position after process death |
| Parity drift while iOS keeps shipping | Treat Swift tests and the OpenAPI spec as the contract. A CI job flags iOS feature PRs without an Android parity issue |

## 9. Token and cost estimate (Claude Code)

Agentic coding cost is dominated by prompt-cache reads, because each turn re-reads the working context. Planning figures per 1k LOC of finished, tested Kotlin, including reading the Swift source, writing, compiling, testing and fixing:

- ~12M cache-read input tokens
- ~1M cache-write / uncached input tokens
- ~120k output tokens

For 55k LOC, with a 1.5× multiplier for design iteration, emulator and screenshot verification, and rework:

| Bucket | Tokens | Opus 5.5 ($4 in / $20 out / $0.20 cache read / ~$5 cache write per MTok) | Sonnet 5.5 ($2 / $10 / $0.10 / ~$2.50) |
| --- | ---: | ---: | ---: |
| Cache reads | ~1.0 B | ~$200 | ~$100 |
| Cache writes + fresh input | ~80 M | ~$400 | ~$200 |
| Output | ~10 M | ~$200 | ~$100 |
| **Expected** | **~1.1 B processed** | **~$800** | **~$400** |
| Range | 0.7–2.0 B | $500–1,600 | $250–800 |

Notes:

- Prices are Anthropic API list prices. The cache-write rate assumes the standard 1.25× of input. On a Claude Max or Team plan, this usage counts against plan limits rather than billing per token. At this volume, expect to run into weekly limits several times over the ~15 weeks.
- About 70% of spend lands in Phases 3–4 (reader and browser).
- The high end of the range is driven by visual iteration loops (screenshots are image tokens) and by the two spike areas.
- A mixed approach, with Opus for the reader, browser, ad-block and design system and Sonnet for catalog, account, review and test porting, lands around **$550–650**.
- These are model-cost figures only. They exclude engineer time, devices, the $25 Play developer fee, and the Play Billing service fee (15% on subscriptions).

## 10. Definition of done

- Every row in §2 marked ✅/🔁 is implemented, and the ported tests pass in CI (`./gradlew test connectedCheck` on API 29 and the latest API).
- Screenshot suites cover compact, medium and expanded widths, light and dark, and font scale 1.0 and 2.0.
- Real-account, end-to-end verification on an authorized isolated deployment covers: 15 MB paid ebook import, Play purchase and renewal via license testers, 猫忆查 from another app's selection menu, and the widget update. Report it separately from the fixture test results.
- The handoff build runs in normal account mode, with no fixture launch arguments.
