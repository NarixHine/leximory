import 'server-only'
import type { Lang } from '@repo/env/config'
import type { GlossLanguage } from '@repo/schema/mobile'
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
export function readerLevelPrompt(
    lang: ReaderLevelLang,
    vocabularySize: number,
    adjustment: number,
    /** Japanese and English readers get English instructions; callers resolve unsupported pairs to zh-Hans. */
    gloss: GlossLanguage = 'zh-Hans',
) {
    const level = readerLevel(lang, effectiveVocabulary(vocabularySize, adjustment))
    const familiar = exemplars(lang, level.center / 4, level.center / 1.25, level.center / 1.8)
    const unfamiliar = exemplars(lang, level.center * 1.25, level.center * 5, level.center * 1.8)
    const separator = lang === 'ja' ? '、' : ', '
    if (gloss !== 'zh-Hans') return glossReaderLevelPrompt(lang, level.label, gloss, familiar, unfamiliar, separator)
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

/**
 * Level names that mean something to the reader (decision D13): English for Japanese readers is
 * anchored to 英検, otherwise CEFR; Japanese uses JLPT. The labels in vocabulary-bank.json are Chinese.
 */
const GLOSS_LEVEL_NAMES: Record<string, { ja?: string; en: string }> = {
    初中: { ja: '英検3級 (about A1–A2)', en: 'about A2' },
    高考: { ja: '英検準2級 (about A2–B1)', en: 'about B1' },
    四级: { ja: '英検2級 (about B1)', en: 'about B1–B2' },
    六级: { ja: '英検準1級 (about B2)', en: 'about B2' },
    雅思托福: { ja: '英検1級 (about C1)', en: 'about C1' },
    GRE: { en: 'about C2' },
    'N1 以上': { en: 'beyond JLPT N1' },
    接近母语者: { en: 'near-native' },
}
const GLOSS_LANGUAGE_NAMES: Record<ReaderLevelLang, string> = { en: 'English', fr: 'French', ja: 'Japanese' }

function glossReaderLevelPrompt(
    lang: ReaderLevelLang,
    label: string,
    gloss: Exclude<GlossLanguage, 'zh-Hans'>,
    familiar: string[],
    unfamiliar: string[],
    separator: string,
) {
    const named = GLOSS_LEVEL_NAMES[label]
    const name = named
        ? (gloss === 'ja' && lang === 'en' && named.ja) || named.en
        : lang === 'ja'
          ? `about JLPT ${label}`
          : `about ${label}`
    const groups = [
        familiar.length ? `they mostly know words like ${familiar.join(separator)}` : '',
        unfamiliar.length ? `words like ${unfamiliar.join(separator)} are mostly unfamiliar` : '',
    ].filter(Boolean)
    const rules = [
        unfamiliar.length ? `annotate words as rare as ${familiar.length ? 'the second group' : 'these'} or rarer` : '',
        familiar.length
            ? `do not annotate words as common as ${unfamiliar.length ? 'the first group' : 'these'} or more common when used in their usual sense`
            : '',
    ].filter(Boolean)
    const sentence = (text: string) => text.charAt(0).toUpperCase() + text.slice(1)
    return `The reader's ${GLOSS_LANGUAGE_NAMES[lang]} vocabulary is ${name}${groups.length ? `: ${groups.join('; ')}` : ''}${rules.length ? `. ${sentence(rules.join(', and '))}` : ''}`
}
