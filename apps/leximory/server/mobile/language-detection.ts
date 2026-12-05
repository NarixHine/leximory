import 'server-only'
import { redis } from '@repo/kv/redis'
import { ACTION_QUOTA_COST } from '@repo/env/config'
import { requireCommentaryQuota } from './quota-store'
import { runEvaluation } from '@/server/ai/evaluate'
import { browserLanguageQuestion, parseBrowserLanguage } from './browser-language'
import { mobileMutationID } from './vocabulary-save'

export async function detectLanguage(context: string, quote: string, userId?: string, signal?: AbortSignal) {
    signal?.throwIfAborted()
    const key = 'browser:language:v3:' + mobileMutationID(context, quote)
    const cached = await redis.get(key)
    signal?.throwIfAborted()
    if (cached) return parseBrowserLanguage(cached, quote)
    if (userId) await requireCommentaryQuota(userId, ACTION_QUOTA_COST.languageDetection, signal)
    const result = await runEvaluation({
        state: { selectedText: quote, context: context.slice(0, 4000) },
        questions: { language: browserLanguageQuestion(quote) },
        abortSignal: signal,
    })
    const language = parseBrowserLanguage(result.answers.language.choice, quote)
    await redis.set(key, language, { ex: 86400 })
    return language
}
