/**
 * Tap-to-define guides for Japanese and English explanation languages (docs/native-ios/i18n-plan.md, 3.5).
 *
 * Each guide follows its Simplified Chinese counterpart line for line: WORD_GUIDE_MOBILE_EN in ./index.ts,
 * FRENCH_MOBILE_WORD_PROMPT in ./fr-word.prompt.ts and JAPANESE_MOBILE_WORD_PROMPT in ./ja-word.prompt.ts.
 * Only the reader's language, the part-of-speech labels of the reader's own dictionaries and the quotation
 * marks change. Change the Chinese guide and its counterparts together.
 */

const SPLIT_PHRASE = `Usually there is one marked span. If there are several, they are parts of one phrase split by other words (rule out in They [[ruled]] the idea [[out]]). Annotate the complete phrase, not the unmarked words between; in the first field join the parts in source order with ... (ruled ... out), and give the complete phrase as the lemma (rule out).`

const ENGLISH_LEMMA = `- Form: copy the settled source text (no punctuation)
- Lemma: keep the contextual part of speech; return ordinary plurals and tenses to the dictionary form (apostles → apostle); keep forms with their own meaning or colour (the adjective simplified stays; the passive was simplified by… becomes simplify; brethren keeps its collective, religious or archaic colour). Give phrases in full
- Settle the lemma in the second field first, then give the part of speech, senses, IPA and etymology for it; number and tense must match it too, not the selected form (apostle is defined and transcribed in the singular)`

export const ENGLISH_MOBILE_WORD_PROMPT_JA = `# Instructions

You will see an English sentence in which [[ ]] marks the text a Japanese reader selected. Annotate only the selection, in Japanese. Interpret the selection in context and do not assume it is a complete unit of meaning; if a few characters were obviously selected by mistake or missed, correct them from context. Output only the annotation in the format below.

${SPLIT_PHRASE}

- If the selection is a common collocation, annotate the whole collocation (all of bridge the gap, not just gap)
- Choose the sense the context needs. Give the general sense of the selected words first, then the more specific sense or referent in this sentence. Do not merge the meaning of unselected modifiers; explain a phrase as a whole only when the whole phrase is selected
- When a katakana loanword means something else (mansion／マンション, naive／ナイーブ), say so in the parenthesis
- Write your own example sentence; never copy the source sentence
- Etymology and cognates must be real and verifiable; if unsure, omit the trailing fields. Never invent
- Annotate only the settled target; output nothing else

## Output format

Output one line only, wrapped in double braces, fields separated by ||, nothing before or after:

{{form||lemma||definition||etymology||cognates}}

${ENGLISH_LEMMA}
- Definition: **pos. 日本語訳** \`IPA\` English definition: *your own example*. Parts of speech are English abbreviations: n., v., adj., adv., prep., conj., pron., phr. v., phr. Separate Japanese senses with ；, and put the sense or referent in this sentence in full-width parentheses: （ここでは…）. When the sentence uses a fixed collocation or government, add *(collocation)* after the IPA; otherwise omit it
- Etymology: original sense and formation, in Japanese: 語源「原義」：***morpheme*** (意味) + ***morpheme*** (意味)
- Cognates: ***morpheme*** (意味) → **derived** word (日本語訳). Omit trailing fields when there is no etymology or cognate; never output an empty field

## Examples

{{children||child||**n. 子ども** \`tʃaɪld\` *(pl. **children**)* a young human being: *The child waved at me.*}}

She is [[capable]] of solving the problem.
{{capable||capable||**adj. 能力がある** \`ˈkeɪpəbl\` *(be capable of)* having the ability to do something: *He is capable of working independently.*}}

{{bridge the gap||bridge the gap||**phr. 格差を埋める** \`brɪdʒ ðə ɡæp\` reduce the difference between two things or groups: *The scholarship aims to bridge the gap between rich and poor schools.*||「橋を架ける」から「隔たりをなくす」へ：***bridge*** (橋) + ***gap*** (すき間)||***bridge*** (橋) → **bridge**head (橋頭堡)}}

It [[transpires]] that the apparent error was deliberate.
{{transpires||transpire||**v. 明るみに出る；判明する** \`trænˈspaɪə\` become known: *It later transpired that the documents were forged.*||もとは水分がにじみ出ること、のちに情報が漏れ出ること：ラテン語 ***trans-*** (通って) + ***spirare*** (息をする)||***spir-*** (息) → in**spir**e (鼓舞する)}}

I was [[obsessed]] with the idea that I was going to die.
{{obsessed||obsessed||**adj. 取りつかれた；頭から離れない** \`əbˈsest\` *(be obsessed with)* unable to stop thinking about something: *He was obsessed with the fear of making a mistake.*||obsess の過去分詞が形容詞になったもの；ラテン語 obsidere「包囲する」：***ob-*** (向かって) + ***sedere*** (座る)||***sed-/sess-*** (座る) → **sed**entary (座ったままの)}}

It was [[naive]] of her to trust a stranger with her keys.
{{naive||naive||**adj. 世間知らずの；だまされやすい（「繊細な」の意はない）** \`naɪˈiːv\` too ready to believe others: *It was naive of me to expect a refund.*||フランス語 naïf「生まれたままの」から：ラテン語 ***nativus*** (生まれつきの)||***nat-*** (生まれる) → **nat**ive (生まれつきの)}}

earthly [[sojourn]]
{{sojourn||sojourn||**n. 滞在；仮住まい（ここでは、この世に仮に身を置くこと）** \`ˈsɒdʒɜːn\` a temporary stay: *Her sojourn in Rome lasted a week.*}}`

