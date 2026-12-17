import type { GlossLanguage } from '@repo/schema/mobile'
import type { ReactNode } from 'react'
import { Lang } from '@repo/env/config'

export interface LanguageStrategy {
    type: Lang
    name: string
    emoji: string
    periodMark: string
    // for corpus
    welcome: string
    // for annotation
    maxChunkSize: number
    maxArticleLength: number
    selectionContextRadius: number
    sentenceEndMarkers: string
    exampleSentencePrompt: string
    // for UI
    FormattedReadingTime?: (text: string) => ReactNode
    proseClassName?: string
    defineLabel: string
    defineClassName: string
    dictionaryLink?: (word: string) => string
    isDropcapEnabled: boolean
    // Whether words are separated by spaces (false for scripts like Chinese/Japanese,
    // where adjacent inline highlights would otherwise visually merge)
    hasWordSpacing: boolean
    reviewLabels?: {
        lockMessage: (requiredTranslations: number) => ReactNode
    }
    // for library card
    libraryCardLabels: {
        learningWith: ReactNode
    }
    articleTitleFont?: string
    // for ebook
    isRTL: boolean
    lineHeight: string
    pageFormat: (page: number, total: number, chapter?: string | null) => string
}

export interface LanguageServerStrategy {
    type: Lang
    // for annotation
    /** Written in the reader's explanation language; zh-Hans when omitted. */
    getAccentPrompt: (userId: string, gloss?: GlossLanguage) => string | Promise<string>
}
