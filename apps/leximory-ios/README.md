# Leximory on Apple platforms

## Import from the iOS share sheet

Share a PDF or EPUB from Files or another app, then tap Leximory in the app row (under More if needed). Leximory opens the existing book review with an editable title and folder. Signed-out readers open files up to 4.5 MB locally, as with the in-app picker. Signed-in readers can import files up to 4.5 MB on the free plan and up to 15 MB with an active paid subscription. Incoming files wait through account restoration and an open import draft, preserving the original filename and contents.

## Open web pages from the share sheet

Share a web page from Safari or another app, then tap Leximory in the app row. Leximory comes forward and opens the page in its browser; a shared Leximory article link opens the article natively for signed-in readers. The `LeximoryShare` extension accepts one web URL, hands it to the app as `leximory://browse?url=…`, and finishes without interface of its own. If iOS declines to bring the app forward, the extension keeps the page in the `group.com.leximory.reader` app group for a day and asks the reader to open Leximory, which then opens the page.

### Larger ebook uploads

When a free account tries to import or replace an ebook above 4.5 MB that fits within 15 MB, show one inline “升级” action that opens the existing membership sheet. Keep the file and draft so the reader can confirm the import or replacement after returning. Show size guidance alone for files over 15 MB. On the pricing page and in the membership sheet, list the limit alongside the other paid benefits.

### Exhausted AI allowances

Except for PDF contents generation, every request stopped by `quota_exceeded` shows the same `AllowanceExhaustedNotice` in place of its usual failure text: “本期 AI 注解额度已用完，N天后重置。” (or AI 朗读), with the reset worded as the 设定 allowance rows word it. A free account also gets the same single inline “升级” action, which opens the membership sheet. An upgrade retries the stopped request when the sheet closes. A paid account sees only the reset, and nothing offers 重试 while the allowance is empty. This applies to the lookup tray and its 参考 follow-up, 朗读全文 and saving a webpage’s full text (beside its folder, keeping the draft). PDF contents generation handles availability silently as specified in DESIGN.md. Ebook preannotation pauses and says so once per open book in the reader's top notice. Guests see how many free lookups they had and 登录后继续查词. The shortcut gives the same sentence and points free accounts to 设定.

In the Supabase dashboard, open **Storage → Buckets**. Create `mobile-ebook-uploads` or choose **Edit bucket** from its menu. Turn off **Public bucket**, turn on **Restrict file size** and enter **15 MB**, and restrict MIME types to `application/pdf` and `application/epub+zip`. Keep client Storage policies from granting direct access to the bucket. The project's global limit and the existing `user-files` bucket must accommodate files of at least 15,000,000 bytes. [Supabase bucket setup](https://supabase.com/docs/guides/storage/buckets/creating-buckets)

Run `pnpm --dir apps/leximory run check:ebook-storage` to check both buckets using the app's configured Supabase project. The command is read-only by default and prints the fields to fix. With explicit authorization, run `pnpm --dir apps/leximory run check:ebook-storage --apply` to create or correct the staging bucket through the Storage API. This sets its limit to exactly 15,000,000 bytes for compatibility with earlier API deployments and verifies the resulting settings.

