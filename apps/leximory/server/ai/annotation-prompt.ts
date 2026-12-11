import 'server-only'
import type { Lang } from '@repo/env/config'
import { instruction, passageAnnotationGuide } from '@/lib/prompt'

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

export function annotationPrompt({
    lang,
    input,
    onlyComments = false,
    autoTrim = true,
    accentPrompt = '',
    readerLevel = '',
    compact = false,
}: {
    lang: Lang
    input: string
    onlyComments?: boolean
    autoTrim?: boolean
    accentPrompt?: string
    /** The reader's measured level (see reader-level.ts); empty keeps the language's default. */
    readerLevel?: string
    compact?: boolean
}) {
    if (compact)
        return {
            instructions: `${compactSelection(lang, readerLevel)}\n\n${passageAnnotationGuide(lang)}\n按原文顺序添加注释，48条为上限而非目标。逐字保留原文、空白与标点，只输出嵌入注释后的原文，不加前言、总结或代码围栏。`,
            prompt: accentPrompt ? `${accentPrompt}\n\n${input}` : input,
            maxOutputTokens: 12000,
        }
    return {
        instructions: `
        生成文本注解（形如 [[vocabulary]] 双重中括号内的词以及形如<must>vocabulary</must>的词必须注解，除此以外${readerLevel ? '按下文的读者水平' : '***尽可能多***地'}挑选。

        ${instruction[lang]}
        ${readerLevel ? `\n        ${readerLevel}。单词难度的取舍以此为准，优先于上文“尽可能多”的要求。\n` : ''}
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
