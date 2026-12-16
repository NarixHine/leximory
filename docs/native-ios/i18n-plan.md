# Internationalization plan for Leximory on Apple platforms

Revised 16 December 2026 from the code on `main`. This is a plan only. No code, prompt or hosted setting has been changed, and no database operation was run.

**Goal:** a reader in Taipei, Tokyo or London gets a Leximory as considered as the one a reader in Shanghai gets. Translated copy is not enough. Every place where the app assumes a Chinese reader has to be found and redesigned for the new reader. Section 1 is the inventory of those assumptions. Section 2 lists the decisions only you can make. Section 3 lists the technical decisions I have made and why.

## Summary

- **Languages:** add **Traditional Chinese (zh-Hant)**, **Japanese (ja)** and **English (en)**. Korean is the next wave. Release zh-Hant around week 6, and ja and en around week 12 (section 5).
- **Three axes, kept separate:**
  - **Interface language:** the copy the app shows.
  - **Explanation language:** the reader's own language. It sets the language of definitions and feedback, and also what is worth annotating, because a Chinese reader and an English reader find different words opaque.
  - **Content language:** what is being learned. Unchanged.
- **No database schema change.** Section 3.4 explains why. My earlier draft proposed five columns; that was unnecessary.
- **Simplified Chinese must not regress.** Every zh-Hans prompt and every zh-Hans interface string is locked by tests that require byte-for-byte equality with today's output.
- **Effort and cost:**
  - About 15 engineer-weeks of AI-assisted development, plus native copywriting and review.
  - One-time model inference of about 40 M tokens, roughly $50–200.
  - Running cost per definition rises 0–20%, about $0.21 → ≤ $0.25 per 1,000.

---

## 1. Where Leximory assumes a Chinese reader

The inventory comes from reading `apps/leximory-ios`, the mobile API (`apps/leximory/app/api/mobile`, `server/mobile`), the prompts (`lib/prompt`, `server/ai`, `@repo/service/prompts`) and the bundled assets. Each item is tagged with the section that handles it.

### 1.1 Interface copy

- **Volume.** 761 unique Chinese literals (1,043 occurrences, about 7,950 characters), all hard-coded. There are no `.xcstrings` or `.strings` files. `CFBundleDevelopmentRegion` is `zh_CN`. Today every unsupported device language falls back to Simplified Chinese. → 3.1
- **Wordplay and literary voice that cannot be translated, only transcreated.** These need a copywriter, not a translator. → D7
  - 语言学地学语言 puns on 语言学 ("linguistics") and 学语言 ("learning a language").
  - 畅学语言，畅行天下 is a parallel couplet.
  - 温故而知新 is from the *Analects*.
  - 猫忆查 is a coined name.
  - The playful particles 噢 and 吧 set the tone of onboarding.
- **Sentences assembled from fragments.** These cannot be translated as they stand, because word order differs:
  - `"\(verb)\(language)词汇复习"` in Review.
  - `"（使用 " + word + " 翻译）"`.
  - `"\(title)可用额度"`.
  - `"剩余 \(percent)"`.
  - `"\((resetsIn - 1) / 86_400 + 1)天后重置"`.

  There are 61 interpolated strings in total. → 3.1
- **No plural handling.** Strings such as "\(count) 个词" and "N天后重置" are fine in Chinese and Japanese but wrong in English. → 3.1
- **Forced Chinese formatting.** Four `Locale(identifier: "zh_CN")` date formatters, in `BrowserHomeBento`, `AccountView`, `ReviewTimelineView` and `MembershipView`. → 3.1
- **Copy the server sends to the user:**
  - 13 error messages in `server/mobile/errors.ts`, which iOS displays verbatim in `BrowserImportSheet`, `TextManagementSheet`, `DefinitionModel` and `MembershipStore`.
  - Import-gate reasons such as 网页有付费墙….
  - Review dates formatted on the server as `M月D日` in `server/db/review.ts`.
  - Language names in `@repo/languages` (英文、法文、文言文、其他).
  - The `### 语源` heading in Shortcuts Markdown (`MobileClient.swift:53`).

  → 3.1
- **Images containing Chinese UI:** six `ScreenAnnotation*` screenshots of the Shortcuts app, and one iCloud shortcut whose actions carry Chinese names. → 3.8
- **App Intents** (保存词汇, 猫忆查) have Chinese titles and no localized phrases. → 3.1
- **StoreKit** products carry zh_CN names only (双语者, 语言学人). → D18

### 1.2 Typography

Checked with fontTools against the bundled files.

- **Coverage is fine.** Leximory Hei, 寒蝉端黑宋 and Leximory Song JP cover all 63 test characters each of common Traditional characters, Japanese shinjitai and kana.
- **Glyph shapes are not.** Leximory Hei's GSUB has a `locl` feature only for `ZHS`. It has no `JAN`, `ZHT` or `ZHH` systems. Japanese and Traditional Chinese interface text would therefore render Han characters in **mainland Chinese forms**:
  - In Japanese, the difference shows in characters such as 骨, 直, 角, 化 and 今. Japanese readers notice it immediately.
  - In Taiwan, the standard forms of components such as 言, 青 and 糸 differ. Readers notice it less, but they do notice.

  → D5
