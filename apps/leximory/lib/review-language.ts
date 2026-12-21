import { Lang } from '@repo/env/config'
import { getLanguageStrategy } from './languages/strategies'

export interface ReviewLanguageCopy {
    sourceLanguageName: string
    targetLanguageName: string
    actionLabel: string
    promptLabel: string
    answerLabel: string
    submissionLabel: string
    placeholder: string
}

export function getReviewLanguageCopy(lang: Lang): ReviewLanguageCopy {
    const targetLanguageName = getLanguageStrategy(lang).name
    const actionLabel = lang === 'zh' ? '译成文言文' : `翻译成${targetLanguageName}`

    return {
        sourceLanguageName: '中文',
        targetLanguageName,
        actionLabel,
        promptLabel: '中文提示',
        answerLabel: `${targetLanguageName}参考答案`,
        submissionLabel: `你的${targetLanguageName}翻译`,
        placeholder: `写出你的${targetLanguageName}翻译...`,
    }
}

export type ReviewExerciseKind = 'translation' | 'rewrite'

/** The language review feedback and translation prompts are written in, named in English. */
export const REVIEW_EXPLANATION_NAMES = { 'zh-Hans': 'Chinese', ja: 'Japanese', en: 'English' } as const

/** Dictionary guide coverage does not limit the source language of review sentences. */
export function nativeReviewExercise(lang: Lang, explanation: keyof typeof REVIEW_EXPLANATION_NAMES = 'zh-Hans') {
    const source = REVIEW_EXPLANATION_NAMES[explanation]
    // Modern Chinese to Classical Chinese remains a translation.
    if (lang === explanation) {
        return {
            kind: 'rewrite' as const,
            instructions: `Create one rewrite exercise for a learner of ${source}. In prompt, write a natural, plain ${source} sentence that carries the meaning of the given word without using it or any form of it; phrase it so that using the word means restructuring the sentence, not swapping in one synonym. In answer, rewrite that sentence naturally in ${source} using the word or an inflected form of it.`,
        }
    }

    const target = {
        en: 'English',
        ja: 'Japanese',
        fr: 'French',
        zh: 'Classical Chinese',
        nl: 'the language of the keyword',
    }[lang]
    return {
        kind: 'translation' as const,
        instructions: `Create one translation exercise. Write the "prompt" sentence in ${source} only, regardless of the language of the supplied definition. Write its translation in ${target} in "answer", naturally including the keyword or an inflected form of it.`,
    }
}