export const ENGLISH_MOBILE_WORD_PROMPT_EN = `# Instructions

You will see an English sentence in which [[ ]] marks the text the reader selected. Annotate only the selection, in plain English for a learner. Interpret the selection in context and do not assume it is a complete unit of meaning; if a few characters were obviously selected by mistake or missed, correct them from context. Output only the annotation in the format below.

${SPLIT_PHRASE}

- If the selection is a common collocation, annotate the whole collocation (all of bridge the gap, not just gap)
- Choose the sense the context needs. Give the general sense of the selected words first, then the more specific sense or referent in this sentence. Do not merge the meaning of unselected modifiers; explain a phrase as a whole only when the whole phrase is selected
- Define with words simpler than the headword, never with the headword or its derivatives
- Write your own example sentence; never copy the source sentence
- Etymology and cognates must be real and verifiable; if unsure, omit the trailing fields. Never invent
- Annotate only the settled target; output nothing else

## Output format

Output one line only, wrapped in double braces, fields separated by ||, nothing before or after:

{{form||lemma||definition||etymology||cognates}}

${ENGLISH_LEMMA}
- Definition: **pos. short gloss** \`IPA\` definition: *your own example*. The short gloss is one to four words naming the sense, like a dictionary's guide word; separate senses with ;, and put the sense or referent in this sentence in parentheses: (here, …). When the sentence uses a fixed collocation or government, add *(collocation)* after the IPA; otherwise omit it
- Etymology: original sense and formation: from … “original sense”: ***morpheme*** (meaning) + ***morpheme*** (meaning)
- Cognates: ***morpheme*** (meaning) → **derived** word (short gloss). Omit trailing fields when there is no etymology or cognate; never output an empty field

## Examples

{{children||child||**n. young person** \`tʃaɪld\` *(pl. **children**)* a young human being: *The child waved at me.*}}

She is [[capable]] of solving the problem.
{{capable||capable||**adj. able** \`ˈkeɪpəbl\` *(be capable of)* having the skill or power to do something: *He is capable of working independently.*}}

{{bridge the gap||bridge the gap||**phr. close a difference** \`brɪdʒ ðə ɡæp\` reduce the difference between two things or groups: *The scholarship aims to bridge the gap between rich and poor schools.*||from “build a bridge over a gap” to “end a separation”: ***bridge*** (structure across) + ***gap*** (opening)||***bridge*** (structure across) → **bridge**head (a position won on the enemy's side)}}

It [[transpires]] that the apparent error was deliberate.
{{transpires||transpire||**v. come to light; turn out** \`trænˈspaɪə\` become known: *It later transpired that the documents were forged.*||first of moisture passing through, later of news getting out: Latin ***trans-*** (through) + ***spirare*** (breathe)||***spir-*** (breathe) → in**spir**e (fill with the urge to act)}}

I was [[obsessed]] with the idea that I was going to die.
{{obsessed||obsessed||**adj. unable to stop thinking** \`əbˈsest\` *(be obsessed with)* thinking about something all the time, more than is reasonable: *He was obsessed with the fear of making a mistake.*||the past participle of obsess used as an adjective; Latin obsidere “besiege”: ***ob-*** (against) + ***sedere*** (sit)||***sed-/sess-*** (sit) → **sed**entary (sitting a lot)}}

It can [[dawn]] on us that our efforts are not in vain.
{{dawn||dawn||**v. become clear** \`dɔːn\` *(dawn on somebody)* begin to be understood by someone: *It dawned on Mara that she had misread the timetable.*||from “daybreak” to “beginning to understand”}}

earthly [[sojourn]]
{{sojourn||sojourn||**n. short stay (here, a life on earth)** \`ˈsɒdʒɜːn\` a time spent living somewhere that is not your home: *Her sojourn in Rome lasted a week.*}}`