- **欣意吉祥宋 covers GB 2312 only:** 4 of the 63 Traditional test characters, and no kana. Display titles in zh-Hant would therefore always fall back to 寒蝉端黑宋. That fallback is already a rule in `DESIGN.md`, but for zh-Hant it would be the *only* display face. → D5
- **Annotation text is set in Libre Baskerville + 寒蝉端黑宋.** Japanese explanations need the kana and JP forms of Leximory Song JP. English explanations need Libre Baskerville alone. → 3.6
- **No Hangul anywhere.** This is why Korean is the next wave rather than this one.

### 1.3 AI output

43 server files hold about 22,500 Chinese characters of prompt text. The table lists what each family assumes.

| Prompt family | Files | Assumes a Chinese reader by… |
| --- | --- | --- |
| Article annotation | `annotation-prompt.ts`, `lib/prompt/{fr,ja,zh,nl}.prompt.ts`, `@repo/service/prompts/annotate.ts` | Chinese glosses; "为中文学习者"; CET-4 as the default English level; skipping kanji words "中文读者一望即知" and French words that look like English |
| Ebook and webpage pre-annotation | `compactSelection`, `passageAnnotationGuide`, `server/articles/webpage-annotation.ts` | The same reader lines; Chinese reference annotations |
| Tap-to-define | `WORD_GUIDE_MOBILE_EN`, `lib/prompt/*-word.prompt.ts`, `wordAnnotation*` | `**词性 中文释义**`; the etymology phrased as 语源“原义”; cognates glossed in Chinese; `[英]` and `[法]` tags |
| 参考 elaboration | `server/mobile/elaboration.ts` | "使用中文解释" |
| Reader level | `server/ai/reader-level.ts`, `vocabulary-bank.json` | Level names 初中, 高考, 四级, 六级; the phrase 大多认识… |
| Review: daily writing | `app/api/review/workflow/route.ts` | The 小黑猫 persona; "不要添加…中文" |
| Review: translation | `workflow/route.ts`, `lib/review-language.ts`, `evaluate-review-translation.ts` | The source sentence is Chinese (`sourceLanguageName: '中文'`); the marker checks "the meaning of the Chinese prompt" |
| Review: conversation feedback | `evaluate-review-conversation.ts` | "附上简短中文说明" |
| Map labels | `server/ai/location.ts` | The label "地名 / 国家 / 洲" is written in a configurable language, and it **names the country** (→ D10) |
| Content-side metadata | emoji, ebook title, folder prediction, PDF outline, language detection, import gate | Nothing for the reader. The output is neutral or in the content language, so these stay unchanged |

→ 3.5

### 1.4 Learning design

- **Vocabulary check** (`vocabulary-bank.json`):
  - 252 headwords with Chinese glosses and 50 pseudowords.
  - Level labels are Chinese exams.
  - The rule "no two options share a character of meaning" only makes sense for Chinese.
  - The Japanese list *omits kanji words a Chinese reader can decode*. That is exactly the vocabulary an English reader most needs tested.

  → D13, D14
- **Review translation exercises** go from Chinese into the target language. For an English reader studying English there is no source language. → D15
- **The reader's English accent** defaults to American (`englishAccentPrompt`) with no regional default. → 3.9
- **Starter content** is Chinese-facing: 📚 外刊泛读入门, the welcome words in `@repo/languages`, and the membership artwork. → D16

### 1.5 Time

- **Review days.** The server buckets review days with `stdMoment()`, which is the server's own time zone. On Vercel that is UTC, so a Shanghai reader's "day" already turns over at 08:00.
- **Widget day boundary.** The widget uses `Asia/Shanghai` midnight (`SavedWordsSnapshot.swift:34`), so the two already disagree.
- **Effect elsewhere.** In Tokyo the review day would start at 09:00. In London it would start at midnight, but the widget would start a new day at 16:00 or 17:00. → 3.7

### 1.6 Account, billing, legal and support

- **Sign-in is email and password only.** There is no Sign in with Apple. → D19
- **Legal text.** Terms link to Apple's standard EULA. The privacy disclosure says text is sent to "第三方 AI 提供商". Behind that are DeepSeek, Google (Gemini) and Fish Audio (TTS) through Vercel's AI Gateway. The only contacts are `privacy@leximory.com` and 联系支持. → D20, D21
- **Pricing.** The local StoreKit configuration uses a USD storefront with prices of 4.49 and 6.00. There are no per-market price decisions. → D18

### 1.7 Browser

- **Search.** The search engine defaults to **Bing** for everyone, and the options include 百度. → 3.9
- **Ad blocking.** It uses EasyList and EasyPrivacy only, which cover Japanese, Taiwanese and Hong Kong ad networks poorly. → D23

