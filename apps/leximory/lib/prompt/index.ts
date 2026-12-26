import 'server-only'
import { EN_ANNOTATION_PROMPT } from '@repo/service/prompts'
import { commentSyntaxRegex, parseWord } from '@repo/utils/comment'
import { Lang } from '@repo/env/config'
import type { GlossLanguage } from '@repo/schema/mobile'
import { NOT_LISTED_PROMPT } from './nl.prompt'
import { NOT_LISTED_MOBILE_WORD_PROMPT } from './nl-word.prompt'
import { FRENCH_MOBILE_WORD_PROMPT } from './fr-word.prompt'
import { JAPANESE_MOBILE_WORD_PROMPT } from './ja-word.prompt'
import { CLASSICAL_CHINESE_MOBILE_WORD_PROMPT } from './zh-word.prompt'
import { JAPANESE_PROMPT } from './ja.prompt'
import { CHINESE_PROMPT } from './zh.prompt'
import { FRENCH_PROMPT } from './fr.prompt'
import {
    ENGLISH_MOBILE_WORD_PROMPT_EN,
    ENGLISH_MOBILE_WORD_PROMPT_JA,
    FRENCH_MOBILE_WORD_PROMPT_EN,
    FRENCH_MOBILE_WORD_PROMPT_JA,
    JAPANESE_MOBILE_WORD_PROMPT_EN,
    englishAccentPromptInEnglish,
} from './gloss-word.prompt'

export const instruction: {
    [lang: string]: string
} = {
    nl: NOT_LISTED_PROMPT,
    en: EN_ANNOTATION_PROMPT,
    fr: FRENCH_PROMPT,
    ja: JAPANESE_PROMPT,
    zh: CHINESE_PROMPT,
}

const PASSAGE_REFERENCE_WORDS = {
    en: ['transpires', 'obsessed', 'bridge the gap', 'capable'],
    fr: ['illusoire', 'se prévaloir de'],
    ja: ['可哀想', '逃げだし', '怒り狂う'],
    zh: ['乘', '秋'],
    nl: ['beschönigte', 'çekincelerinden', 'ذرائع'],
} satisfies Record<Lang, string[]>

/** Reuse the definition rules and references; the caller owns page selection and output. */
export function passageAnnotationGuide(
    lang: Lang,
    format: 'inline' | 'jsonl' = 'inline',
    gloss: GlossLanguage = 'zh-Hans',
): string {
    if (supportedGloss(lang, gloss) !== 'zh-Hans') return glossPassageGuide(lang, format, gloss)
    const guide = MOBILE_WORD_GUIDES[lang]
    const selection =
        lang === 'fr'
            ? '各段均应覆盖有阅读或复用价值的词语和完整搭配。常见词的特殊义项、关键语法和理解文意所需的文化专名也值得注解。\n\n'
            : ''
    const examplesAt = guide.indexOf('## 示例')
    const rules = guide
        .slice(0, examplesAt)
        .split(/\n\s*\n/u)
        .slice(2)
        .join('\n\n')
        .split('\n')
        .filter((line) => !/^- 只注解确定后的目标/u.test(line))
        .map((line) => (/^只输出一行/u.test(line) ? (line.includes('{{') ? line.slice(line.indexOf('{{')) : '') : line))
        .join('\n')
        .replace(/或任何注解外文字|或其他文字/gu, '')
        .replace(/\n{3,}/gu, '\n\n')
        .trim()
    const paired = Array.from(guide.slice(examplesAt).matchAll(/([^\n]*\[\[([^\]]+)\]\][^\n]*)\n(\{\{[^{}]+\}\})/gu))
    const references = PASSAGE_REFERENCE_WORDS[lang].map((word, id) => {
        const pair = paired.find((match) => match[2] === word)
        const context = pair?.[1]?.replace(/ 的输出示例[：:]$/u, '') ?? 'We need better schools to [[bridge the gap]].'
        const annotation =
            pair?.[3] ??
            (lang === 'en' && word === 'bridge the gap'
                ? Array.from(guide.matchAll(commentSyntaxRegex)).find((match) => parseWord(match[0])[0] === word)?.[0]
                : undefined)
        if (!annotation) throw new Error(`Missing ${lang} annotation reference: ${word}`)
        const text = context.replace('[[', '').replace(']]', '')
        if (format === 'jsonl') {
            return `输入 ${JSON.stringify([{ id, text }])}\n输出 ${JSON.stringify({ id, annotations: [{ marker: annotation }] })}`
        }
        return `输入：${text}\n输出：${context.replace(`[[${word}]]`, annotation)}`
    })
    return `${selection}${rules}\n\n# 格式与语境示例\n${references.join('\n\n')}`
}

