import 'server-only'
import type { Lang } from '@repo/env/config'
import bank from './vocabulary-bank.json'

/**
 * The reader's measured level, phrased for annotation prompts. `vocabularySize` is the frequency
 * rank the reader knows about half the time (see apps/leximory-ios/scripts/make-vocabulary-bank.py);
 * a positive adjustment asks for more annotations, so it lowers the bar.
 */
export type ReaderLevelLang = keyof typeof bank.languages
const LANGUAGE_NAMES: Record<ReaderLevelLang, string> = { en: '英语', fr: '法语', ja: '日语' }

export const isReaderLevelLang = (lang: Lang | string): lang is ReaderLevelLang => lang in bank.languages

export const READER_LEVEL_TEST_VERSION = bank.version

export function effectiveVocabulary(vocabularySize: number, adjustment: number) {
    return vocabularySize * Math.pow(1.6, -adjustment)
}

export function readerLevelLabel(lang: ReaderLevelLang, vocabulary: number) {
    const levels = bank.languages[lang].levels as { label: string; upTo?: number }[]
    return (levels.find((level) => level.upTo !== undefined && vocabulary < level.upTo) ?? levels.at(-1)!).label
}

function phrase(label: string) {
    if (label.startsWith('接近')) return label
    if (label.endsWith('以上')) return `在 ${label}`
    return `约在${/^[A-Z]/.test(label) ? ` ${label} ` : label}水平`
}

/** Headwords nearest a target rank on one side of the reader's level. */
function exemplars(lang: ReaderLevelLang, from: number, to: number, target: number) {
    return bank.languages[lang].words
        .filter(({ rank }) => rank >= from && rank <= to)
        .sort((a, b) => Math.abs(Math.log(a.rank / target)) - Math.abs(Math.log(b.rank / target)))
        .slice(0, 4)
        .sort((a, b) => a.rank - b.rank)
        .map(({ word }) => word)
}

export function readerLevelPrompt(lang: ReaderLevelLang, vocabularySize: number, adjustment: number) {
    const vocabulary = effectiveVocabulary(vocabularySize, adjustment)
    const familiar = exemplars(lang, vocabulary / 4, vocabulary / 1.25, vocabulary / 1.8)
    const unfamiliar = exemplars(lang, vocabulary * 1.25, vocabulary * 5, vocabulary * 1.8)
    const separator = lang === 'ja' ? '、' : ', '
    const level = `读者做过词汇测试，${LANGUAGE_NAMES[lang]}词汇${phrase(readerLevelLabel(lang, vocabulary))}`
    const known = familiar.length ? `大多认识 ${familiar.join(separator)} 这类词` : ''
    const unknown = unfamiliar.length ? `对 ${unfamiliar.join(separator)} 这类词多半陌生` : ''
    const rules = [
        familiar.length ? `与${unknown ? '前一组' : '这些词'}同样常见、按常用义使用的词一般不注解` : '',
        unfamiliar.length ? `与${known ? '后一组' : '这些词'}同样少见或更少见的词应注解` : '',
        familiar.length && unfamiliar.length ? '介于两者之间的，看它对理解上下文有多重要' : '',
    ]
    const reference = [known, unknown].filter(Boolean).join('，')
    return `${level}${reference ? `：${reference}` : ''}。以此为选词标准：${rules.filter(Boolean).join('；') || '按词语的常见程度和对理解的影响取舍'}`
}