---

## 2. Decisions you need to make

Each decision has my recommendation, so you can accept it as is. The **must-decide-before** column shows which phase each one blocks.

### Market and scope

| # | Decision | Options | Recommendation | Must decide before |
| --- | --- | --- | --- | --- |
| D1 | **Who the reader is in each market** | Students preparing for exams, or adult self-learners reading real content | Adult self-learners, as the current 外刊泛读 positioning implies. This sets level anchors, starter content and tone | Content work, prompt examples |
| D2 | **Which learning languages each market gets at launch** | See the matrix in 3.5 | zh-Hant: all five. ja: English, French and other; 漢文 later. en: French, Japanese, other, plus English with English explanations | Prompt work |
| D3 | **English-on-English (monolingual) mode** | Ship it at launch, mark it beta, or omit it | Ship it. It is what makes the English locale useful to intermediate learners worldwide, including Korean, Vietnamese and European readers, before those markets get their own languages. Its quality gate is the same as the others | Prompt work |
| D4 | **Explanation language as a separate setting** | Follow the interface language only, or add one 设定 row | Add the row, defaulting to the interface language. It serves a Taiwanese reader with an English-language phone, and a Japanese reader who wants English explanations | iOS work |
| D5 | **Japanese and Traditional Chinese glyph forms** | (a) Accept mainland forms in Leximory Hei. (b) Add a JP-form interface face, such as an OFL rounded gothic like Zen Maru Gothic or M PLUS Rounded 1c, subset as **Leximory Hei JP**, and use 寒蝉端黑宋 for zh-Hant display. (c) Commission or source a TC-form face as well | (b). Mainland forms in Japanese UI look foreign to Japanese readers and undercut "Leximory must feel native". Taiwan readers tolerate mainland forms in a rounded sans far better. Revisit TC forms if Taiwan feedback asks for it. Bundle cost is about 10 MB | Typography work |
| D6 | **Hong Kong** | Share zh-Hant (Taiwan usage), or add zh-HK | Share zh-Hant at launch with neutral wording. Avoid terms that differ sharply, such as 軟體/軟件, by choosing wording deliberately in the glossary | Translation |

### Brand and voice

| # | Decision | Options | Recommendation | Must decide before |
| --- | --- | --- | --- | --- |
| D7 | **Transcreation of hero copy** | AI translation, or native copywriters | Native copywriters for about 40 hero strings: slogans, onboarding, empty states, membership, review invitations and Home card titles. AI translation with native review for the rest | Translation |
| D8 | **Names of signature features** | Keep the Chinese name, translate it, or coin a new one per language | One glossary entry per term, each with a decision for en, ja and zh-Hant. **Partly decided**; see below and [brand names](i18n-brand-names.md) | Translation |
| D9 | **Register per locale** | ja: です/ます or casual. en: playful or plain. zh-Hant: same register as zh-Hans | ja: polite です/ます in UI and a softer casual voice for the cat. en: plain, warm and brief, with no exclamation marks outside the cat's lines. zh-Hant: mirror zh-Hans | Translation |
| D10 | **Place names and disputed territory in map labels** | Let the model choose, follow each reader's market convention, or omit the country for disputed places | Omit the country for disputed places in every explanation language and keep the continent only. It is the one policy that is safe in all four markets. This is a policy decision, so it is yours | Prompt work (`location.ts`) |
| D11 | **App Store name, subtitle and keywords** | — | Keep "Leximory" everywhere. Write locale subtitles and keywords with an ASO pass per store | Release |

Names for D8 (full reasoning in [brand names](i18n-brand-names.md)):

| zh-Hans | Role | en | ja | zh-Hant | Status |
| --- | --- | --- | --- | --- | --- |
| 猫忆查 | Contextual lookup | Gloss | 読み解く | 貓憶查 | Approved |
| 随时随地猫忆查 / 圈选查词 | Lookup in other apps / with Apple Pencil | Gloss Anywhere / Circle to Gloss | ほかのアプリで読み解く / 囲んで読み解く | 隨時隨地貓憶查 / 圈選查詞 | Follows 猫忆查 |
| 小黑猫 / 小白猫 | Review characters (she / he) | the black cat / the white cat | こぐろ / こじろ | 小黑貓 / 小白貓 | こぐろ approved; こじろ to confirm; never クロネコ |
| 荧光笔 | Highlight action | Highlight | ハイライト | 螢光筆 | Proposed |
| 词汇足迹 | Saved-words heat map | Saved words | 単語の足あと | 詞彙足跡 | Proposed |
| 每日练笔 | Daily writing | Daily writing | 今日のひとこと | 每日練筆 | Proposed |
| 词汇仓库 | Per-language word store | Word bank | 単語帳 | 詞彙倉庫 | Proposed |
| 文件夹 | Library | Folder | フォルダ | 資料夾 | Proposed |