/** The same derivation from an evaluated Japanese or English tap-to-define guide. */
function glossPassageGuide(lang: Lang, format: 'inline' | 'jsonl', gloss: GlossLanguage): string {
    const guide = mobileWordGuide(lang, gloss)
    const examplesAt = guide.indexOf('## Examples')
    const rules = guide
        .slice(0, examplesAt)
        .split(/\n\s*\n/u)
        .slice(2)
        .filter((paragraph) => !paragraph.startsWith('Usually there is one marked span'))
        .join('\n\n')
        .split('\n')
        .filter((line) => !/^- (Annotate only the settled target|If a whole sentence is selected)/u.test(line))
        .map((line) =>
            /^Output one line only/u.test(line) ? (line.includes('{{') ? line.slice(line.indexOf('{{')) : '') : line,
        )
        .join('\n')
        .replace(/, code fences or other text/gu, ' or code fences')
        .replace(/\n{3,}/gu, '\n\n')
        .trim()
    const paired = Array.from(guide.slice(examplesAt).matchAll(/([^\n]*\[\[([^\]]+)\]\][^\n]*)\n(\{\{[^{}]+\}\})/gu))
    const references = PASSAGE_REFERENCE_WORDS[lang].map((word, id) => {
        const pair = paired.find((match) => match[2] === word)
        const context = pair?.[1] ?? 'We need better schools to [[bridge the gap]].'
        const annotation =
            pair?.[3] ??
            Array.from(guide.matchAll(commentSyntaxRegex)).find((match) => parseWord(match[0])[0] === word)?.[0]
        if (!annotation) throw new Error(`Missing ${lang}/${gloss} annotation reference: ${word}`)
        const text = context.replace('[[', '').replace(']]', '')
        if (format === 'jsonl')
            return `Input ${JSON.stringify([{ id, text }])}\nOutput ${JSON.stringify({ id, annotations: [{ marker: annotation }] })}`
        return `Input: ${text}\nOutput: ${context.replace(`[[${word}]]`, annotation)}`
    })
    return `${rules}\n\n# Format and context examples\n${references.join('\n\n')}`
}

/** Example that teaches the model to annotate a whole chunk, not just its head. */
const CHUNK_EXAMPLES: Partial<Record<Lang, string>> = {
    en: '（例如如果括号内为"wrap my head around"，则对"wrap one\'s head around"进行注解；如果是"dip suddenly down"，则对"dip down"进行注解）',
    fr: '（例如如果括号内为"se rendre compte"，则对"se rendre compte"整体进行注解；如果是"mettre en perspective"，则对"mettre en perspective"进行注解）',
    zh: '（例如对于"天子[[并命]]"，注释"并命"在古汉语中而非现代汉语中的意思）',
}

/** Which fields the word annotation has, per language. */
const WORD_FIELDS: Partial<Record<Lang, string>> = {
    en: '、语源、同源词',
    fr: '、语源、同源词',
    ja: '、语源（可选）',
}

/**
 * Word-path guide for English.
 *
 * `EN_ANNOTATION_PROMPT` is written for whole articles: its rules about Markdown/whitespace
 * preservation, LaTeX code blocks and even annotation distribution cannot apply when exactly one
 * marked chunk is being annotated, and they cost ~3.5k prompt tokens of prefill on every tap.
 * This shorter guide keeps the field spec and the lexical rules that matter, and judged at least
 * as well as the full guide (4.6 vs 4.1 overall, 0 vs 4 hallucination flags) at 81% fewer prompt
 * tokens. Other languages need their own validated trim before they get one.
 */
