# Copy plan for English, Japanese and Traditional Chinese

Drafted 16 December 2026. This plan covers the interface copy for the [internationalization plan](i18n-plan.md). It covers how Leximory sounds today, the rules the new copy follows, what it must never sound like, the process, and sample translations that set the bar. Brand names follow [brand names](i18n-brand-names.md). 猫忆查 is Gloss / 読み解く / 貓憶查, and the cats are the black cat and the white cat / こぐろ and こじろ / 小黑貓 and 小白貓.

## 1. How Leximory sounds today

The source is all 729 unique app-authored Chinese strings in `apps/leximory-ios`, excluding tests and fixtures. The copy rules in `DESIGN.md` ("Name the action or result in the user's terms"), the README and `AGENTS.md` apply throughout. What the strings show:

| Trait | Evidence | Rule it implies |
| --- | --- | --- |
| **Calm, never apologetic** | 0 × 抱歉, 对不起, 糟糕 or 哎呀; 失败 appears once; 错误 never | Never apologize, never dramatize. State what happened |
| **Errors say what didn't happen, then what to do** | 41 × 未能…, 43 × 无法…, 38 × 暂时…; e.g. 未能保存网页, 暂时无法打开文章，请联网后重试。 | One clause for the result and one for the remedy. Name no cause the user can't act on |
| **Their work is safe** | 已输入的内容会保留, 书签和词汇会保留, 荧光笔摘录会保留, 草稿已保留 | Say explicitly what is kept, wherever loss is a worry |
| **Informal, respectful "you"** | 你 × 24; 您 × 0 | A friendly peer, not a service desk |
| **Short labels, verb first** | 保存, 重试, 恢复默认, 收起键盘, 存为链接书签 | Buttons are verbs or verb phrases, with no period |
| **Loading names the thing, without ellipses** | 正在提取正文, 正在打开电子书, 正在理解语境 | "Verb-ing the thing". No "…", no "please wait" |
| **Confirmation = question title + consequence + verb** | 删除文章？ / 删除后无法恢复，已存词汇会保留。 / 删除 | Title asks the question. The message states the irreversible part and what survives. The button repeats the verb, never just "OK" |
| **Exact numbers** | 上限 15 MB, 每次生成消耗 1 额度, 大约两分钟 | Give the number. Never write "a little" or "some" |
| **Warmth is rare and placed** | 3 exclamation marks; 噢 twice (onboarding and the vocabulary check); one emoji (你好 👋); literary lines only in display copy (温故而知新, 把喜欢的内容留下来, 在词语的花园漫步) | Warmth belongs in display copy and the cat's lines. Interface copy stays plain |
| **System names in corner brackets** | 「屏幕使用时间」, 「轻点背面」, 「荧光笔」 | Quote UI and system names exactly as the system spells them |
| **No implementation detail** | No sync timestamps, cache or download language | The same in every language |

The English widget copy already in the app follows the same voice: "Saved words", "Your saved words over the last 30 days.", "Open the app to see your saved words." It's plain, sentence case and complete. It sets the English baseline.

## 2. Rules for every language

1. **Translate the function, not the words.** Every catalog entry carries a comment with the screen, the role (button, title, error, empty state, alert, accessibility label), the maximum width, and the intent in one line. Copy is written from that comment and the zh-Hans source together.
2. **Keep the patterns in section 1.** An error in Japanese still has the result and the remedy. A confirmation in English still says what survives. Pattern parity matters more than literal fidelity.
3. **Shorter is better.** If a word adds nothing the user needs, cut it. Never pad copy to sound friendly.
4. **Use Apple's own terms** for everything the system names: Settings app, Shortcuts, Back Tap, Screen Time, Home Screen, Dock, Look Up and Copy, and the App Store. Use Apple's published localization glossaries for each language as the source of truth, then verify on a device set to that language. A Japanese reader who follows our instruction to find 「背面タップ」 must find exactly that word in Settings.
5. **One term, one meaning, everywhere.** Folder is always Folder, and allowance is always the same word. The glossary (section 6) is binding, and the copy lint (section 7) enforces it.
6. **Leximory's own words keep their roles.** Mapping 文件夹 to folder, 词汇 to word, 释义 to meaning, 注解 to annotation and 设定 to settings stays consistent with the web app's concepts.
7. **No new warmth.** Warmth appears only where the Chinese has it (the cat, slogans, empty-state headlines, the greeting). Don't add jokes, exclamation marks, emoji or encouragement that the source doesn't have.
8. **Write for adults reading a calm app.** No growth-hacking verbs and no urgency.