Before release: a native-reader check of こぐろ and こじろ in context, a trademark search for the distinctive English and Japanese names, and an on-device check of the selection menu (Look Up · Gloss · Highlight; 調べる · 読み解く · ハイライト).

### Learning content

| # | Decision | Options | Recommendation | Must decide before |
| --- | --- | --- | --- | --- |
| D12 | **Definition style per explanation language** | ja: 英和-style part-of-speech labels (名・動・形) or `n. v. adj.`; IPA or katakana pronunciation. en: learner's-dictionary defining vocabulary or free definitions | ja: 英和 labels and IPA, as modern 英和 dictionaries do. en: a controlled defining vocabulary of about 3,000 words for monolingual mode, with etymology and cognates in English | Prompt examples |
| D13 | **Level names shown in 注解词汇难度** | Exam names or CEFR only | English: zh-Hant 會考・學測・全民英檢; ja 英検・TOEIC; en CEFR. French: CEFR. Japanese: JLPT. Show exam names as references only. 英検, TOEIC and GEPT are trademarks, so use them descriptively and never in the app name or icon | Content work |
| D14 | **Vocabulary-check word lists for non-Chinese readers** | Reuse the Chinese-calibrated lists, or extend them | Extend the Japanese list with kanji words for en readers, so the check measures what those readers actually lack. Keep ranks from wordfreq so calibration carries over | Content work |
| D15 | **Review exercise for monolingual mode** | Drop translation, or replace it | Replace it with "rewrite this sentence using the keyword". The prompt and marker already exist in spirit; it is a new review type. The cat conversation is unchanged | Review prompt work |
| D16 | **Starter libraries per market** | Licensed news, public domain, commissioned, or none | Public-domain texts (Gutenberg; 青空文庫 for Japanese learners) plus a few commissioned short articles per locale, annotated by the production pipeline and reviewed by a native speaker. Do not reuse 外刊 articles unless their licence covers new markets | Content work |
| D17 | **Classical Chinese** | Offer 文言文 libraries to zh-Hant only, also to ja as 漢文, or to everyone | zh-Hant now: 文言文 is in both the Taiwan and Hong Kong curricula. ja (漢文訓読) is a separate later project with its own prompts. Not for en | Prompt work |

### Business, legal and support

| # | Decision | Options | Recommendation | Must decide before |
| --- | --- | --- | --- | --- |
| D18 | **Prices per storefront** | Apple's automatic equalization, or manual local price points | Manual for JP, TW and HK, using local psychological points (¥ and NT$ tiers rather than converted cents). Automatic elsewhere. Localize the subscription names and descriptions in App Store Connect | Release |
| D19 | **Sign in with Apple** | Keep email-only, or add Apple | Add it before the ja and en launch. Email-plus-password with a confirmation email is a real conversion cost outside China, and Apple sign-in is expected on iOS in Japan. It is a separate small project and needs Supabase Apple-provider setup | Release |
| D20 | **Storefront availability** | Everywhere, or a curated list | Launch ja, en and zh-Hant in JP, TW, HK, MO, US, CA, AU, NZ, SG and UK. Add the EU after a GDPR and DSA review (trader status, an Article 27 representative, AI-provider data-transfer disclosures). UK GDPR needs the same review before the UK launch | Legal, release |
| D21 | **Privacy policy and terms** | Apple EULA plus a Chinese disclosure, or a localized policy | Write a real privacy policy and terms in all four languages. Name the AI providers and the regions they process in, which matters especially in Japan (APPI) and the UK and EU. Keep the Apple EULA for subscriptions if you like | Release |
| D22 | **Support language** | Each language, or English plus Chinese | Support in Chinese and English, stated on the App Store page. Draft Japanese replies with AI and have them reviewed. Add a support URL per locale | Release |
| D23 | **Regional ad-block lists** | EasyList only, or add Japanese and Chinese regional lists | Add them only if their licences are compatible with the current CC BY-SA 3.0 attribution approach. Some regional lists are GPL-only. Otherwise ship EasyList only and revisit | Optional |
| D24 | **Web app and landing site** | Native-only, or localize `leximory.com` landing pages too | Native app first, plus localized landing pages for the App Store marketing URL. The web app stays Chinese for now. The shared contracts make a later web i18n incremental | Release |
| D25 | **Success metrics per market** | — | Day-7 retention, lookups per active reader, conversion to paid, and the rate of "this explanation is wrong" edits, per explanation language | Release |

---

## 3. Technical decisions

I've made these decisions; the rationale for each is included.

### 3.1 iOS interface localization

- **Development language becomes English, with zh-Hans as a full localization.** With Chinese as the development region, every unsupported locale falls back to Chinese.

  The migration is done by a script, `scripts/extract-strings.py`:
  - It finds Chinese literals in UI positions.
  - It assigns an English key.
  - It writes the zh-Hans value **byte for byte** from the literal.

  A test compares every zh-Hans catalog value with the literal at the pre-migration commit. Simplified Chinese users see identical copy.
