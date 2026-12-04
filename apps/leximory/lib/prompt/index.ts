import 'server-only'
import { EN_ANNOTATION_PROMPT } from '@repo/service/prompts'
import { commentSyntaxRegex, parseWord } from '@repo/utils/comment'
import { Lang } from '@repo/env/config'
import { NOT_LISTED_PROMPT } from './nl.prompt'
import { NOT_LISTED_MOBILE_WORD_PROMPT } from './nl-word.prompt'
import { FRENCH_MOBILE_WORD_PROMPT } from './fr-word.prompt'
import { JAPANESE_MOBILE_WORD_PROMPT } from './ja-word.prompt'
import { CLASSICAL_CHINESE_MOBILE_WORD_PROMPT } from './zh-word.prompt'
import { JAPANESE_PROMPT } from './ja.prompt'
import { CHINESE_PROMPT } from './zh.prompt'
import { FRENCH_PROMPT } from './fr.prompt'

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
    fr: ['illusoire', 's’est prévalue de'],
    ja: ['可哀想', '逃げだし', '怒り狂う'],
    zh: ['乘', '秋'],
    nl: ['beschönigte', 'çekincelerinden', 'ذرائع'],
} satisfies Record<Lang, string[]>

/** Reuse the definition rules and references; the caller owns page selection and output. */
export function passageAnnotationGuide(lang: Lang, onlyComments = false): string {
    const guide = MOBILE_WORD_GUIDES[lang]
    const selection =
        lang === 'fr'
            ? '优先注解常用搭配、易误解的词义、影响句意的语法结构和理解文意所需的文化专名。跳过基本义显而易见的单词。\n\n'
            : ''
    const examplesAt = guide.indexOf('## 示例')
    const rules = guide
        .slice(0, examplesAt)
        .split(/\n\s*\n/u)
        .slice(2)
        .join('\n\n')
        .split('\n')
        .filter((line) => !/^- 只注解确定后的目标/u.test(line) && !(onlyComments && line.startsWith('- 原文形式')))
        .map((line) => {
            if (!line.startsWith('只输出一行')) return line
            const markerStart = line.indexOf('{{')
            if (markerStart === -1) return ''
            const format = line.slice(markerStart)
            return onlyComments ? format.replace('{{原文形式||', '{{原形||') : format
        })
        .join('\n')
        .replace(/或任何注解外文字|或其他文字/gu, '')
        .replace(/\n{3,}/gu, '\n\n')
        .trim()
    const paired = Array.from(guide.slice(examplesAt).matchAll(/([^\n]*\[\[([^\]]+)\]\][^\n]*)\n(\{\{[^{}]+\}\})/gu))
    const references = PASSAGE_REFERENCE_WORDS[lang].map((word) => {
        const pair = paired.find((match) => match[2] === word)
        if (pair) {
            const context = (pair[1] ?? '').replace(/ 的输出示例[：:]$/u, '')
            const annotation = pair[3] ?? ''
            const [, lemma, ...fields] = parseWord(annotation)
            const output = onlyComments
                ? `{{${[lemma, lemma, ...fields].join('||')}}}`
                : context.replace(`[[${word}]]`, annotation)
            return `输入：${context.replace('[[', '').replace(']]', '')}\n输出：${output}`
        }
        // This canonical phrase reference is standalone; supply a short context for page output.
        if (lang === 'en' && word === 'bridge the gap') {
            const annotation = Array.from(guide.matchAll(commentSyntaxRegex)).find(
                (match) => parseWord(match[0])[0] === word,
            )?.[0]
            if (annotation) {
                const output = onlyComments ? annotation : `We need better schools to ${annotation}.`
                return `输入：We need better schools to bridge the gap.\n输出：${output}`
            }
        }
        throw new Error(`Missing ${lang} annotation reference: ${word}`)
    })
    return `${selection}${rules}\n\n# 格式与语境示例\n${references.join('\n\n')}`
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

你将看到一个英文句子，句中只有一段用 [[ ]] 标出的用户选中文字。你只需要为这段选中文字生成注解。按上下文理解所选词语，避免假设把选中部分属于一个完整意群；若明显因操作误差多选或漏选少量字符，可据上下文修正。仅按规定格式输出注解。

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

/** Mobile guides define one selected chunk and each language's braced field contract. */
export const mobileWordGuide = (lang: Lang) => MOBILE_WORD_GUIDES[lang]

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