## 3. What the copy must never sound like

These are the tells of machine-written or over-produced copy. The lint (section 7) flags them, and review rejects them.

### English

- **Hype verbs and nouns:** unlock, unleash, supercharge, elevate, empower, seamless(ly), effortless(ly), journey, embark, dive in, discover the power, level up, game-changer, magic.
- **Fake friendliness:** Oops, Uh-oh, Whoops, Yay, Hooray, "Let's…", "Ready to…?", "You've got this", "Great job!", "Awesome".
- **Apology and blame:** Sorry, Unfortunately, "Something went wrong" without the thing, "An error occurred", "Failed to…", "Invalid…".
- **Filler:** please (in errors and instructions), simply, just, easily, quickly, "in order to", "at this time", "currently".
- **Typography:** title case in buttons and labels (use sentence case, matching the existing widget copy). No exclamation marks outside the cat's lines and the greeting. No em-dash chains, no ellipses in loading labels, no trailing periods on labels. Use curly quotes.
- **Wordplay for its own sake.** Leximory's Chinese puns are not a license to invent English ones. Transcreate a pun only where the Chinese line is display copy built on one, and only if the English line reads naturally without the joke.

### Japanese

- **Excessive keigo:** 申し訳ございません, 恐れ入りますが, いたします chains. Use です/ます and 〜してください. Never apologize for a network problem.
- **Cheerleading:** さあ, 〜しましょう！ (outside the cat), 〜ちゃおう, emoticons.
- **Katakana buzzwords:** シームレス, エンパワー, ジャーニー, パワフル, スマートに. Prefer native words (学習, 記録, 保存).
- **Translationese:** 〜することができます where 〜できます suffices; 〜を行う for plain verbs; あなたの on every noun (omit the possessive, as Japanese naturally does); calques of Chinese 四字 phrasing. Exception: established 四字熟語 that Japanese readers own, such as 温故知新.
- **Typography:** full-width 。、「」 and ？ in CJK runs. Half-width digits and Latin. No space between Japanese and Latin unless Apple's own Japanese UI uses one for that term. No exclamation marks in errors.

### Traditional Chinese (Taiwan usage)

- **Mainland vocabulary.** Write the Taiwan term instead. The lint lists these:

  | Mainland | Taiwan |
  | --- | --- |
  | 信息 | 資訊 |
  | 视频 | 影片 |
  | 软件 | 軟體 |
  | 网络 | 網路 |
  | 屏幕 | 螢幕 |
  | 默认 | 預設 |
  | 设置 | 設定 |
  | 链接 | 連結 |
  | 文件夹 | 資料夾 |
  | 登录 | 登入 |
  | 账号 | 帳號 |
  | 保存 | 儲存 |
  | 打开 | 開啟 (or 打開 where Apple Taiwan uses it) |
  | 加载 | 載入 |
  | 搜索 | 搜尋 |
  | 质量 | 品質 |
  | 支持 (as support) | 支援 |
  | 用户 | 使用者 |
  | 点击 | 點一下 or 點按 (as Apple Taiwan does) |
  | 数据 | 資料 |
  | 注释 | 註解 |
  | 生成 | 產生 (where Apple uses it) |
  | 程序 | 程式 |

- **Converter artefacts.** Never ship raw OpenCC output. Watch the one-to-many characters: 发 (發 or 髮), 后 (後 or 后), 里 (裡 or 里), 台 (台 or 臺), 面 (面 or 麵), 干 (乾, 幹 or 干), 只 (只 or 隻), 系 (系, 係 or 繫).
- **Translationese and formality:** 进行 or 作出 plus a noun; 您 (use 你, as Apple Taiwan does and as Leximory does now).
- **Typography:** full-width punctuation, with 「」 and nested 『』. Spacing between Han and Latin follows the existing zh-Hans strings (`AI 注解`, `15 MB`).
- **Particles:** 喔 replaces 噢 in the two places the source uses it, and nowhere else.

