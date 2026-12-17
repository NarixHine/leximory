import 'server-only'
import { getAccentPreference } from '@/server/db/preference'
import { englishAccentPromptFor } from '@/lib/prompt'
import { createLanguageServerStrategy } from './utils'

export const englishStrategy = createLanguageServerStrategy({
    type: 'en',
    async getAccentPrompt(userId, gloss) {
        return englishAccentPromptFor(await getAccentPreference({ userId }), gloss)
    },
})

export const chineseStrategy = createLanguageServerStrategy({
    type: 'zh',
})

export const frenchStrategy = createLanguageServerStrategy({
    type: 'fr',
})

export const japaneseStrategy = createLanguageServerStrategy({
    type: 'ja',
})

export const notListedStrategy = createLanguageServerStrategy({
    type: 'nl',
})

export const languageServerStrategies = [
    englishStrategy,
    frenchStrategy,
    chineseStrategy,
    japaneseStrategy,
    notListedStrategy,
]

export default function getLanguageServerStrategy(lang: string) {
    return languageServerStrategies.find((strategy) => strategy.type === lang) ?? notListedStrategy
}