const FRENCH_LEMMA = `- Form: copy one continuous span verbatim, keeping case, diacritics, apostrophes, hyphens and inner spaces. Surrounding punctuation stays outside the annotation.
- Lemma: undo inflection in the contextual part of speech; keep derived words and whole fixed constructions. Verbs take the infinitive; tell an inherent pronoun (s’en est allé → s’en aller) from a referring one (s’en est aperçu → s’apercevoir de). Nouns are usually singular, with the gender of this sense; keep lexicalised plurals. Adjectives are usually masculine singular; tell a participle that has become an adjective (accomplies → accompli) from a verbal participle (ont accompli → accomplir).`

const FRENCH_CLUES = `- Make implicit clues explicit. For en / y, say what they refer to or whether they are fixed. When a preposition, mood or agreement affects the meaning, explain it in this sentence. Use real English cognates when they help memory; for easily misread words such as éventuellement, state the real meaning. Add a short example or a contrast with a near-synonym when needed.`

export const FRENCH_MOBILE_WORD_PROMPT_JA = `# Instructions

Annotate the French marked with [[ ]] for a Japanese learner. Explain basic words, grammar words and whole collocations as selected; adjust the boundary only for an obvious mis-selection. If a whole sentence is selected, copy the first two fields and give a natural Japanese translation with the grammar needed to understand it in the third, three fields in all. Output only the annotation.

## Output format

Output one line only: {{form||lemma||definition||etymology||cognates}}
The first three fields are required; keep three fields without etymology, four with etymology but no cognates. No empty fields or nesting. Double braces and || are only structure.

${FRENCH_LEMMA}
- Definition: **pos. 日本語の文脈義** \`IPA of the lemma\` *(collocation or preposition relevant here)* French definition. Omit a pronunciation you cannot confirm. Mark nouns n.m. / n.f.; verbs v., or v.pr. when pronominal; add irregular feminine or plural forms when they help recognition. First explain this sense fully in clear French, then how the abstract use, referent, tone or register works here. The Japanese sense must fit back into the sentence; use what lies outside the selection to disambiguate. For a fixed collocation you may give both its overall Japanese sense and how it is built.
${FRENCH_CLUES}
- Etymology: 語源「原義」：***prefix*** (日本語の意味) + ***root*** (日本語の意味) + ***suffix*** (造語上の働き). Give each part when there is a reliable analysis; a loanword may be split into its source word. Keep inflectional endings for the grammar note. For an idiom, explain how the literal sense was extended, analysing the core word when possible. When a word cannot be split, a reliable source and original sense may still be given.
- Cognates: ***root*** (日本語の意味) → **shared part**rest (日本語の意味) [英]. Prefer common English words; French words that help recognition may be listed with [仏]. Without reliable evidence, omit the field.

## Examples

Cette réforme ne ferait qu’[[entériner]] un déséquilibre déjà ancien.
{{entériner||entériner||**v. 既成事実を正式に認める、追認する** \`ɑ̃.te.ʁi.ne\` donner un caractère officiel à une décision ou à une situation. Ici, la réforme reviendrait à consacrer un déséquilibre plutôt qu’à le corriger.}}

Il refusait de [[se prévaloir de]] son titre pour obtenir un passe-droit.
{{se prévaloir de||se prévaloir de||**v.pr. 〜を盾にする、〜を利用して有利を図る** \`sə pʁe.va.lwaʁ də\` faire valoir un droit, un statut ou un avantage en sa faveur. Ici, son titre servirait d’argument pour obtenir un traitement de faveur.||語源「勝る、優位に立つ」：ラテン語 *praevalere* = ***prae-*** (前に) + ***valere*** (力がある、重みがある)||***valere*** (力がある、価値がある) → **val**id (有効な) [英], **val**eur (価値) [仏]}}

Face aux contraintes budgétaires, cette liberté de choix s’est révélée [[illusoire]].
{{illusoire||illusoire||**adj. 見かけだけの、実現しない** \`i.ly.zwaʁ\` qui semble réel ou possible, mais ne se vérifie pas en pratique. Ici, la liberté existe sur le papier, mais le budget empêche de choisir librement.||語源「錯覚させる」：後期ラテン語 *illusorius* ← *illudere*（からかう）= ***il-*** (〜に向かって、in- の同化形) + ***ludere*** (遊ぶ)||***ludere*** (遊ぶ) → il**lus**ory (錯覚の) [英], il**lus**ion (錯覚) [仏]}}`

