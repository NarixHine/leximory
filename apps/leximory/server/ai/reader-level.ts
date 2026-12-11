import 'server-only'
import type { Lang } from '@repo/env/config'
import bank from './vocabulary-bank.json'

/**
 * The reader's level, phrased for annotation prompts. `vocabularySize` is the frequency rank the
 * reader knows about half the time, measured by the check or set to a level's centre on the slider
 * (see apps/leximory-ios/scripts/make-vocabulary-bank.py). `adjustment` comes only from rows saved
 * by earlier builds; a positive one lowered the bar.
 */
export type ReaderLevelLang = keyof typeof bank.languages
const LANGUAGE_NAMES: Record<ReaderLevelLang, string> = { en: '英语', fr: '法语', ja: '日语' }

export const isReaderLevelLang = (lang: Lang | string): lang is ReaderLevelLang => lang in bank.languages

export const READER_LEVEL_TEST_VERSION = bank.version

export function effectiveVocabulary(vocabularySize: number, adjustment: number) {
    return vocabularySize * Math.pow(1.6, -adjustment)
}

type Level = { label: string; center: number; upTo?: number }

function readerLevel(lang: ReaderLevelLang, vocabulary: number) {
    const levels = bank.languages[lang].levels as Level[]
    return levels.find((level) => level.upTo !== undefined && vocabulary < level.upTo) ?? levels.at(-1)!
}

export function readerLevelLabel(lang: ReaderLevelLang, vocabulary: number) {
    return readerLevel(lang, vocabulary).label
}

function phrase(label: string) {
    if (label.startsWith('接近')) return label
    if (label.endsWith('以上')) return `在 ${label}`
    return `约在${/^[A-Z]/.test(label) ? ` ${label} ` : label}水平`
}

/** Headwords nearest a target rank on one side of the level. */
function exemplars(lang: ReaderLevelLang, from: number, to: number, target: number) {
    return bank.languages[lang].words
        .filter(({ rank }) => rank >= from && rank <= to)
        .sort((a, b) => Math.abs(Math.log(a.rank / target)) - Math.abs(Math.log(b.rank / target)))
        .slice(0, 4)
        .sort((a, b) => a.rank - b.rank)
        .map(({ word }) => word)
}

/**
 * One fixed line per level: the prompt describes the level's centre, not the reader's exact score,
 * so every reader at a level gets the same words to compare against.
 */
export function readerLevelPrompt(lang: ReaderLevelLang, vocabularySize: number, adjustment: number) {
    const level = readerLevel(lang, effectiveVocabulary(vocabularySize, adjustment))
    const familiar = exemplars(lang, level.center / 4, level.center / 1.25, level.center / 1.8)
    const unfamiliar = exemplars(lang, level.center * 1.25, level.center * 5, level.center * 1.8)
    const separator = lang === 'ja' ? '、' : ', '
    const groups = [
        familiar.length ? `大多认识 ${familiar.join(separator)} 这类词` : '',
        unfamiliar.length ? `对 ${unfamiliar.join(separator)} 这类词多半陌生` : '',
    ].filter(Boolean)
    const rules = [
        unfamiliar.length ? `与${familiar.length ? '后一组' : '这些词'}同样少见或更少见的词应注解` : '',
        familiar.length ? `与${unfamiliar.length ? '前一组' : '这些词'}同样常见或更常见、按常用义使用的词不注解` : '',
    ].filter(Boolean)
    return `读者${LANGUAGE_NAMES[lang]}词汇${phrase(level.label)}${groups.length ? `：${groups.join('，')}` : ''}${rules.length ? `。${rules.join('，')}` : ''}`
}
