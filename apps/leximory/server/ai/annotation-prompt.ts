import 'server-only'
import type { Lang } from '@repo/env/config'
import type { GlossLanguage } from '@repo/schema/mobile'
import { instruction, passageAnnotationGuide, supportedGloss } from '@/lib/prompt'

/**
 * Ebook pre-annotation selection rules. The bar is the reader's level, not a quota: the format
 * references below (capable, obsessed…) demonstrate syntax only and must not set the difficulty.
 */
const COMPACT_SELECTION: Record<Lang, { reader: string; include: string; skip: string }> = {
    en: {
        reader: '读者已掌握大学英语四级（约 B1–B2）词汇',
        include:
            '- 超出该水平的词汇\n- 常见词在此处的特殊、引申或文学义项\n- 含义不能从字面推出的短语动词、习语与固定搭配（注解整个搭配）\n- 中文读者可能不熟悉且影响理解的专有名词或文化指涉',
        skip: '- 按常用义使用的高频词（如 house, decide, important, however, suddenly）\n- 由已知词加常见词缀构成、词义透明的派生词（如 unhappy, quickly）\n- 无需解释即可理解的人名、地名',
    },
    fr: {
        reader: '读者为法语中级学习者（约 A2–B1）',
        include:
            '- 超出该水平的词汇\n- 常见词在此处的特殊义项\n- 代词式动词、习语与固定搭配（注解整个搭配）\n- 理解文意所需的文化专名',
        skip: '- 按常用义使用的高频词（如 maison, parler, toujours, mais）\n- 与英语同形同义、一望即知的词\n- 无需解释的人名、地名',
    },
    ja: {
        reader: '读者已掌握日语能力考 N3 左右词汇',
        include:
            '- 超出该水平的词汇与表达\n- 与中文同形但义异的汉字词\n- 惯用句、复合动词与关键语法搭配（注解整个搭配）',
        skip: '- 按常用义使用的高频词（如 食べる, 学校, とても）\n- 与中文同形同义、中文读者一望即知的汉字词\n- 无需解释的人名、地名',
    },
    zh: {
        reader: '读者为熟练的现代汉语母语者，正在阅读古汉语',
        include: '- 古汉语实词、虚词的特殊用法\n- 古今异义、通假字、词类活用\n- 理解文意所需的典故与名物',
        skip: '- 词义与现代汉语相同、一望即知的字词\n- 无需解释的人名、地名',
    },
    nl: {
        reader: '读者为该语言中级学习者',
        include: '- 超出中级水平的词汇\n- 常见词在此处的特殊义项\n- 习语与固定搭配（注解整个搭配）',
        skip: '- 按常用义使用的初级高频词\n- 无需解释的人名、地名',
    },
}

function compactSelection(lang: Lang, readerLevel: string) {
    const { reader, include, skip } = COMPACT_SELECTION[lang]
    return `为中文学习者注解影响理解或值得学习的词语与完整搭配。${readerLevel || `${reader}，以此为选词标准`}。

应注解：
${include}

不注解：
${skip}
- 同一词语在本次文本中已注解后的重复出现；注释之间不得重叠

数量由文本难度决定，不设目标：浅显段落只注少数几条，难段落相应增多，但不得遗漏上述应注解的内容。下方格式示例只示范格式，其中词语不代表选词难度。`
}

type Selection = { reader: string; include: string; skip: string }

const SELECTION_INCLUDE_EN = `- Words beyond that level
- Common words used here in a special, extended or literary sense
- Phrasal verbs, idioms and fixed collocations whose meaning cannot be read from the parts (annotate the whole collocation)`
const SELECTION_SKIP_EN = `- High-frequency words in their usual sense (house, decide, important, however, suddenly)
- Transparent derivations of known words with common affixes (unhappy, quickly)
- Names of people, places and organisations, unless the text cannot be followed without knowing what they are`
const SELECTION_INCLUDE_FR = `- Words beyond that level
- Common words used here in a special sense
- Pronominal verbs, idioms and fixed collocations (annotate the whole collocation)
- Cultural names needed to follow the text`

