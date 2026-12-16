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
| **猫忆查** | Contextual AI lookup (selection menu, Shortcuts, Pencil) | **Gloss** | **読み解く** | **貓憶查** |
| **随时随地猫忆查** | 猫忆查 in other apps, through Shortcuts | **Gloss Anywhere** | **ほかのアプリで読み解く** | **隨時隨地貓憶查** |
| **小黑猫** | The companion who replies in review (she) | **the black cat** | **こくろ** (pending native check) | **小黑貓** |
| **小白猫** | The reader's voice in review (he) | **the white cat** | **こしろ** (pending native check) | **小白貓** |
| **词汇足迹** | Home heat map of words saved per day | **Saved words** | **単語の足あと** | **詞彙足跡** |
| **每日练笔** | Short daily note to the black cat | **Daily writing** | **今日のひとこと** | **每日練筆** |
| **荧光笔** | Highlight passages in ebooks and articles | **Highlight** | **ハイライト** | **螢光筆** |
| **词汇仓库** | Per-language store for unfiled words | **Word bank** | **単語帳** | **詞彙倉庫** |
| **圈选查词** | Circle a word with Apple Pencil to look it up | **Circle to Gloss** | **囲んで読み解く** | **圈選查詞** |
| **初学者 / 双语者 / 语言学人** | Plans | Beginner / Bilingual / Polyglot (already in `PLAN_LABELS`) | ビギナー / バイリンガル / ポリグロット | 初學者 / 雙語者 / 語言學人 |
| Story line | Review lore, prompts | **In Leximory, language is what connects hearts.** | **Leximoryでは、ことばが心をつなぐ。** | 「在貓憶的世界裡，語言是心靈的紐帶」 |

## Reasoning and alternatives

### 猫忆查: Gloss / 読み解く / 貓憶查 (revised)

A first draft proposed Explain / 解説. Those are accurate but generic: they could name any chatbot button. They lose what makes 猫忆查 Leximory's own:

- **It reads the word in its sentence.** It gives the sense *here*, not a dictionary's list.
- **It returns a small editorial entry:** headword, contextual meaning, pronunciation, an example, the word's origin and its root family.
- **The entry is kept for review,** which is the 忆 (memory) of 猫忆.

The name should come from the same paper-and-ink world as the rest of Leximory: Garamond, covers, annotations in the margin.

**English: Gloss** (approved by the owner, 16 December 2026)

- **Why it fits:** a gloss is the scholar's note written beside a word in a text to explain it *there*. It is the oldest name for exactly what this feature produces, and the trade Leximory's reading surfaces imitate. It is one short word and sits clearly apart from the system's Look Up. In the display-font accent that `DESIGN.md` reserves for this action it reads as a mark of the house, not a utility.
- **In sentences:** "Gloss a word", "Gloss with Leximory" (App Intent), "Gloss Anywhere", "Circle to Gloss", "20 free glosses".
- **Risks:**
  - Some intermediate learners won't know the word.
  - "Gloss over" means to skip lightly.

  Both are handled by the one-line description on the first-use consent sheet: "Gloss explains a word in its sentence: what it means here, how it sounds, where it comes from." A vocabulary app teaching one good word through its own button is in character.
- **Alternatives:**
  - **Close Read.** From *close reading*, the critic's term for attending to words in context. It is sophisticated, but two words, and it names an activity rather than the result.
  - **Leximory.** Just the app name, as Translate or Share are just verbs. It is the most ownable, but vague in sentences.
  - **Marginalia.** Evocative, but too long for a menu and plural by nature.

**日本語: 読み解く** (approved by the owner, 16 December 2026)

- **Why it fits:** 読み解く means to read something and work out what it means *in its setting*: context, nuance and background. That is the feature's whole point. It is an everyday verb with literary weight, used for texts, poems and history. It stands apart from 調べる (fetch a definition), and it is a verb, like the other menu items.
- **In use:** 「Leximoryで読み解く」, 「ほかのアプリで読み解く」, 「囲んで読み解く」, and 「読み解きを20回まで無料で試せます」.
- **Alternatives:**
  - **語釈.** The precise scholarly term for glossing words in a text, the exact counterpart of *gloss*. But it is academic, and many readers would hesitate over its reading (ごしゃく).
  - **注釈を見る.** Plain and accurate, but it collides with the existing name for annotations in general.
  - **Rejected: ねこ解説 and 猫憶査,** because ねこ解説 reads like a mascot gimmick and 猫憶 means nothing to a Japanese reader.

