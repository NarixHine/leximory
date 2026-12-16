# Brand names in English, Japanese and Traditional Chinese

Proposals for decision D8 of the [i18n plan](i18n-plan.md), written to the [copy plan](i18n-copy-plan.md)'s rules: plain, human, no invented wit. Each entry gives what the Chinese carries, a recommendation, and alternatives. The owner decides.

## What the names already mean

- **猫忆 is Leximory's Chinese name.** It is cat + memory, echoing the "-mory" of Leximory (`app/ios/intro`: 猫忆浏览器 Leximory Browser). So **猫忆查** literally means "Leximory lookup". It is not a pun to reproduce; it is the brand plus a verb.
- **The two cats have a story** (`lib/review.ts`, `components/hero/story-section.tsx`): 「在猫忆的世界里，语言是心灵的纽带」. 小白猫 (he) loves 小黑猫 (she), but they don't share a language. In review, the reader writes as the white cat to the black cat, and she replies, quiet and curious, in the language being learned. The names are plain descriptions ("little black cat"), not given names. The translations should stay that plain.
- **Where the names appear:**
  - 猫忆查 sits in the selection menu next to the **system's own Look Up** (调べる in Japanese, 查詢 in Traditional Chinese). Its name has to be distinct from that item at a glance.
  - The Home card 词汇足迹 has an English counterpart already shipping in the widget: "Saved words".

## Recommendations

| zh-Hans | What it is | English | 日本語 | 繁體中文 |
| --- | --- | --- | --- | --- |
| **猫忆** | Chinese brand name | Leximory | Leximory | **貓憶** (alongside Leximory, as in zh-Hans) |
| **猫忆查** | Contextual AI lookup (selection menu, Shortcuts, Pencil) | **Explain** | **解説** | **貓憶查** |
| **随时随地猫忆查** | 猫忆查 in other apps, through Shortcuts | **Explain Anywhere** | **ほかのアプリで解説** | **隨時隨地貓憶查** |
| **小黑猫** | The companion who replies in review (she) | **the black cat** | **黒ねこ** | **小黑貓** |
| **小白猫** | The reader's voice in review (he) | **the white cat** | **白ねこ** | **小白貓** |
| **词汇足迹** | Home heat map of words saved per day | **Saved words** | **単語の足あと** | **詞彙足跡** |
| **每日练笔** | Short daily note to the black cat | **Daily writing** | **今日のひとこと** | **每日練筆** |
| **荧光笔** | Highlight passages in ebooks and articles | **Highlight** | **ハイライト** | **螢光筆** |
| **词汇仓库** | Per-language store for unfiled words | **Word bank** | **単語帳** | **詞彙倉庫** |
| **圈选查词** | Circle a word with Apple Pencil to look it up | **Circle to Explain** | **囲んで解説** | **圈選查詞** |
| **初学者 / 双语者 / 语言学人** | Plans | Beginner / Bilingual / Polyglot (already in `PLAN_LABELS`) | ビギナー / バイリンガル / ポリグロット | 初學者 / 雙語者 / 語言學人 |
| Story line | Review lore, prompts | **In Leximory, language is what connects hearts.** | **Leximoryでは、ことばが心をつなぐ。** | 「在貓憶的世界裡，語言是心靈的紐帶」 |

## Reasoning and alternatives

### 猫忆查: Explain / 解説 / 貓憶查

- **English.** The system menu already has **Look Up**, so "Leximory Lookup" or "Lookup" would sit beside a near-twin. **Explain** says what the feature does differently, which is explaining the word *in this sentence*. The sage paw glyph and the display-font accent that `DESIGN.md` reserves for this action carry the brand. In sentences it reads naturally: "Explain 20 selections free", "Explain with Leximory" (App Intent).
  - **Alternative: "Leximory".** The menu item would be just the app name, like Translate or Share. It is the most ownable option, but vague as a verb: "Try Leximory 20 times" doesn't say what happens.
  - **Rejected: "Paw", "Meow", "Lexi".** Cute, and the kind of wit the copy plan rules out.