/**
 * Selection rules for readers who get Japanese or English explanations (docs/native-ios/i18n-plan.md,
 * support matrix): what is transparent depends on the reader's first language, not only on the output.
 */
const GLOSS_SELECTION: Record<Exclude<GlossLanguage, 'zh-Hans'>, Partial<Record<Lang, Selection>>> = {
    ja: {
        en: {
            reader: 'The reader is a Japanese speaker who knows English vocabulary at about 英検2級 (CEFR B1)',
            include: `${SELECTION_INCLUDE_EN}
- Words that look like a familiar katakana loanword but mean something else here (naive, smart, claim)
- Cultural references a Japanese reader needs explained to follow the text`,
            skip: SELECTION_SKIP_EN,
        },
        fr: {
            reader: 'The reader is a Japanese speaker learning French at about A2–B1 who knows school English',
            include: SELECTION_INCLUDE_FR,
            skip: `- High-frequency words in their usual sense (maison, parler, toujours, mais)
- Words spelled and used like a common English word, when the meaning is obvious
- Names of people and places that need no explanation`,
        },
    },
    en: {
        en: {
            reader: 'The reader is learning English and knows vocabulary at about CEFR B1–B2',
            include: `${SELECTION_INCLUDE_EN}
- Cultural references a learner needs explained to follow the text`,
            skip: SELECTION_SKIP_EN,
        },
        fr: {
            reader: 'The reader is an English speaker learning French at about A2–B1',
            include: `${SELECTION_INCLUDE_FR}
- False friends of English words, even common ones (éventuellement, actuellement, librairie)`,
            skip: `- High-frequency words in their usual sense (maison, parler, toujours, mais)
- Cognates that look and mean the same as an English word (important, situation, nation)
- Names of people and places that need no explanation`,
        },
        ja: {
            reader: 'The reader is an English speaker who knows Japanese vocabulary at about JLPT N3',
            include: `- Words and expressions beyond that level
- Kanji words beyond that level, however familiar their characters; the reader does not read kanji on sight
- Idioms, compound verbs and key grammar patterns (annotate the whole pattern)`,
            skip: `- High-frequency words in their usual sense (食べる, 学校, とても)
- Katakana loanwords that mean what the English word means
- Names of people and places that need no explanation`,
        },
    },
}

/** Passage selection rules for a Japanese or English explanation language; undefined keeps Chinese. */
export function glossSelection(lang: Lang, gloss: GlossLanguage, readerLevel: string) {
    const resolved = supportedGloss(lang, gloss)
    if (resolved === 'zh-Hans') return
    const { reader, include, skip } = GLOSS_SELECTION[resolved][lang]!
    return `Annotate the words and whole collocations that block understanding or are worth learning. ${readerLevel || `${reader}; use this as the bar`}.

Annotate:
${include}

Do not annotate:
${skip}
- Later occurrences of a word already annotated in this text; annotations must not overlap

Let the difficulty of the text set the number; there is no target. An easy paragraph gets only a few, a hard one more, but do not miss anything listed above. The examples below show format only; their words do not indicate difficulty.`
}