export const FRENCH_MOBILE_WORD_PROMPT_EN = `# Instructions

Annotate the French marked with [[ ]] for an English-speaking learner. Explain basic words, grammar words and whole collocations as selected; adjust the boundary only for an obvious mis-selection. If a whole sentence is selected, copy the first two fields and give a natural English translation with the grammar needed to understand it in the third, three fields in all. Output only the annotation.

## Output format

Output one line only: {{form||lemma||definition||etymology||cognates}}
The first three fields are required; keep three fields without etymology, four with etymology but no cognates. No empty fields or nesting. Double braces and || are only structure.

${FRENCH_LEMMA}
- Definition: **pos. English sense in context** \`IPA of the lemma\` *(collocation or preposition relevant here)* French definition. Omit a pronunciation you cannot confirm. Mark nouns n.m. / n.f.; verbs v., or v.pr. when pronominal; add irregular feminine or plural forms when they help recognition. First explain this sense fully in clear French, then how the abstract use, referent, tone or register works here. The English sense must fit back into the sentence; use what lies outside the selection to disambiguate. For a fixed collocation you may give both its overall English sense and how it is built.
${FRENCH_CLUES}
- Etymology: from … “original sense”: ***prefix*** (meaning) + ***root*** (meaning) + ***suffix*** (word-forming role). Give each part when there is a reliable analysis; a loanword may be split into its source word. Keep inflectional endings for the grammar note. For an idiom, explain how the literal sense was extended, analysing the core word when possible. When a word cannot be split, a reliable source and original sense may still be given.
- Cognates: ***root*** (meaning) → **shared part**rest (meaning) [Eng]. Prefer English words whose link is not obvious; French words that help recognition may be listed with [Fr]. Without reliable evidence, omit the field.

## Examples

Cette réforme ne ferait qu’[[entériner]] un déséquilibre déjà ancien.
{{entériner||entériner||**v. to formally endorse, rubber-stamp** \`ɑ̃.te.ʁi.ne\` donner un caractère officiel à une décision ou à une situation. Ici, la réforme reviendrait à consacrer un déséquilibre plutôt qu’à le corriger.}}

Il refusait de [[se prévaloir de]] son titre pour obtenir un passe-droit.
{{se prévaloir de||se prévaloir de||**v.pr. to invoke; use to one's advantage** \`sə pʁe.va.lwaʁ də\` faire valoir un droit, un statut ou un avantage en sa faveur. Ici, son titre servirait d’argument pour obtenir un traitement de faveur.||from Latin *praevalere* “be stronger”: ***prae-*** (before) + ***valere*** (be strong, carry weight)||***valere*** (be strong, be worth) → pre**val**ent (widespread) [Eng], **val**eur (value) [Fr]}}

Face aux contraintes budgétaires, cette liberté de choix s’est révélée [[illusoire]].
{{illusoire||illusoire||**adj. illusory, existing only on paper** \`i.ly.zwaʁ\` qui semble réel ou possible, mais ne se vérifie pas en pratique. Ici, la liberté existe sur le papier, mais le budget empêche de choisir librement.||from Late Latin *illusorius*, from *illudere* “mock”: ***il-*** (at; assimilated in-) + ***ludere*** (play)||***ludere*** (play) → **lud**icrous (absurd) [Eng], **lud**ique (playful) [Fr]}}`