- **String Catalogs per bundle:**
  - App.
  - `LeximoryCore`, through `Bundle.module`.
  - Widgets, replacing the English-only widget copy.
  - ShareExtension.
  - `InfoPlist.xcstrings` per target.
  - `AppShortcuts.xcstrings` for App Intents titles, parameters and invocation phrases.

  `project.yml` sets `CFBundleLocalizations: [en, zh-Hans, zh-Hant, ja]` on all targets and turns on `SWIFT_EMIT_LOC_STRINGS`.
- **Every fragment-built sentence becomes one catalog string with arguments.** Strings with counts get plural variants, and long strings get device variants where the iPhone width needs a shorter form. A test fails on any CJK literal outside catalogs, fixtures, tests and typography samples.
- **Formatting moves to Foundation APIs:**
  - `Date.FormatStyle` with the current locale.
  - `Date.RelativeFormatStyle`.
  - `ByteCountFormatStyle` and `.percent`.
  - Remove every forced `zh_CN`.
  - The server sends ISO dates, not `M月D日`. Old builds keep the formatted field.
- **Server copy:**
  - iOS maps `MobileErrorCode` and the import-gate reason codes to catalog strings.
  - The server's `message` becomes a fallback, localized by `Accept-Language`, so old builds and the web are unchanged.
  - Language names come from the catalog.
- **Copy:** see the [copy plan](i18n-copy-plan.md) for voice, banned patterns, glossary and samples.
- **Translation workflow:**
  - Export with `xcodebuild -exportLocalizations` to XLIFF.
  - The AI draft uses the glossary (D8), register (D9) and a screenshot per screen as context.
  - Native review follows.
  - Re-import, then check in context on TestFlight.
  - Catalog comments name the screen and role of every string.

### 3.2 The explanation-language contract

- Add a `GlossLanguage` type, a header name and a support matrix in `@repo/schema` (contracts belong there per `AGENTS.md`):
  - `'zh-Hans' | 'zh-Hant' | 'ja' | 'en'`
  - Header: `Leximory-Gloss-Language`.
  - The matrix is in 3.5.
- **iOS** resolves it as follows: the 设定 override (D4), else the interface language, else `en` for any other language. `MobileClient` sends it on every request, beside `Accept-Language`.
- **The server** reads it in `server/mobile/http.ts` and falls back to `zh-Hans`, so existing builds are unchanged. Any combination outside the support matrix degrades to `en`, or to `zh-Hans` for 文言文.
- **Background work** never reads headers. The Inngest and QStash payloads for article annotation, ebook pre-annotation and review generation capture `gloss` when they are enqueued, exactly as they capture `lang` today.

### 3.3 Where the explanation-language preference is stored

- **On the device** in the account's reading store, so it applies offline and instantly.
- **On the account** in Supabase Auth `user_metadata.gloss_language`, which `account-store.ts` already reads for the profile. A second device then picks it up. Writing it uses the existing authenticated account-update path. No table changes.

### 3.4 Why no schema change is needed

The earlier draft proposed columns on `users`, `libraries`, `lexicon`, `ebook_preannotations` and `flashbacks`. Each one is unnecessary:

| Proposed column | Why it isn't needed |
| --- | --- |
| `users.gloss_language` | Every native AI request starts from a request that carries the header, or from a job enqueued by one. Cross-device sync uses Auth `user_metadata` (3.3). Server-initiated pushes to the web are web-only and stay Chinese |
| `libraries.gloss_language` (stamp for annotations embedded in `texts.content`) | An annotation's explanation language is **self-describing**: its text is in that language. The reader only needs it for typography, and the renderer can detect it per annotation from script (kana → JP face; Han → Chinese face; otherwise Latin), as the address bar already does with kana. Shared libraries show their author's annotations, and tap-to-define still answers in the reader's own language |
| `lexicon.gloss_language` | Same reason. A saved word's serialized marker carries its own text. Review prompts take the stored definition as given and write *new* output in the current explanation language |
| `ebook_preannotations.gloss_language` | Rows are per user. If a reader switches explanation language mid-book, already-annotated passages keep their language and new passages use the new one. That matches the existing rule for vocabulary levels: "Already annotated passages keep their annotations". It needs no key change |
| `flashbacks.gloss_language` | The day's review is generated once. A switch takes effect from the next review day, which is the same rule |
| Caches | Redis only: add `gloss` to the mobile definition cache hash (`mobile-definition-v4`), the completion receipt and the review progress key |

The only hosted change is the deployment itself. The release check confirms that the deployed API recognizes `Leximory-Gloss-Language` before the iOS build ships. That check is a read-only call against the target, outside Turbo caching.

### 3.5 Prompt architecture

```
prompt = compose(
    taskRules[task][instructionLanguage],   // today's zh text for zh-Hans, unchanged
    readerProfile[content][gloss],          // who reads; what is transparent to them
    fieldSpec[gloss],                       // part-of-speech style, labels, punctuation, etymology and cognate phrasing
    examples[content][gloss],               // few-shot examples written natively
    readerLevel(content, gloss, level),     // anchors that mean something to this reader
)
```

