import 'server-only'
import { redis } from '@repo/kv/redis'
import type { ReviewConversation, ReviewTranslation } from '@/lib/review'

export async function publishReviewTranslation(
    key: string,
    generationId: string,
    wordId: string,
    translation: Pick<ReviewTranslation, 'prompt' | 'answer' | 'keyword'>,
) {
    await redis.eval(
        `
        local stored = redis.call('GET', KEYS[1])
        if not stored then return 0 end
        local progress = cjson.decode(stored)
        if progress.generationId ~= ARGV[1] then return 0 end
        if progress.published[ARGV[2]] then return 0 end
        progress.published[ARGV[2]] = true
        table.insert(progress.translations, cjson.decode(ARGV[3]))
        return redis.call('SET', KEYS[1], cjson.encode(progress), 'KEEPTTL')
        `,
        [key],
        [generationId, wordId, JSON.stringify(translation)],
    )
}

export async function replaceNativeReviewProgress(
    key: string,
    generationId: string,
    progress: { stage: 'complete'; story: string; translations: ReviewTranslation[]; conversation: ReviewConversation | null } | null,
) {
    await redis.eval(
        `
        local stored = redis.call('GET', KEYS[1])
        if not stored or cjson.decode(stored).generationId ~= ARGV[1] then return 0 end
        if ARGV[2] == '' then return redis.call('DEL', KEYS[1]) end
        return redis.call('SET', KEYS[1], ARGV[2])
        `,
        [key],
        [generationId, progress ? JSON.stringify(progress) : ''],
    )
}