Vercel builds run the read-only check before compiling. Keep **Automatically expose System Environment Variables** enabled for the Vercel project. The Turbo task runs the check even when the build is cached. Verify a real 15,000,000-byte import and replacement with an active paid account in an authorized, isolated deployment before release. The bucket check validates configuration. A completed import and replacement establish that the phone-to-Storage transfer and publication both work. [Vercel system environment variables](https://vercel.com/docs/environment-variables/system-environment-variables)

iOS sends large files directly to Supabase in a signed TUS session. The mobile API checks paid access and ownership at grant issuance and publication, then verifies the size, digest, and file signature. A replacement is tied to the ebook version it started from. Its request expires three hours after file selection. The web and iOS save paths upload replacements to immutable objects and atomically switch the active ebook pointer in Redis. Readers use that pointer to load the file and hide locations from the previous edition while keeping bookmark excerpts. Keep these pointer keys persistent. The Inngest task `clean-mobile-ebook-uploads` removes completed staging objects after 48 hours. Account deletion blocks new grants, waits for outstanding signed uploads to expire, and removes that account's staged files before reporting completion. [Supabase resumable uploads](https://supabase.com/docs/guides/storage/uploads/resumable-uploads) · [Supabase file limits](https://supabase.com/docs/guides/storage/uploads/file-limits)

## Save a word with Shortcuts

In Apple's Shortcuts app, open Leximory and choose 保存词汇. Run it to enter a word. Jev identifies its supported language, Leximory generates the definition, and the word is saved to that language's personal vocabulary warehouse. The action reports progress to Shortcuts; iOS controls whether a running indicator appears. The result displays the annotation with Markdown formatting, including available etymology and cognates. The snippet uses system fonts for all languages and leaves its background to iOS. The annotation comes back in the save response without a second API request. The action also returns Markdown text for subsequent shortcut actions. You can pass text into 词语 from another action.

Sign in to Leximory first. The shortcut runs without opening the app and requires an unlocked device and an internet connection. Existing AI quotas apply. Unresolved languages and failed lookups do not save a word. This requires the mobile API containing `/shortcuts/words` to be deployed alongside the app.

The two Shortcuts endpoints defer the library lookup and vocabulary save with Next.js `after()`. They return the generated annotation first and make up to three save attempts with the same mutation identity. The 保存词汇 endpoint also records a completion receipt after saving.

The web app defines copy, colors, typography and product actions. Use native navigation, selection menus, sheets and popovers. Keep implementation details out of the interface. App-authored Chinese uses Chinese punctuation; imported text keeps its original punctuation.

## Set up 猫忆查 in Shortcuts

In Leximory, open **设定 → 随时随地猫忆查** to get the shortcut and see how to run it. On the first run, Leximory asks for permission before sending the screenshot. You can revoke that permission on the same page. 猫忆查 explains the visible selection using the surrounding text and saves the annotation to the vocabulary store for its language. The action displays the headword and annotation in a native snippet and returns Markdown to the shortcut. Leximory requests zero-data-retention routing for the screenshot and discards it after processing.

### Publish the shortcut

1. On a device with the new Leximory build, create a shortcut named **猫忆查**.
2. Add **Take Screenshot**, then add Leximory's **猫忆查** action. If the **截图** parameter is empty, touch and hold it and choose the first action's screenshot output.
3. When publishing a replacement, choose **Copy iCloud Link** in Shortcuts. Update `LEXIMORY_SCREEN_ANNOTATION_SHORTCUT_URL` in the Leximory target's base settings in `project.yml`. With an empty setting, the account sheet links to the manual setup in Shortcuts. [Share shortcuts on iPhone or iPad](https://support.apple.com/guide/shortcuts/share-shortcuts-apdf01f8c054/ios)
4. On iPad, add the shortcut to the Home Screen and drag its icon to the Dock. On iPhone, assign it to Back Tap or the Action button. Try it with active text selection in Safari and a second app. Check that the headword and its contextual definition match 猫忆查. The system decides whether to show a progress indicator. [iPad Dock gestures](https://support.apple.com/en-gb/guide/ipad/ipad619935ea/27/ipados/27) · [Back Tap setup](https://support.apple.com/guide/shortcuts/run-shortcuts-tapping-iphone-apd897693606/ios)

### Verify the deployment

Deploy the mobile API with `POST /api/mobile/v1/shortcuts/screen-annotation` before distributing the iOS update. Set `AI_GATEWAY_API_KEY` in the Leximory Vercel project's target environment. If the project uses a model allowlist, allow `google/gemini-3.5-flash-lite` to read the screenshot, `typesafe-ai/jev` to identify the language from the extracted text, and `deepseek/deepseek-v4.1-flash-1214` for 猫忆查.

Run `pnpm --dir apps/leximory run check:screen-annotation-ai` with the target key to read the model catalog and verify gateway credentials. Vercel builds run this check outside Turbo caching. To verify live inference and the quota charge together, run the shortcut against an authorized staging account with a synthetic selection. Verify the selection and explanation on a full-size iPad screenshot and a phone screenshot. Confirm a single 0.6-point debit. The sampled screenshot lookups used about 2,770 total model tokens, approximately 2.35 times the 1,180 tokens of the standard 0.25-point definition call.

## Appearance

Ordinary app UI uses Apple's semantic colors: system backgrounds, grouped backgrounds and rows, primary/secondary labels, separators, and standard blue actions. This includes My Bookmarks, account settings, forms and sheets. Colors follow light/dark appearance and accessibility contrast. Reserve custom colors for reading themes, highlights, covers, membership artwork and Home cards. Preserve the original paper, shell, cover and border tokens for artwork and reading content. Apply native backgrounds explicitly to ordinary UI screens such as My Bookmarks and 设定; never neutralize shared artwork tokens to change a settings screen.

Covers retain the web's newspaper rules, artwork and identity-derived paper wash. Draw rules above the wash. Use the bundled monochrome Noto Emoji for cover artwork; prose keeps native emoji.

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

## Navigation and account state

Browser navigation uses a Safari-compatible identity and mobile content on iPhone, desktop content on iPad and Mac. Keywords use the selected search engine, defaulting to Bing; URLs open directly. Preserve webpage cookies and verification frames. Cross-site links load inside Leximory, including HTTPS universal links. External opening requires native confirmation. Terminal save/import failures use task-specific native alerts with recovery actions and preserve drafts on Cancel. First-load failures use `ContentUnavailableView`; invalid fields use form footers.

设定 and standalone 网页选项 offer 清除浏览数据 with destructive confirmation. Clear all browser history, remembered pages, cookies, and website storage, leaving an empty browser. Preserve Leximory account data, bookmarks, vocabulary, and website library choices.

Vocabulary saves use the saved resource’s folder, then a configured website folder, then the respective language warehouse. Never resolve language when authorized resource or folder metadata supplies it. Do not trust webpage language declarations or Defuddle language metadata. Remove the destination selector from the definition tray. New website navigation evaluates its own rules. The article import switch 本网站总是存于此文件夹 also governs vocabulary routing and future import preselection; future imports still show review.

The browser fills its safe areas with the webpage’s theme color, falling back to WebKit’s page background. Track color changes without shifting the webpage or controls.

iPhone and iPad use one browser workspace with no navigation tabs. Fresh launches show Home without opening a URL; returning to an existing session preserves the current resource. Back and Forward share a sequential history across Home, My Bookmarks, websites, articles, and ebooks. Folder expansion, dialogs, and page turns do not create history entries. Restore destination state on return and replace the forward branch after a new visit.

Keep a compact translucent bottom bar with resource identity, Back, Forward, Home, and More. Hide unavailable Back/Forward actions and hide Home while already on Home. Keep this bar outside the content navigation container so resource views cannot cover it. Websites have a separate magic-colored save button. Native WebKit gestures work within webpages; screen-edge and address-bar gestures cross resource boundaries without stealing ebook page turns. Keep reading content through the bottom edge and accommodate audio and ebook controls above the bar. Keep EPUB/PDF contents, bookmark, settings, and pagination controls at the top of the reader; omit their redundant return button inside the browser workspace. Article audio belongs at the top too. Articles do not offer sharing controls; ebooks offer 导出电子书 in More. More contains current-resource actions, then 文章注释队列 and 设定; preferences and destination shortcuts stay out of it. System sheets may cover the bar.

Home pairs three borderless frosted bento cells for saved vocabulary, Pins, and Recents with four action tiles with soft mesh gradients and a halo of color. The heatmap fits week columns to the panel’s width and scales their squares to the available height. Pins wrap into centered rows. Recents show a resource icon or favicon, title and folder or domain. The four colored action cards animate into their compact address controls. See DESIGN.md for details.

My Bookmarks is capped at the 640 pt article measure. Resource icons use the text’s saved emoji in the bundled monochrome face, with a resource symbol only when no emoji is available. My Bookmarks uses native grouped rows with inline expandable folders and indented resources. Folder and library names use 17 pt editorial type; child resource titles use 16 pt editorial type, with smaller muted metadata. Recent reading belongs only on Home. Keep archive categorization, native context menus, and folder creation/renaming. App-authored UI calls libraries 文件夹. Keep folders language-specific, with outlined folder icons and muted, spatially separated metadata. Use native DisclosureGroup appearance and default accordion animation. Do not use dot separators as a substitute for hierarchy. 设定 opens from More as a sheet over the current resource and never enters Back/Forward history.

Scope cached content and recent reading to the account and library. On a library switch, show that library's cache or loading scene immediately. Superseded requests cannot replace it. Show cached content before refreshing; see [offline storage](../../docs/native-ios/offline-sync.md).

Handle downloading, caching, synchronization and recovery automatically. Preserve editing actions and disable them when unavailable. Failures with automatic recovery must not notify the user. Keep cached content and drafts while retrying in the background. Notify only when the user must act or their requested action remains unresolved after recovery is exhausted. Feedback must belong to the affected control or a deliberately designed page state, never unexplained error labels inserted into normal content. Reserve modal alerts for decisions that require an interruption. Treat first-load, cached, pagination, and mutation failures separately.

Use the lawn and cat together for spacious loading scenes, at 80% width up to 560 pt and constrained by height. Compact loading states use standard spinners. Respect Reduce Motion and inactive scenes.

## Reading and learning

EPUB selection uses WebKit gestures, handles, and the system edit menu. Leximory adds learning actions and reads the selected range. See [Reading and ebooks](../../docs/native-ios/design/reading.md) for selection, typography, and annotation details.

Static annotations highlight on touch-down and open on touch-up, anchored to the selected line. Use a native fitted popover on iPhone and iPad, with a maximum 400 pt measure and 24 pt insets. Keep actions below the definition. Annotated words in articles and ebooks use thin, yellow-green underlines fitted to each line.

Dynamic definitions overlay the reader in a top-anchored card. Content determines height, capped at 78% of the viewport. Use 36 pt corners and the web's drawer easing. Drag upward or tap outside to dismiss; downward dragging resists. Streaming must preserve the reading viewport and offset.

Annotation content uses prose typography, bold headwords and muted 释义/语源/同源词 labels. Defaults are 16 pt phone/17 pt iPad body and 20/22 pt headwords. Keep bookmark and editing actions; omit the external dictionary action. Dictionary links in saved-vocabulary details open inside the Leximory browser and return through workspace history. UIKit-hosted annotation popovers receive the workspace explicitly; standalone annotations present the internal browser. Saved definitions reopen for editing with the canonical 词条、释义、语源、同源词 fields.

Dynamic lookup opens the tray immediately with a spinner and 正在理解语境; language resolution stays inside the same loading state. The spinner and its label both use semantic secondary-label color in light and dark appearance. Spinner labels omit ellipses. The shared save control moves from a spinner while saving to a checkmark confirmation, then to editing, at full contrast throughout. The symbol swaps with the native replace effect and the button swells and settles with a light spring in step with the success haptic; Reduce Motion swaps symbols immediately without the swell. An unconfirmed save keeps its spinner while it retries silently with the same request ID. If recovery runs out, saving becomes available again with a short note beneath it, and tapping again replays the same request, so a word is never saved twice. Dynamic annotations stream 释义、语源 and 同源词 in order, retaining visible content during background recovery until the replacement completes. Supported iPhones provide soft taps on visible text growth, at most once every 120 ms, and a distinct confirmation on successful vocabulary or ebook-highlight saves; there is no lookup-completion tap. Background recovery and replayed text produce no haptics. Browser destinations align with the prose in muted text, without a destination selector. Omit implementation explanations and empty website-setting sections.

Audio playback uses a compact glass capsule, at most 420 pt wide, with playback, title, elapsed time, scrubbing and dismissal. Allow scrolling past the last prose line beneath it. Seek on scrub release.

## Ebooks

EPUB currently uses bundled epub.js; PDF uses PDFKit. EPUB reading options offer 白纸、灰纸、暖纸、米纸 as diagonally split circular previews of their light and dark variants. Theme names are for VoiceOver only; omit visible captions and automatic-switch explanations. Remember the selected theme and follow system appearance; color changes preserve pagination. Preserve CFI positions, private bookmarks, selection context, authorization and quotas. Ebook bookmark content is not the complete book text.

A center tap toggles controls without reflow. The address bar shows the book title. Use separate circular glass buttons for contents, bookmarks and settings, with 44 pt touch targets; a back button appears only when the reader stands alone outside the browser workspace. Page labels use 15 pt interface text. EPUB labels include chapter and page; PDF labels give page X of Y.

Empty outer gutter taps turn one page in reading order without animation. Swipes use flat, interruptible slides that track the finger and ease into completion or cancellation. Forward turns move the current page away; backward turns bring the previous page over it. The underneath page moves a short distance with proportional shading. Visible text stays stable throughout motion. Preserve the left-edge back gesture and Reduce Motion.

See the [EPUB layout reference](../../docs/native-ios/design/reading.md#ebooks) for responsive typography, vertical Japanese pages, and reading-position behavior.

PDFs scroll vertically and offer fit-page/fit-width. PDF content runs edge to edge behind floating controls; EPUB prose reserves room above for the controls and a small margin above the address bar (see the [reading reference](../../docs/native-ios/design/reading.md#ebooks)). Contents, bookmarks and settings use paper popovers on iPad and fitted sheets on phone. Short lists fit their content; long lists scroll. Dismiss outside or with the system gesture.

Bookmarks use spaced quote cards with chapter names or PDF page numbers. Show and highlight saves immediately, then reconcile the result. Failed saves remove the pending bookmark and announce a brief error. Reading-position sync failures stay silent.

## Importing and vocabulary

Remove the corpus entrypoint and destination shortcuts from More. Saved definitions remain accessible through reading and annotation controls. Website import runs bundled Defuddle in an isolated world inside the loaded page. The native review offers 导入并预注释全文 by default, or 存为链接书签; both show an editable title, folder selection, and 本网站总是存于此文件夹. Full-text mode embeds the visual 编辑全文 editor directly in the import review, with formatting controls and no separate edit mode. Changes stay in the import draft and Import uses the latest editor content. Apply the web’s Markdown-link regex before parsing, preserve visible labels, and omit all link/image URL attributes from rendered runs. The editor exposes the complete source immediately. Preserve paragraphs, heading levels, nested lists, quotes, code, and table cells with Leximory faces. Preview H1–H6 use 24, 22, 20, 19, 18, and 17 pt respectively, scaling with the 17 pt body through Dynamic Type. Images display their captions without remote fetching. Use the shared native folder selector and one primary action. Full-text import opens the article immediately while annotations prepare.

Ebook import starts with the native EPUB/PDF picker and one review sheet with a directly editable book name and folder, then opens the reader. Read embedded EPUB/PDF metadata and a bounded excerpt locally. Fill the title immediately from metadata, falling back to the filename. Independently request a title suggestion using existing ebook naming conventions and a Jev folder suggestion using content language, subject and existing books. The server supplies every owned, non-archived, non-warehouse folder and independently samples up to six recent ebook names from each, without a candidate cap or a shared sampling limit. Uncertain suggestions leave the manual choice available; AI failures stay silent. Each arriving value crossfades over 180 ms; Reduce Motion applies values immediately. Focusing or editing the name cancels title autofill; opening or changing the folder cancels folder autofill. These decisions are independent and late responses never overwrite user input. Submission and dismissal stop all autofill. Never wait for AI before allowing a valid import. Ebook imports and replacements follow the same subscription limits. Cancellation creates nothing; failures retain selection. Prevent resubmission when a mutation result cannot be confirmed. The mobile API containing `/ebooks/import-suggestion` must be deployed with the app for AI suggestions; existing imports and local metadata remain available without it.

Track article annotation activity across destinations and foreground sessions. More shows a small dot for pending work and a numbered badge for newly ready articles not yet opened. Opening the menu does not acknowledge completion. Opening the article does. Reveal newly completed highlights across the visible text without changing reading position; respect Reduce Motion.

The standalone vocabulary collection is retired. Saved definitions remain available in reading and review; do not add a separate vocabulary destination.

## Verification

Check phone and iPad widths, portrait/landscape, dark appearance, long titles and Dynamic Type. Verify selection, bookmarks, real horizontal and Japanese books, and supported offline actions. Mac Catalyst also needs keyboard, resizing and lifecycle checks. Fixtures are for automated verification; hand off the real app in normal account mode. Database mutations and device installation require authorization.

### Mac Catalyst sign-in

Build Catalyst with an Apple development team and automatic provisioning enabled. `LeximoryMac.entitlements` gives the Mac app its own Keychain access group. A development signature without this entitlement cannot save the Supabase session, so successful password authentication is followed by the generic 登录未成功 message. Do not use an unsigned Catalyst build to verify real-account sign-in.

After generating the project, select your development team in Xcode once; `pnpm ios:project` (or `scripts/generate-project.sh`) remembers it in the ignored `.development-team` file and applies it to every target on later regenerations. Set `DEVELOPMENT_TEAM` to override it. For command-line builds, pass `DEVELOPMENT_TEAM=<your-team-id>` and `-allowProvisioningUpdates` to `xcodebuild`. When using the current SDK on macOS 26, also pass `MACOSX_DEPLOYMENT_TARGET=26.0`. Run the focused `LeximoryTests/AccountSessionTests` test on the Mac Catalyst destination to verify saving and reopening a dummy Keychain value without accessing an account.

## 设定 and Account

More → 设定 opens one settings sheet over whatever is open, for guests and signed-in readers; it never enters Back/Forward history. It follows the iOS Settings app, with a colored symbol tile on every row: the account card (or 登录 Leximory), then the plan and the available AI 注解 and AI 朗读 allowances, English accent, 随时随地猫忆查 and (on iPad) 圈选查词, search engine and Home wallpaper, 网页广告拦截, and 清除浏览数据 last. The account card opens 账号, modeled on the Apple Account page: photo, name, sign-in details, sign-out and deletion. See [Import, vocabulary, and account](../../docs/native-ios/design/import-and-account.md#设定-and-account).

Account uses authenticated mobile account endpoints. Show the available allowance as a percentage; keep fractional usage in the API and quota accounting. The activity calendar, heatmap and passkeys are not part of native Account. Plan comparison opens in a native sheet and checkout uses the existing billing service. Account summaries are cached within the account's reading store; editing stays visible and is disabled offline.

In a Debug simulator build, `--fixtures` opens the regular workspace with local sample folders and books. Open My Bookmarks or add `--workspace-open workspace-pdf`, `--workspace-open workspace-epub`, or `--workspace-open workspace-japanese` to start in a book. The bundled PDF supports local contents generation, undo, and redo. Add `--pdf-outline-failure-fixture` to exercise retry. The smaller `--browser-workspace-fixtures` dataset uses the same workspace and readers.

`--account-fixtures` previews 设定 without live data; account mutations are disabled in this preview. `AccountUITests` checks allowance values, the plan and edit sheets, and sign-out confirmation, then relaunches the app in normal account mode. Workspace fixtures have no account, so More → 设定 opens it as a guest.

## 注解词汇难度

**设定 → 注解词汇难度** tells pre-annotation how hard a word should be before it is worth marking, separately for English, French and Japanese. The level steers the model's choices rather than filtering words, so it shifts density without guaranteeing which words are marked. Each language shows a sample paragraph set as the reader sets it, with the annotation underline under words rarer than the level; its ranked words sit about one slider step apart, so every step moves an underline. The page also shows the level and, once measured, a slider with one stop per level from the lowest to 接近母语者. The check places the thumb; moving it saves that level's centre in place of the measured vocabulary (adjustment 0), and the next check measures afresh. Rows saved by earlier builds with a stepped adjustment are read as vocabulary × 1.6^−adjustment. The sample paragraph and the annotation prompt both use the level's centre, so every reader at one level sees the same underlines and gets the same prompt line. Untested languages keep the levels the prompts assumed before (英语四级, 法语 A2–B1, 日语 N3).

The check shows one word at a time with 认识 and 不认识. About one prompt in five is a made-up word, and claims of knowing a word near or above the running estimate are followed by a four-way meaning question (up to eight). Both feed a guessing correction. No two options share a character of meaning. Words are chosen near the running estimate, starting easy, and the check stops after 16–30 real words once the estimate settles. 先到这里 gives a result after 10. Every answer is saved as a draft in the reading store, so closing the sheet resumes later. The cat's run across the loading lawn is the progress. A finished result shows at once. The outbox in `MobileClient` sends it, and `NativeSync` retries on foregrounding and reconnection without notifying the reader. Already annotated passages keep their annotations; the level applies to new EPUB passages, article imports, webpage annotation and review stories. Single-word lookups ignore it.

The word bank (`App/Resources/VocabularyLevel/vocabulary-bank.json`, mirrored to `apps/leximory/server/ai/vocabulary-bank.json`) is generated by `scripts/make-vocabulary-bank.py` from hand-picked headwords with Chinese glosses and made-up words, ranked with wordfreq. The level cut-offs were calibrated against sampled 高考, 四级, 六级, GRE and JLPT words; see the script. Japanese headwords avoid kanji words a Chinese reader could decode on sight, and French ones avoid English look-alikes, since annotation skips both. `server/ai/reader-level.ts` turns the stored level into the prompt's reader line: the level's name, four bank headwords readers at that level mostly know, four they mostly don't, and which side to annotate.

### Database setup

Run once in the Supabase SQL editor before deploying the API:

```sql
begin;
create table public.vocabulary_levels (
    user_id uuid not null references auth.users(id) on delete cascade,
    lang text not null check (lang in ('en', 'fr', 'ja')),
    vocabulary_size integer not null check (vocabulary_size between 0 and 60000),
    adjustment smallint not null default 0 check (adjustment between -2 and 2),
    test_version smallint not null check (test_version > 0),
    responses jsonb not null default '[]'::jsonb check (jsonb_typeof(responses) = 'array'),
    tested_at timestamptz not null default now(),
    updated_at timestamptz not null default now(),
    primary key (user_id, lang)
);
alter table public.vocabulary_levels enable row level security;
revoke all on table public.vocabulary_levels from public, anon, authenticated;
grant select, insert, update, delete on table public.vocabulary_levels to service_role;
commit;
```

`pnpm --dir apps/leximory run check:vocabulary-levels` reads the table's columns without writing. Vercel builds run it outside Turbo caching and fail when the table is missing. Verify a real save with an authorized staging account: finish a check, confirm the row, then import an article and confirm the annotation density follows the level.

## Editing and removal

Open an article or ebook, then choose 更多 → 编辑. The edit sheet contains title, individually editable tags, cover emoji, article editing, and text deletion. Existing ebooks also offer file replacement; articles never offer ebook attachment. Save failures appear beside Save with retry or reload, and file/deletion failures stay with their affected controls. Article editing uses the web's Tiptap and Markdown conversion in a local, nonpersistent WebKit editor, with a compact formatting toolbar. It preserves Leximory annotations, audio sections, and small caps. Tables, images, and raw HTML remain intact as inert visual blocks while surrounding prose is edited. Scripts, network requests, links, and remote images cannot run in the editor. The import review uses the same visual editor.

In the review timeline, open a word and choose 删除词汇. Deletion requires confirmation and respects protected welcome words. Offline editing controls remain visible and disabled. Confirmed changes update the account cache and remove stale entries from browser history, recent reading, home pins, and review counts. Ebook file changes reset positions while preserving excerpt text.

The new management API must be deployed with the app. It authenticates bearer tokens, requires folder ownership, rejects bookmark resources and shadow content folders, checks edit revisions and file limits/signatures, and serializes native text mutations. File changes retain the old bytes for rollback if storage cleanup or metadata publication fails. No schema migration is needed. Rebuild the editor bundle after changing the web serializer or editor dependencies with `node apps/leximory-ios/scripts/bundle-editor.mjs`; `--check` verifies it is current.

## Home pins

Pins appear from local storage immediately and sync per account and API origin. Guest webpage pins move into the next signed-in account once, with a persisted handoff that survives offline use or interrupted sign-in. Existing account names and order win on overlapping destinations; new guest pins append. Independent field edits merge, queued changes survive retries, and deletion wins over stale edits. Duplicate destinations appear once. Local ebook shortcuts stay local. Account deletion clears its unfinished handoff without touching other accounts or new guest pins.

## Browser ad blocking

设定 → 网页广告拦截 is a switch, with the open webpage's own site switch beneath it, and each applies at once; the open webpage picks it up on its next load. The webpage options sheet keeps changes until confirmation, and applying a change to the current page explicitly offers a reload; form results apply it on a later navigation. Blocking starts enabled, and website exceptions match the displayed hostname exactly. Clearing browsing data removes exceptions and preserves the global switch. Ebook, editor, and authentication web views are unaffected.

The app bundles native WebKit rules converted from pinned EasyList and EasyPrivacy snapshots. No runtime rule download or executable filter engine is included. Filter attribution and the CC BY-SA 3.0 license are in `App/Resources/Browser/AdBlocking/`.

Check source and artifact hashes offline with `python3 apps/leximory-ios/scripts/prepare-browser-ad-rules.py --check`. To reproduce conversion, build `ConverterTool` from SafariConverterLib commit `7a2e93f0afa70479cc59985f332025236c3f0c39` using its committed package resolution, then pass `--check --converter /absolute/path/to/ConverterTool`. The release's standalone binary omits its PublicSuffixList resource, so use the source-built executable with its adjacent resource bundle. `--refresh --converter ...` explicitly downloads new source snapshots and regenerates the bundle; review the manifest, licenses, and native tests before shipping changed rules.

## Browser dark mode

While the app is dark, a moon at the trailing end of the address pill switches 网页深色模式 for every webpage. It starts on and takes effect on the open page at once. Light pages are inverted, with photos, video and embeds inverted back. Line art (SVGs, mostly transparent images, gray mostly light images) inverts with the page, so a black logo stays legible. Pages already drawn dark, by design or because they follow the system appearance, stay as they are. Fixed dialogs and cookie notices are ignored when judging, because they close. The browser surroundings and the area past the page match the inverted page. The script runs from document start in its own content world, so pages cannot see it or its report. In light appearance the moon is hidden and pages show as they are.

## Home Screen widgets

Generate the project with `scripts/generate-project.sh`; the app embeds the `LeximoryWidgets` extension. Both targets use the `group.com.leximory.reader` App Group. For device builds, enable that group for both app identifiers under the selected development team. The extension includes its own bundled fonts and licenses.

Add Leximory → Saved words from the iOS widget gallery. Widget interface copy is English. EB Garamond and Urbanist match the native app. The widget uses the supplied light and dark mesh image assets. The square Saved words widget shows today's count; the medium widget groups the 30-day total and its caption on paper, with today's count and a white area chart on the colored field. Numeric transitions respect Reduce Motion. The Shanghai calendar day and 30-day window advance at midnight. Open the app while signed in to populate it. Counts refresh on foreground, reconnection and confirmed vocabulary changes. Widgets retain cached data without storing account credentials. Tapping Saved words opens Home.

`SavedWordsWidgetTests` covers calendar boundaries, midnight rollover and account isolation. `AnnotationPhoneticsTests` covers bracketed phonetics and ruby offsets. `SavedWordsWidgetRenderingTests` exports the production components in light, dark, narrow and larger-text layouts as test attachments.