- **zh-Hans is frozen.** Snapshot tests assert that every composed zh-Hans prompt is byte-identical to today's, across every task, language and option. The evaluated wins recorded in `lib/prompt/index.ts`, such as 4.6 against 4.1 for the English word guide, remain valid.
- **zh-Hant** starts from the zh-Hans prompts. They go through OpenCC `s2twp` and are then edited by hand, and all few-shot definitions are rewritten in Traditional Chinese. The models answer in the script their examples use, so the examples matter more than the instructions.
- **ja and en** use English instructions with native examples and field labels. Run one A/B test for ja, comparing English and Japanese instructions, and keep the winner.
- **`EN_ANNOTATION_PROMPT`** in `@repo/service` takes an optional `gloss` that defaults to `zh-Hans`, so the quiz and PouncePen apps are untouched.
- **Content-side prompts stay as they are**, with a code comment saying they must not be localized: emoji, title, folder, outline, language detection and import gate.

#### Support matrix and selection rules

Selection changes with the reader's first language, not just the output language.

| Content | zh-Hans (current) / zh-Hant | ja | en |
| --- | --- | --- | --- |
| English | Current rules (CET-4 default) | 英検 or TOEIC anchor; do not auto-skip katakana-loan cognates; 英和 part-of-speech labels | Monolingual: controlled defining vocabulary; etymology and cognates in English |
| French | Skip English look-alikes | Skip only transparent English look-alikes | Skip cognates aggressively and flag false friends (éventuellement, actuellement) |
| Japanese | Skip kanji words a Chinese reader decodes on sight | — | Never skip kanji words; always give readings |
| 文言文 | Current rules | Later (漢文訓読) | — |
| Other (nl) | Current | Japanese explanations | English explanations |

#### Output guard

Each profile has a validator that runs before streaming completes, which makes it cheap:

- **ja:** the definition field contains kana.
- **zh-Hant:** no Simplified-only characters, checked against an s2t difference table.
- **en:** no Han in the definition field unless quoted from the source.
- **All:** the field count matches the contract.

On failure the request regenerates once, silently, with the same request ID, as `AGENTS.md` requires for automatic recovery. The failure rate is logged per profile.

#### Evaluation gate

There are 12 explanation × content pairs, each with 150 word cases and 20 passages. A multilingual judge rubric scores:

- accuracy;
- explanation-language correctness;
- register;
- hallucinated etymology;
- selection fit for the reader.

**A pair ships only when it scores at least as well as zh-Hans on the same content.**

#### Persona

The review cat speaks the *target* language in conversation, as today. Its feedback notes use the explanation language. The persona brief (娴静、探问、好奇) is translated into the profile, not left for the model to infer.

### 3.6 Typography

- **New environment value.** `\.leximoryInterfaceLanguage` drives `.interfaceFont` and `.displayFont` when no content language is given.
- **ja interface:** use Leximory Hei JP if D5(b) is chosen.
- **zh-Hant display:** always 寒蝉端黑宋, as Japanese uses its JP serif.
- **Annotation cascade** follows the script of the explanation text, per annotation:
  - Libre Baskerville + 寒蝉端黑宋 for Chinese.
  - Libre Baskerville + Leximory Song JP when the text contains kana.
  - Libre Baskerville alone for Latin.

  This also makes shared libraries in another explanation language render correctly with no stored stamp.
- **Coverage check.** `scripts/check-font-coverage.py` checks every bundled face against each catalog's actual characters and against Taiwan's 4,808 常用國字. It runs in the iOS tests.
- **DESIGN.md gets a per-locale Voice section:**
  - zh-Hant uses 「」『』 and full-width punctuation.
  - ja uses 。、「」 and です/ます.
  - en uses sentence case and curly quotes, with no trailing periods on labels.

#### Fonts to source (checked 16 December 2026, upstream repositories included)

**Upstream findings:**

- **Fangrun 2.000** (`HowsenLiu/HowsenLiuFangrun`) ships one design in variable, static and TTC builds. There is no JP, TC or HK edition. Its README says "Simplified / Traditional regional variants are not split through `locl`", and the pinned file has no Han `locl` at all.
  - It covers all 11,172 Hangul syllables, which `bundle-fangrun.py` currently strips.
  - The README asks app makers to **confirm in writing before embedding the font in an app package** (「将字体嵌入 App … 建议事先书面确认」). Leximory already embeds it.
- **寒蝉端黑宋** (`Warren2060/ChillDuanHeiSong`): the repository holds **寒蝉端黑宋Pro v1.500 Regular** (38 MB, 63,974 glyphs) and **ProJP v1.500 Regular**. The bundled faces are the older SC-only v1.200 Regular and Bold.
  - Pro is pan-CJK, built on Source Han Serif. Its `locl` gives region forms for `ZHT` (7,950 Han substitutions), `ZHH` (7,406), `JAN` (8,733) and `KOR` (8,721), and it covers all Hangul.
  - It carries the same mis-tagged GSUB `mark` feature that `bundle-chill-jp.py` already removes.
  - Only Regular exists for Pro and ProJP. Git tags exist only for v1.000 and v1.200.