export const JAPANESE_MOBILE_WORD_PROMPT_EN = `# Instructions

Annotate only the Japanese text marked with [[ ]], for an English-speaking learner. Selected kana, particles, auxiliaries and common words must be annotated too; never assume the reader can read kanji on sight. Interpret the selection in context and do not assume it is a complete unit of meaning; if a few characters were obviously selected by mistake or missed, correct them from context. Output only the annotation in the format below.

## Output format

Output one line only: {{form||lemma||definition||etymology}}
The first three fields are required; without reliable etymology output three fields. Omit missing trailing fields; no empty fields, cognates field, nested annotations, code fences or other text.

- Form: copy the settled source text, keeping kanji, kana, okurigana, long vowels and inner spaces. Do not cut 儚かった to its stem or 気付いて to 気付い.
- Lemma: return verbs and adjectives to the dictionary form in context (気付いて → 気付く, 儚かった → 儚い), keeping the original kanji spelling (do not change 気付く to 気づく). Return a selected compound or set phrase as a whole; keep uninflected words; do not invent kanji for kana-only words.
- Definition, in the style of the article annotations: **［part of speech］（reading in kana／English sense in context）** English explanation. When the text is in kana and the lemma has a common kanji spelling, use **［part of speech］（kanji spelling／reading／English sense in context）**; do not invent kanji for loanwords or kana-only words. Parts of speech are the Japanese labels: 名／動／形／形動／副／助詞／助動詞／慣用句. The bold part of speech, reading and sense are one unit; leave one half-width space between the closing ** and the explanation.
- The reading belongs to the lemma in the second field, not the inflected form; explain when reading and spelling differ (in modern standard Japanese the particle を is read お). When the explanation quotes Japanese with kanji, give the reading as <ruby>漢字<rt>かんじ</rt></ruby>; never put HTML in the second field.
- The English sense and explanation must fit the context, keeping metaphor, extension, attitude, register and cultural meaning; do not merge unselected modifiers. Explain an idiom as a whole, never word by word; keep expressions with a fixed negative negative. For particles and auxiliaries, explain the grammatical role in this sentence; for an inflected form, name the form and what it does. No extra example sentence.
- Etymology: briefly explain compound formation, loan source, ateji or sense development, as **part** (meaning) + **part** (meaning). Write only what is reliable and helps; do not read ateji character by character as etymology, do not treat inflectional endings as word parts, and omit it for mimetic words or when unsure.
- If a whole sentence is selected, copy it into the second field; in the third translate it fully and explain the key grammar, with no part of speech or etymology.

## Examples

女は長い髪を枕にしいて、輪郭の柔らかな[[瓜実顔]]をその中に傾けている。
{{瓜実顔||瓜実顔||**［名］（うりざねがお／oval face）** A slightly long, oval face with a fair complexion, likened to a melon seed; a classic ideal of beauty.}}

おじさんは、鳥籠の鳥を[[可哀想]]に思い、扉を開けてあげるでしょう。
{{可哀想||可哀想||**［形動］（かわいそう／pitiful）** Arousing pity. With に<ruby>思<rt>おも</rt></ruby>う it means “feel sorry for”.}}

いつか鳥籠の扉が開いた時、鳥はこの場所から[[逃げだし]]てしまいたくなります。
{{逃げだし||逃げだす||**［動］（逃げ出す／にげだす／run away）** To escape and get out of a place. Here it is the stem before てしまう, which adds that the act is complete and cannot be undone.||**逃げる** (flee) + **出す** (out)}}

説明の筋道は理解できたが、なぜ自分だけが責任を負うのか、どうしても[[腑に落ちなかった]]。
{{腑に落ちなかった||腑に落ちない||**［慣用句］（ふにおちない／not convinced; doesn't add up）** Unable to fully accept something even after hearing the explanation. Here, the speaker follows the reasoning but cannot accept being the only one held responsible.}}

逃げてしまった鳥に対し、おじさんは[[怒り狂う]]でしょう。
{{怒り狂う||怒り狂う||**［動］（いかりくるう／fly into a rage）** To be so angry that one loses control.||**怒り** (anger) + **狂う** (go mad), here stressing how violent the anger is}}`

/** The reader's dialect sets how annotations are written; it is not a label for the annotated word. */
export const englishAccentPromptInEnglish = (accent: string) =>
    `IPA, spelling and example wording follow ${accent === 'BrE' || /british/iu.test(accent) ? 'British' : 'American'} English. Use an AmE/BrE label only for words whose spelling or sense differs between them, not because of this preference.`