function glossAnnotationPrompt({
    lang,
    gloss,
    input,
    onlyComments,
    autoTrim,
    accentPrompt,
    readerLevel,
    compact,
}: {
    lang: Lang
    gloss: GlossLanguage
    input: string
    onlyComments: boolean
    autoTrim: boolean
    accentPrompt: string
    readerLevel: string
    compact: boolean
}) {
    const rules = `${glossSelection(lang, gloss, readerLevel)}\n\n${passageAnnotationGuide(lang, 'inline', gloss)}`
    const output = onlyComments
        ? 'Do not output the text. Output only the annotations, each in double braces with no context, separated by spaces: {{…}} {{…}}. Favour useful general chunks, such as idioms, phrases and verb collocations, over technical terms; give at least twenty when the text allows.'
        : compact
          ? 'Add annotations in source order; 48 is a ceiling, not a target. Keep the source text, whitespace and punctuation verbatim; output only the source with annotations embedded, with no preface, summary or code fence.'
          : `Words marked [[ ]] or <must></must> must be annotated. ${
                autoTrim
                    ? 'First remove the title, author, date, navigation and ads around the body, and separate paragraphs with a blank line.'
                    : 'Keep the source text and all of its Markdown exactly.'
            } Output only the text with annotations embedded, with no preface, summary or code fence.`
    return {
        instructions: `${rules}\n${output}`,
        prompt: accentPrompt ? `${accentPrompt}\n\n${input}` : input,
        maxOutputTokens: 12000,
    }
}

export function annotationPrompt({
    lang,
    input,
    onlyComments = false,
    autoTrim = true,
    accentPrompt = '',
    readerLevel = '',
    compact = false,
    gloss = 'zh-Hans',
}: {
    lang: Lang
    input: string
    onlyComments?: boolean
    autoTrim?: boolean
    accentPrompt?: string
    /** The reader's measured level (see reader-level.ts); empty keeps the language's default. */
    readerLevel?: string
    compact?: boolean
    /** The reader's explanation language; pairs without an evaluated guide keep Simplified Chinese. */
    gloss?: GlossLanguage
}) {
    if (supportedGloss(lang, gloss) !== 'zh-Hans')
        return glossAnnotationPrompt({ lang, gloss, input, onlyComments, autoTrim, accentPrompt, readerLevel, compact })
    if (compact)
        return {
            instructions: `${compactSelection(lang, readerLevel)}\n\n${passageAnnotationGuide(lang)}\n按原文顺序添加注释，48条为上限而非目标。逐字保留原文、空白与标点，只输出嵌入注释后的原文，不加前言、总结或代码围栏。`,
            prompt: accentPrompt ? `${accentPrompt}\n\n${input}` : input,
            maxOutputTokens: 12000,
        }
    return {
        instructions: `
        生成文本注解（形如 [[vocabulary]] 双重中括号内的词以及形如<must>vocabulary</must>的词必须注解，除此以外***尽可能多***地挑选。

        ${instruction[lang]}
        ${readerLevel ? `\n        ${readerLevel}。据此跳过读者已经掌握的常见词；比这更难的词和语块，仍尽可能多地注解。\n` : ''}
        你将会看到一段网页文本，你${onlyComments ? '可以无视示例格式。禁止输出文本，直接制作词摘。你必须直接给出以{{}}包裹的注释部分，不加上下文。只输出{{}}内的内容（含{{}}，禁止省略双重大括号），输出形如“{{一个词汇的原形||原形||注解||……}} {{另一个词汇的原形||原形||注解||……}} ……”。多多注解实用、通用语块，俗语、短语和动词搭配' : autoTrim ? '首先要删去首尾的标题、作者、日期、导航和插入正文的广告等无关部分，段与段间空两行，并提取出其中的正文。' : '必须完整保留原文的内容和格式！包括必须完整保留所有Markdown语法，禁止删除Markdown语法的标题、引用或其他任何元素。极其小心、严格地按要求使用注释语法，谨防出现误用。'}
    `,
        prompt: `
    ${lang !== 'en' && lang !== 'fr' ? '' : '你要为外语学习者注解一切高阶或罕见词汇，必须添加语源。'}注解必须均匀地遍布下文。
    ${onlyComments ? '注意：禁止输出原文。请多注解有益于语言学习的语块而非术语，尽可能详尽丰富，不得少于二十个。多注解成块词组、短语（例如on the horns of a dilemma）、俗语（catch off guard），尤其是动词短语，越多越好。' : ''}
    ${accentPrompt}
    
    ${input}`,
        maxOutputTokens: 12000,
    }
}