**Technical decision.** Build region-specific files from Pro rather than relying on Core Text's `locl` at run time:

- Bake the `ZHT` forms into the cmap, remove the `mark` feature, subset, and rename to **Leximory Song TC**.
- Use the same script pattern as `bundle-chill-jp.py`.

This gives deterministic glyph forms whatever language attribute the text carries, and a far smaller file.

| Need | Role | Language | Status |
| --- | --- | --- | --- |
| TC serif Regular | Prose, annotations, address bar, zh-Hant display | zh-Hant | **Solved**: build Leximory Song TC from 寒蝉端黑宋Pro v1.500 |
| JP serif Regular | Prose, annotations, display | ja | Already bundled (Leximory Song JP) |
| **JP and TC serif Bold** | Bold prose, annotation headwords and parts of speech | ja and zh-Hant explanations | **Missing.** Pro and ProJP have no Bold, and the only Bold is v1.200 SC. Ask ChillType for Pro and ProJP Bold. The fallback is Source Han Serif Bold JP/TC, which is a visibly lighter, unthickened design |
| **JP interface sans, Regular and Medium** | Interface | ja | **Missing.** Ask the Fangrun author for a JP-form build: Fangrun is Noto Sans CJK SC plus one fillet radius, so a Noto Sans CJK JP skeleton is a natural edition. Fallback: Noto Sans CJK JP (same skeleton, no rounding), or Zen Maru Gothic (rounded, different construction) |
| TC interface sans | Interface | zh-Hant | Optional (D5). The same request to the Fangrun author covers it |
| TC display face distinct from the prose serif | Display | zh-Hant | Optional. Leximory Song TC serves meanwhile, as Song JP does for Japanese |
| Widget CJK subsets | Widget | All CJK | Build only |
| Korean, next wave | All roles | ko | Nearly covered: Fangrun and 寒蝉端黑宋Pro both have Hangul. Only the Bold serif is missing |

### 3.7 Time

- **iOS sends `TimeZone.current.identifier`.**
- **The review timeline and widget counts bucket days in the reader's time zone**, instead of server UTC and `Asia/Shanghai` respectively.
- **Old builds:** a missing header keeps today's behaviour, so old builds are unaffected.
- **Effect on Simplified Chinese users.** On new builds they get midnight day boundaries instead of 08:00. That is a fix, but it is a visible change. Ship it with the zh-Hant release, and note it in the release notes.

### 3.8 Assets and Shortcuts

- **Screenshots.** Localize the six `ScreenAnnotation*` imagesets with per-locale screenshots taken on devices set to each language.
- **Shortcut links.** Publish one iCloud shortcut per locale, named in that language. `LEXIMORY_SCREEN_ANNOTATION_SHORTCUT_URL` becomes `…_ZH_HANS`, `…_ZH_HANT`, `…_JA` and `…_EN`.
- **App Intents** get localized phrases. Shortcuts results use the localized heading for 语源.
- **The Shortcuts explanation text** is laid out in the explanation language instead of fixed `zh-Hans` (`SaveWordIntent.swift:104`).

### 3.9 Regional defaults

- **Search engine.** Default to Google in JP, TW, HK and English storefronts, matching Safari's regional defaults. Keep Bing for mainland China. Hide 百度 outside zh-Hans; it remains available in 设定.
- **English accent.** Default to BrE for en-GB, en-AU and en-NZ regions and to AmE elsewhere. This is overridable as today.
- **Welcome words** (`@repo/languages`) get per-explanation-language variants.

### 3.10 Verification

- **Unit and snapshot tests:**
  - zh-Hans prompts byte-identical.
  - zh-Hans catalog values byte-identical.
  - Error-code coverage.
  - Support-matrix fallback.
  - Validators.
  - Cache-key separation.
  - Time-zone bucketing at day boundaries in Tokyo, London and Shanghai.
- **UI checks.** Run the existing DESIGN verification list (phone and iPad, portrait and landscape, dark mode, long titles, Dynamic Type) per locale. Add:
  - Xcode's double-length pseudolanguage, for truncation in capsules, Home tiles, the bottom bar and review cards.
  - The right-to-left pseudolanguage, for hard-coded leading and trailing assumptions.
  - A screenshot export with the locale as a dimension.
- **End-to-end, reported separately from fixture tests.** Against authorized staging only, a ja account and an en account each:
  - import an article;
  - define, elaborate and save a word;
  - take the vocabulary check;
  - complete a review.

  Every output must be in the right language. Before handoff, remove fixture arguments and leave the real app in normal account mode.

---

## 4. Market choice (unchanged)