## 4. Patterns by language

These are the canonical templates. A string that fits a pattern uses its template.

| Pattern | zh-Hans (source) | English | 日本語 | 繁體中文 |
| --- | --- | --- | --- | --- |
| Action didn't complete | 未能保存网页 | Couldn't save the page | ページを保存できませんでした | 未能儲存網頁 |
| Temporary, with remedy | 暂时无法打开文章，请联网后重试。 | Can't open the article right now. Connect to the internet and try again. | 記事を開けません。インターネットに接続して、もう一度お試しください。 | 暫時無法開啟文章，請連上網路後重試。 |
| Input is safe | 正文暂时无法读取。请重新打开正文后重试，已输入的内容会保留。 | Can't read the text right now. Reopen it and try again. What you've typed is kept. | 本文を読み込めません。開き直して、もう一度お試しください。入力した内容は残ります。 | 暫時無法讀取內文。請重新開啟內文後重試，已輸入的內容會保留。 |
| Loading | 正在提取正文 | Extracting text | 本文を取り出しています | 正在擷取內文 |
| Destructive confirmation (title) | 删除文章？ | Delete article? | 記事を削除しますか？ | 要刪除文章嗎？ |
| Destructive confirmation (message) | 删除后无法恢复，已存词汇会保留。 | This can't be undone. Saved words are kept. | 削除すると元に戻せません。保存した単語は残ります。 | 刪除後無法復原，已儲存的詞彙會保留。 |
| Empty state (title and body) | 还没有书签 / 保存网页，或打开一本电子书。 | No bookmarks yet / Save a web page or open an ebook. | ブックマークはまだありません / Webページを保存するか、電子書籍を開いてください。 | 還沒有書籤 / 儲存網頁，或開啟一本電子書。 |
| Quota | 本期 AI 注解额度已用完，3天后重置。 | You've used this period's AI annotations. They reset in 3 days. | 今期のAI注釈の枠を使い切りました。3日後にリセットされます。 | 本期 AI 註解額度已用完，3 天後重置。 |
| Cost notice | 每次生成消耗 1 额度。生成时可关闭目录继续阅读。 | Each run uses 1 from your AI allowance. You can close the contents and keep reading. | 1回の作成でAIの枠を1使います。作成中も目次を閉じて読み続けられます。 | 每次產生會使用 1 點額度。產生時可關閉目錄繼續閱讀。 |
| Clear data (title) | 清除所有浏览数据？ | Clear all browsing data? | すべての閲覧データを消去しますか？ | 要清除所有瀏覽資料嗎？ |
| Clear data (message) | 将清除浏览记录、Cookie 和网站数据，并退出网站登录。书签和词汇会保留。 | This clears your history, cookies and website data, and signs you out of websites. Bookmarks and words are kept. | 履歴、Cookie、Webサイトのデータを消去し、Webサイトからサインアウトします。ブックマークと単語は残ります。 | 將清除瀏覽紀錄、Cookie 和網站資料，並登出網站。書籤和詞彙會保留。 |
| Progress reassurance | 大约两分钟，进度自动保存 | About two minutes. Your progress is saved as you go | 約2分。進み具合は自動で保存されます | 大約兩分鐘，進度會自動儲存 |
| Instructions | 知道语汇的意思选「认识」，不确定就选「不认识」，有时会抽查词义。中间会混入几个编造的词噢！ | Choose “I know it” if you know the meaning, and “I don't know it” if you're not sure. Some answers are checked, and a few words are made up. | 意味がわかれば「知っている」、自信がなければ「知らない」を選んでください。意味を確かめる問題もあります。作られた単語もいくつか混ざっています。 | 知道意思就選「認識」，不確定就選「不認識」，有時會抽查詞義。中間會混入幾個編造的詞喔！ |
| Consent | 免费体验 20 次猫忆查。允许将所选词句交由第三方 AI 生成释义吗？ | You can gloss 20 selections free. Allow Leximory to send the selected text to a third-party AI service to gloss it? | 「読み解く」を20回まで無料で試せます。選択した語句を外部のAIサービスに送信して、読み解くことを許可しますか？ | 可免費體驗 20 次貓憶查。要允許將所選字詞交由第三方 AI 產生釋義嗎？ |
| Field labels | 释义 · 语源 · 同源词 | Meaning · Origin · Same root | 意味・語源・同語源 | 釋義・語源・同源詞 |
| Account | 登录 / 退出登录？ | Sign in / Sign out? | サインイン / サインアウトしますか？ | 登入 / 要登出嗎？ |
| Greeting | 你好 👋 | Hello 👋 | こんにちは 👋 | 你好 👋 |