- **Japanese.** **解説** is plain, sits clearly apart from the system's 調べる, and describes contextual explanation better than 辞書.
  - **Alternative: 「ねこ解説」.** It keeps the cat but reads like a mascot gimmick.
  - **Rejected: 「猫憶査」.** It isn't a Japanese word, and 猫憶 means nothing to a Japanese reader without the zh-Hans backstory.
- **Traditional Chinese.** **貓憶查** works exactly as it does in zh-Hans. Readers there understand 貓憶 as the brand. No reason to change it.

### 随时随地猫忆查: Explain Anywhere / ほかのアプリで解説

- **English.** It mirrors the Chinese and names the benefit.
- **Japanese.** 「ほかのアプリで解説」 is plain and says where the feature works.
  - **Alternative: 「どこでも解説」.** Shorter, but the どこでも〜 pattern carries a strong Doraemon echo.

### 小黑猫 and 小白猫: the black cat and the white cat / 黒ねこ and 白ねこ

- **English.** The Chinese names are descriptions, so the English should be too. "Write to the black cat" is storybook-plain and needs no explanation.
  - **She, not it:** the black cat is "she" in the lore. Use "she" in any English line that needs a pronoun.
  - **Rejected: "Kuro and Shiro".** These are Japanese names that English readers can't decode, and they add an exotic layer the original doesn't have.
  - **Rejected: "Ink and Snow".** Invented poetry.
- **Japanese.** Hiragana ねこ keeps the softness of 小 without the Chinese diminutive, which reads oddly in Japanese.
  - **Avoid クロネコ.** It is strongly associated with Yamato Transport's black-cat mascot and marks.
  - **Avoid 黒猫 in kanji.** It's fine but heavier, and evokes literary associations (Poe, Sōseki) that are a different mood.
- **Gender in Japanese** needs no pronouns. Lines refer to 黒ねこ by name.

### 词汇足迹: Saved words / 単語の足あと

- **English.** The widget already titles the same data "Saved words". One name for one thing beats a second, cleverer one.
  - **Alternative: "Footprints".** It keeps 足迹 and the paw imagery, but needs the heat map to explain it.
- **Japanese.** 足あと is everyday Japanese for "a record of where you've been", so the metaphor survives intact and needs no explanation.

### 每日练笔: Daily writing / 今日のひとこと

- **Japanese.** 「作文」 sounds like school homework. The exercise is a message of up to about 140 characters to the cat, so 「ひとこと」 (a few words) is truer to it.
  - **Alternative: 「毎日の作文」.** It is more literal.

### 词汇仓库: Word bank / 単語帳

- **Japanese.** 単語帳 is every Japanese learner's vocabulary notebook, which is exactly what this is.
- **English.** "Word bank" is clear.
  - **Alternative: "Word list".** Plainer, but it suggests a fixed list rather than a store that grows.

### 圈选查词: Circle to Explain / 囲んで解説

- It pairs with 猫忆查's new names, so the two Pencil and selection paths read as one feature.
- **Avoid "Circle to Search".** That is Google's feature name.

### Plan names

- English names exist and stay.
- **Japanese** uses katakana, which App Store subscription names conventionally use.
- **語言學人** stays in Traditional Chinese. In English the tier is "Polyglot", not "Linguist". That mismatch already exists in zh-Hans, so we don't fix it here.

## Checks before adopting

1. **Trademarks.** Run a search for the final English and Japanese feature names in classes 9 and 41, at least for Explain Anywhere, 単語の足あと and Circle to Explain. Generic descriptors such as Explain, Highlight and 解説 aren't registrable, so the brand stays "Leximory".
2. **On-device menu check.** On a device in each language, confirm the selection menu reads as distinct items:
   - English: Look Up · **Explain** · Highlight.
   - Japanese: 調べる · **解説** · ハイライト.
   - Traditional Chinese: 查詢 · **貓憶查** · 螢光筆.
3. **App Intents phrases.** They must include the app name (Apple's requirement), for example "Explain with Leximory" and 「Leximoryで解説」.