**繁體中文: 貓憶查,** unchanged. The brand-plus-verb construction works there as it does in zh-Hans.

### 随时随地猫忆查: Gloss Anywhere / ほかのアプリで読み解く

- **Rationale:** these follow the 猫忆查 names.
- **Alternative: 「どこでも読み解く」.** Shorter, but the どこでも〜 pattern carries a strong Doraemon echo.

### 小黑猫 and 小白猫: the black cat and the white cat / 黒ねこ and 白ねこ

- **English.** The Chinese names are descriptions, so the English should be too. "Write to the black cat" is storybook-plain and needs no explanation.
  - **She, not it:** the black cat is "she" in the lore. Use "she" in any English line that needs a pronoun.
  - **Rejected: "Kuro and Shiro".** These are Japanese names that English readers can't decode, and they add an exotic layer the original doesn't have.
  - **Rejected: "Ink and Snow".** Invented poetry.
- **Japanese.** Hiragana ねこ keeps the softness of 小 without the Chinese diminutive, which reads oddly in Japanese.
  - **Avoid クロネコ.** It is strongly associated with Yamato Transport's black-cat mascot and marks.
  - **Avoid 黒猫 in kanji.** It's fine but heavier, and evokes literary associations (Poe, Sōseki) that are a different mood.
- **Gender in Japanese** needs no pronouns. Lines refer to こくろ by name.

**Owner proposal: こくろ and こしろ** (recommended, pending a native check)

- **Why it fits:** こくろ reads 小 + 黒 the way 小黑猫 reads 小 + 黑: a small black cat, made into a name. In Japanese a name carries the character better than the description 黒ねこ. The *ko-* prefix is a natural affectionate pattern for pet names.
- **It echoes the story.** こくろ sits one sound away from こころ (heart). That is quiet, not a pun you have to get, and it fits the story's line about language linking hearts. Don't explain it anywhere in the copy.
- **Pair it with こしろ for the white cat,** so the two names stay as symmetrical as 小黑猫 and 小白猫. こしろ also sounds like a familiar given name (小四郎), which suits his warmer, plainer role.
- **Write both in hiragana.** Katakana コクロ looks like a product or a robot. Hiragana keeps the quiet, curious voice of the persona brief.
- **Things to check with a native reader:**
  1. As a compound, 小黒 normally voices to こぐろ (it is a surname read おぐろ or こぐろ). Confirm that unvoiced こくろ reads as a deliberate name, not a typo.
  2. In running text, a hiragana name can blur into the words around it, as in 「こくろの返事」 and 「こくろとおしゃべり」. Check these in context. If the name blurs, set it in the display face or bracket it 「こくろ」 on first mention per screen.
  3. Search for existing characters, products and marks named こくろ or コクロ.
- **English stays "the black cat" and "the white cat".** A transliterated Kokuro would mean nothing to English readers. The pair is descriptive in Chinese and English and named only in Japanese, where naming reads most natural.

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

### 圈选查词: Circle to Gloss / 囲んで読み解く

- These pair with 猫忆查's names, so the Pencil and selection paths read as one feature.
- **Avoid "Circle to Search".** That is Google's feature name.

### Plan names

- English names exist and stay.
- **Japanese** uses katakana, which App Store subscription names conventionally use.
- **語言學人** stays in Traditional Chinese. In English the tier is "Polyglot", not "Linguist". That mismatch already exists in zh-Hans, so we don't fix it here.

## Checks before adopting

1. **Trademarks.** Run a search for the final English and Japanese feature names in classes 9 and 41, at least for Gloss Anywhere, Circle to Gloss and 単語の足あと. Generic words such as Gloss, Highlight and 読み解く aren't registrable, so the brand stays "Leximory".
2. **On-device menu check.** On a device in each language, confirm the selection menu reads as distinct items:
   - English: Look Up · **Gloss** · Highlight.
   - Japanese: 調べる · **読み解く** · ハイライト.
   - Traditional Chinese: 查詢 · **貓憶查** · 螢光筆.
3. **App Intents phrases.** They must include the app name (Apple's requirement), for example "Gloss with Leximory" and 「Leximoryで読み解く」.