const WORD_GUIDE_EN = `# 核心指令

你将看到一个英文句子，句中只有一个加 <must></must> 的语块。你只需要为这一个语块生成注解。

- 若被标记的是常见搭配，注解整个搭配（如注解 on side 而非只注解 side）
- 释义必须贴合该语块在本句中的具体含义；多义词只注解语境义
- 例句必须自造，不得照抄原句
- 语源与同语根词必须真实可考；没有把握就留空该字段，严禁编造
- 禁止输出原句，禁止注解 <must> 以外的任何内容
- 若语块是常见词或泛指词（如 the South、the Administration），释义必须点明它在本句中的具体所指

## 输出格式

依次输出五个字段，用 || 分隔，全部写在一行，前后不要任何多余内容：

原文形式||屈折变化的原形||精简语境化释义||语源||同语根词

- 原文形式：与句中完全一致（不含标点）
- 原形：词典形，短语给出完整短语
- 精简语境化释义：**词性 中文释义** \`音标\` 英文释义: *自造例句*
- 语源：原义与构词，形如 语源“原义”: ***词素*** (义) + ***词素*** (义)
- 同语根词：形如 ***词素*** (义) → **派生词** (中文)；无则留空

## 示例

transpires||transpire||**v. 被表明是** \`trænˈspaɪə\` happen; become known: *It later transpired that he had left.*||语源“升腾”: ***trans-*** (across) + ***spire*** (breathe)||***trans-*** (across) → **trans**fer (转移); ***spire*** (breathe) → in**spire** (鼓舞)

bridge the gap||bridge the gap||**phr. 弥合差距** \`brɪdʒ ðə ɡæp\` reduce the difference between two things or groups: *The scholarship aims to bridge the gap between rich and poor schools.*||由“架桥”引申为“消除隔阂”: ***bridge*** (桥) + ***gap*** (缺口)||***bridge*** (桥) → **bridge**head (桥头堡)`

/**
 * Mobile definition path: the same trim, but the mobile client parses `{{原文形式||…}}`
 * (see `parseGeneratedDefinition`), so the format section and the examples use braces, the field
 * names are the mobile ones, and empty trailing fields are omitted rather than left blank.
 * Both guides describe one chunk; mobile has its own lexical guidance and output contract.
 */