| Market | Why | Score |
| --- | --- | --- |
| Taiwan, Hong Kong, Macau (zh-Hant) | Strong English demand (Bilingual 2030, 學測, 全民英檢) and Japanese demand; about half of mobile is iOS; the Chinese prompts and 文言文 are already in place, so it is the cheapest and fastest | 18 |
| Japan (ja) | ¥793 bn language business (Yano, FY2025); 多読 culture; iOS about 60% of mobile; the largest revenue upside | 18 |
| English (global) | The fallback for every unsupported locale; French and Japanese are #3 and #4 on Duolingo (2025); monolingual mode serves intermediate learners everywhere | 15–16 |
| Korea (next wave) | Strong demand and $26.8 bn of App Store billings (Apple), but no Hangul faces in any family and about 25–30% iOS share | 14 |

## 5. Schedule

| Phase | Work | Effort (eng-weeks) |
| --- | --- | --- |
| 0 | Decisions D1–D25; glossary; style sheets | 0.5 (plus your time) |
| 1 | iOS string migration, catalogs, formatting, error mapping, lint | 3 |
| 2 | Server contract, header plumbing, job payloads, caches, ISO dates, time zones | 1.5 |
| 3a | Prompt composition with frozen zh-Hans and validators | 1.5 |
| 3b | zh-Hant profile and evaluation | 0.5 |
| 3c | ja and en profiles: annotation, define, elaborate, level, review, monolingual exercise, location policy | 2.5 |
| 3d | Evaluation harness and three rounds | 1.5 |
| 4 | Typography: JP face, annotation cascade, coverage tests | 1 |
| 5 | Content: vocabulary bank, starter libraries, screenshots, shortcuts, StoreKit, App Store metadata | 1.5 |
| 6 | Translation, transcreation and in-context native review | 1, plus about 6 reviewer-days and about 2 copywriter-days per locale |
| 7 | Verification and phased release | 1.5 |
| **Total** | | **≈ 15 eng-weeks; about 12 calendar weeks with overlap** |

- **zh-Hant TestFlight in week 6.** It needs no transcreated hero copy beyond conversion and review, and no new learning design.
- **ja and en in week 12.** They depend on D5, D7, D12–D16, D19 and D20–D21.
- Sign in with Apple (D19), if approved, adds about 1 week in parallel.

## 6. Token and cost estimates

Prices are DeepSeek V4.1 Flash on Vercel AI Gateway at $0.10 per M input tokens and $0.40 per M output tokens. Gemini Flash is shown at an assumed $0.50 / $3 per M tokens, because I could not confirm its price.

### One-time

| Item | Tokens | Cost |
| --- | --- | --- |
| Interface translation drafts and review passes (761 strings × 3 locales, with context) | ~0.5 M | < $5 |
| Prompt authoring | ~2 M | < $20 |
| Evaluation (12 pairs × about 1 M tokens per round × 3 rounds) | ~36 M | ≈ $3 for generation; $40–150 for judging |
| Starter libraries and vocabulary glosses | ~1.2 M | < $2 |
| AI-assisted engineering sessions | ~60–100 M input (mostly cached), ~3–4 M output | Under the existing plan |

### Running

The baseline definition is about 1,180 tokens, which is **$0.21 per 1,000**.

| Explanation language | Change | Cost per 1,000 definitions |
| --- | --- | --- |
| zh-Hans | None | $0.21 |
| zh-Hant | Output +0–5% | $0.21 |
| ja | Output +10–20% | $0.22–0.23 |
| en | Output +15–30% | $0.23–0.25 |

- **Validator retries** should add 1–3%.
- **Article pre-annotation** scales by the same ratios. Quotas can stay language-neutral.

## Sources

- [StatCounter: mobile OS share, Japan](https://gs.statcounter.com/os-market-share/mobile/japan)
- [Apple: South Korean App Store ecosystem](https://www.apple.com/kr/newsroom/2026/08/new-data-shows-south-korean-developers-are-thriving-on-app-store/) · [Korea Times](https://www.koreatimes.co.kr/business/companies/20260806/korean-app-store-spending-topped-268-bil-in-2025-apple)
- [Apple: App Store ecosystem 2025](https://www.apple.com/hk/en/newsroom/2026/06/app-store-ecosystem-reaches-1-point-4-trillion-usd-as-developers-thrive-globally/)
- [Yano Research 2025](https://www.yano.co.jp/market_reports/C67102900) · [press release](https://www.yano.co.jp/press-release/show/press_id/4199)
- [Duolingo 2025 report summaries](https://voxbooster.com/blog/language-learning-statistics-2026) · [duolingoguides.com](https://duolingoguides.com/duolingo-language-report/)
- [Vercel AI Gateway: DeepSeek V4.1 Flash](https://vercel.com/ai-gateway/models/deepseek-v4.1-flash-1214)

Taiwan, Hong Kong and Korea iOS shares are approximate. Confirm them before committing marketing spend.