Notes on the table:

- **The instruction row in English:** the source's 噢！ is a small smile about the made-up words. The English keeps the information and drops the exclamation, because English UI cheer reads as forced. Taiwan keeps 喔！ because it carries the same register there. Japanese drops it for the same reason as English.
- **"Same root"** is chosen over "Cognates" (jargon) and "Related words" (inaccurate): 同源词 shows words that share a root.
- **The Japanese system words** サインイン and Webページ follow Apple's Japanese UI, not common web usage such as ログイン.

## 5. Display and hero copy (transcreation)

These about 40 strings are written, not translated. Each gets two or three options with a one-line rationale. The owner picks one, and a native copywriter polishes the chosen option (D7). My first drafts are below.

| zh-Hans | Where | English | 日本語 | 繁體中文 |
| --- | --- | --- | --- | --- |
| 畅学语言，畅行天下。 | Membership | Learn languages, go anywhere. | ことばを学べば、世界が広がる。 | 暢學語言，暢行天下。 |
| 语言学地学语言 | Membership | *(pun on 语言学)* (a) Learn languages like a linguist. (b) Read the world in its own words. | 言語学的に、言語を学ぶ。 | 語言學地學語言 |
| 温故而知新 | Review sign-in | Look back, learn more. | 温故知新 | 溫故而知新 |
| 把喜欢的内容留下来 | Save sign-in | Keep what you like. | 気に入ったものを、手元に。 | 把喜歡的內容留下來 |
| 开始语言学习之旅 | Registration | Start learning. (*No "journey".*) | 学びをはじめる | 開始語言學習 |
| 阅读时保存词汇，明天在这里回忆旧知。 | Review empty state | Save words as you read. Review them here tomorrow. | 読みながら単語を保存すると、翌日ここで復習できます。 | 閱讀時儲存詞彙，明天在這裡溫習。 |
| 完成 60% 翻译即可与小黑猫谈心！ | Review | Finish 60% of the translations to talk with the black cat. | 翻訳を6割終えると、こぐろとおしゃべりできます。 | 完成 60% 翻譯，就能和小黑貓談心！ |

Some English lines deliberately lose the Chinese's literary weight. A plain English line beats a grand one.

**The cat persona** (review prompts, placeholders and feedback) gets its own one-page voice sheet per language, written from the existing brief (娴静、探问、好奇: quiet, curious, asking). The cat writes short sentences and asks rather than tells, with no catchphrases or puns. The same sheet goes into the review prompts (i18n-plan 3.5), so the model and the interface speak with one voice.

## 6. Glossary (binding once the owner approves it)

The glossary is stored as `docs/native-ios/i18n-glossary.md` and as the lint's term table. The first entries:

| zh-Hans | English | 日本語 | 繁體中文 | Note |
| --- | --- | --- | --- | --- |
| 文件夹 (library) | folder | フォルダ | 資料夾 | The app already calls libraries 文件夹 |
| 我的书签 | My Bookmarks | ブックマーク | 我的書籤 | |
| 词汇 / 生词 | words / saved words | 単語 / 保存した単語 | 詞彙 / 生詞 | |
| 释义 | meaning | 意味 | 釋義 | |
| 注解, 注释 | annotation(s) | 注釈 | 註解 | |
| 预注释 | pre-annotation (UI: "annotate in advance") | 事前注釈 | 預先註解 | Avoid jargon in labels |
| 额度 | allowance | 枠 | 額度 | Matches the README's "allowance" |
| AI 朗读 | AI read-aloud | AI読み上げ | AI 朗讀 | |
| 荧光笔 | Highlight | ハイライト | 螢光筆 | |
| 设定 | Settings | 設定 | 設定 | |
| 每日复习 | Daily review | 毎日の復習 | 每日複習 | |
| 每日练笔 | Daily writing | 今日のひとこと | 每日練筆 | Proposed |
| 词汇量 | vocabulary size | 語彙数 | 詞彙量 | |
| 注解词汇难度 | Annotation level | 注釈のレベル | 註解詞彙難度 | |
| 猫忆查 | Gloss | 読み解く | 貓憶查 | Approved |
| 随时随地猫忆查 | Gloss Anywhere | ほかのアプリで読み解く | 隨時隨地貓憶查 | Follows 猫忆查 |
| 圈选查词 | Circle to Gloss | 囲んで読み解く | 圈選查詞 | Follows 猫忆查 |
| 小黑猫 | the black cat (she) | こぐろ | 小黑貓 | Approved. Never クロネコ |
| 小白猫 | the white cat (he) | こじろ | 小白貓 | Matches こぐろ; owner to confirm |
| 词汇足迹 | Saved words | 単語の足あと | 詞彙足跡 | Proposed |
| 词汇仓库 | Word bank | 単語帳 | 詞彙倉庫 | Proposed |
| Plan names | Beginner / Bilingual / Polyglot | ビギナー / バイリンガル / ポリグロット | 初學者 / 雙語者 / 語言學人 | The English names already exist in `PLAN_LABELS` |

## 7. Process

1. **Annotate the catalog.** The extraction script (i18n-plan 3.1) writes each string's file and line. I add role, width budget and intent comments. *About 1 day.*
2. **Draft English** from zh-Hans, following sections 2–4. English becomes the development language and the key text. *About 2 days.*
3. **Draft Japanese and Traditional Chinese** from zh-Hans directly, with English as a reference only. Translating through English drifts: 释义 becomes "definition" becomes 定義, which is wrong for a learner's gloss. *About 2 days each.*
4. **Lint.** `scripts/check-copy.py` runs in the iOS test target. It checks:
   - section 3's banned terms per language;
   - Taiwan terms in zh-Hant;
   - glossary consistency;
   - placeholder parity;
   - plural variants for counted English strings;
   - punctuation width;
   - sentence case in English labels;
   - no trailing period on labels and no ellipsis in loading labels;
   - width budget against the comment.

   *0.5 day to build.*
5. **Read in context.** Render every screen in each locale with the screenshot matrix (i18n-plan 3.10) and read the copy on the screen, not in a spreadsheet. Fix truncation by rewriting shorter, never by shrinking type. *1 day per locale.*
6. **Native review** by a reviewer the owner chooses for each language: about 2 days for review plus 1 day in context on TestFlight. Reviewers get this document, the glossary and the cat sheet. They are asked one question per string: *would a good native app say this?*
7. **Lock.** After release, zh-Hans stays the source of meaning. Any copy change lands in all four languages in the same PR, or the lint fails on the missing ones.

**Total:** about 9 working days of drafting and tooling on my side, plus the owner's picks for section 5 and the reviewers' time.

## 8. Engineering issues the copy work depends on

- **System menu items are recognized by title.** `ReadingTextView.swift:43-54` finds Look Up, Copy, Translate, Search Web and Find Selection by matching their *displayed titles* in Chinese and English only (查询, 拷貝, Copy…). On a Japanese device (調べる, コピー, 翻訳) the matches fail. The learning menu would then show system actions it means to hide, and lose the Look Up icon swap. Match by `UIMenu.Identifier` and `UICommand`/`UIAction` selectors and identifiers instead; the code already does this for `.lookup`. Keep the title fallback only where the system gives nothing else, and test it on all four device languages. This goes in phase 1.
- **Interpolated sentences** (61 strings) become single catalog entries with arguments before any translation starts. Otherwise word order breaks (i18n-plan 3.1).
- **Strings formatted on the server** (`M月D日`, error messages) move to the client first. Otherwise the copy above never reaches the screen.