const WORD_GUIDE_MOBILE_EN = `# 核心指令

你将看到一个英文句子，句中用 [[ ]] 标出用户选中的文字。你只需要为选中文字生成注解。按上下文理解所选词语，避免假设把选中部分属于一个完整意群；若明显因操作误差多选或漏选少量字符，可据上下文修正。仅按规定格式输出注解。

通常只有一段标记。若有多段，它们是一个被其他词隔开的短语的各个部分（如 They [[ruled]] the idea [[out]] 中的 rule out），注解这个完整短语，不要注解中间未标记的词；原文形式按原文顺序用 ... 连接各段（如 ruled ... out），原形给出完整短语（如 rule out）。

- 若被标记的是常见搭配，注解整个搭配（如完整注解 bridge the gap，而非只注解 gap）
- 根据语境选择相关义项，先释所选词语本身的一般词义，再注明本句更具体的含义或所指。不要把未选中的修饰语含义并入词义；选中整个短语时才整体释义
- 例句必须自造，不得照抄原句
- 语源与同语根词必须真实可考；没有把握就省略相应末尾字段，严禁编造
- 只注解确定后的目标，不输出原句或无关内容

## 输出格式

只输出一行，整行用双花括号包住这个语块，字段之间用 || 分隔，前后不要任何多余内容：

{{原文形式||原形||原形释义||词源||同语根词}}

- 原文形式：照抄确定后的原文片段（不含标点）
- 原形：保留语境词性，普通复数、时态还原为词典形（apostles → apostle）；有独立词义或语义色彩的形式保留（形容词 simplified 保留，被动动词 was simplified by… 还原为 simplify；brethren 保留其群体、宗教或古雅色彩）。短语给出完整短语
- 先确定第二栏原形，再据此给出词性、中英文释义、音标和词源；单复数、时态也须一致，不得沿用选中形式（如 apostle 按单数释义和注音）
- 原形释义：**词性 中文释义** \`音标\` 英文释义: *自造例句*；原句中存在固定搭配或支配结构时，音标后加 *(搭配)*，否则省略。
- 词源：原义与构词，形如 语源“原义”: ***词素*** (义) + ***词素*** (义)
- 同语根词：形如 ***词素*** (义) → **派生词** (中文)；没有词源或同源词时省略相应末尾字段，不要输出空字段

## 示例

{{children||child||**n. 孩子** \`tʃaɪld\` *(pl. **children**)* a young human being: *The child waved at me.*}}

She is [[capable]] of solving the problem. 的输出示例：
{{capable||capable||**adj. 有能力的** \`ˈkeɪpəbl\` *(be capable of)* having the ability to do something: *He is capable of working independently.*}}

{{bridge the gap||bridge the gap||**phr. 弥合差距** \`brɪdʒ ðə ɡæp\` reduce the difference between two things or groups: *The scholarship aims to bridge the gap between rich and poor schools.*||由“架桥”引申为“消除隔阂”: ***bridge*** (桥) + ***gap*** (缺口)||***bridge*** (桥) → **bridge**head (桥头堡)}}

It [[transpires]] that the apparent error was deliberate.
{{transpires||transpire||**v. 被发现；显露** \`trænˈspaɪə\` become known: *It later transpired that the documents were forged.*||原指水汽透出，后引申为消息泄露：拉丁 ***trans-*** (穿过) + ***spirare*** (呼吸)||***spir-*** (呼吸) → in**spir**e (启发)}}

I was [[obsessed]] with the idea that I was going to die.
{{obsessed||obsessed||**adj. 被某念头困扰的** \`əbˈsest\` *(be obsessed with)* unable to stop thinking about something: *He was obsessed with the fear of making a mistake.*||由 obsess 的过去分词转为形容词；拉丁 obsidere“围困”：***ob-*** (对着) + ***sedere*** (坐)||***sed-/sess-*** (坐) → **sed**entary (久坐的)}}

It can [[dawn]] on us that our efforts are not in vain.
{{dawn||dawn||**v. 开始变得明白** \`dɔːn\` *(dawn on somebody)* begin to become clear to someone: *It dawned on Mara that she had misread the timetable.*||由“天亮”引申为“开始明白”}}

earthly [[sojourn]] 的输出示例：
{{sojourn||sojourn||**n. 逗留；暂居（此处指寄居尘世）** \`ˈsɒdʒɜːn\` a temporary stay: *Her sojourn in Rome lasted a week.*}}`

/**
 * Guide for annotating one marked chunk. English uses the trimmed guide (see WORD_GUIDE_EN);
 * other languages still carry the article guide until a trim is judged for their field set.
 */
export const wordGuide = (lang: Lang) => (lang === 'en' ? WORD_GUIDE_EN : instruction[lang])

const MOBILE_WORD_GUIDES = {
    en: WORD_GUIDE_MOBILE_EN,
    fr: FRENCH_MOBILE_WORD_PROMPT,
    ja: JAPANESE_MOBILE_WORD_PROMPT,
    zh: CLASSICAL_CHINESE_MOBILE_WORD_PROMPT,
    nl: NOT_LISTED_MOBILE_WORD_PROMPT,
} satisfies Record<Lang, string>

/**
 * Tap-to-define guides for other explanation languages. Only pairs that passed the evaluation gate
 * (scripts/benchmark-gloss.ts: at least as good as zh-Hans on the same content) are listed.
 */
const GLOSS_MOBILE_WORD_GUIDES: Record<Exclude<GlossLanguage, 'zh-Hans'>, Partial<Record<Lang, string>>> = {
    ja: { en: ENGLISH_MOBILE_WORD_PROMPT_JA, fr: FRENCH_MOBILE_WORD_PROMPT_JA },
    en: { en: ENGLISH_MOBILE_WORD_PROMPT_EN, fr: FRENCH_MOBILE_WORD_PROMPT_EN, ja: JAPANESE_MOBILE_WORD_PROMPT_EN },
}

/** The explanation language a definition is written in; pairs without an evaluated guide keep Simplified Chinese. */
export const supportedGloss = (lang: Lang, gloss: GlossLanguage): GlossLanguage =>
    gloss !== 'zh-Hans' && GLOSS_MOBILE_WORD_GUIDES[gloss][lang] ? gloss : 'zh-Hans'

/** Mobile guides define one selected chunk and each language's braced field contract. */
export const mobileWordGuide = (lang: Lang, gloss: GlossLanguage = 'zh-Hans') => {
    const resolved = supportedGloss(lang, gloss)
    return resolved === 'zh-Hans' ? MOBILE_WORD_GUIDES[lang] : GLOSS_MOBILE_WORD_GUIDES[resolved][lang]!
}

/** System prompt for one tap-to-define request, including the reader's English dialect. */
export const mobileDefinitionInstructions = (lang: Lang, gloss: GlossLanguage, accent: string) => {
    const resolved = supportedGloss(lang, gloss)
    const guide = mobileWordGuide(lang, resolved)
    const dialect = lang === 'en' ? `\n${englishAccentPromptFor(accent, resolved)}` : ''
    const syntax =
        resolved === 'zh-Hans'
            ? '必须严格遵守上述语法，否则解析会失败。只输出一行注解，以 {{ 开头、以 }} 结尾，按规定顺序用 || 分隔字段。不得添加任何额外内容，包括标题、解释、代码围栏、额外字段或分隔符。'
            : 'Follow the specified syntax exactly or parsing will fail. Output one annotation on a single line, starting with {{ and ending with }}, with fields in the specified order separated by ||. Add nothing else, including headings, commentary, code fences, extra fields or separators.'
    return `${guide}${dialect}\n\n${syntax}`
}

/** The reader's dialect sets how annotations are written; it is not a label for the annotated word. */
export const englishAccentPrompt = (accent: string) => {
    const dialect = accent === 'BrE' || /british/iu.test(accent) ? '英式' : '美式'
    return `注解中的音标、拼写和例句用词采用${dialect}英语。AmE/BrE 标签仅用于拼写或词义因英美而异的词，不因此偏好而添加。`
}

/** The English accent instruction in the reader's explanation language. */
export const englishAccentPromptFor = (accent: string, gloss: GlossLanguage = 'zh-Hans') =>
    supportedGloss('en', gloss) === 'zh-Hans' ? englishAccentPrompt(accent) : englishAccentPromptInEnglish(accent)

/** System prompt for the single-chunk (tap-to-define) annotation path. */
export const wordAnnotationInstructions = (lang: Lang) => `
    生成词汇注解（形如<must>vocabulary</must>或[[vocabulary]]的、<must></must>或[[]]中的部分必须注解）。
    ${wordGuide(lang)}
    `

/** User message for the single-chunk path: a sentence holding exactly one marked chunk. */
export const wordAnnotationPrompt = ({
    lang,
    prompt,
    exampleSentencePrompt,
    accent,
}: {
    lang: Lang
    prompt: string
    exampleSentencePrompt: string
    accent: string
}) =>
    `下文中仅一个加<must>或双重中括号的语块，你仅需要对它**完整**注解${CHUNK_EXAMPLES[lang] ?? ''}。如果是长句而非词汇则必须完整翻译并解释。不要在最后加多余的||。请依次输出它的原文形式、屈折变化的原形、语境义（含例句）${WORD_FIELDS[lang] ?? ''}即可，但${exampleSentencePrompt}${accent}。截断并删去词汇的前后文。\n\n${prompt}`
