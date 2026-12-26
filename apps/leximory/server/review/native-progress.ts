import 'server-only'
import { redis } from '@repo/kv/redis'
import { z } from '@repo/schema'
import type { ReviewConversation, ReviewTranslation } from '@/lib/review'

export async function publishReviewTranslation(
    key: string,
    generationId: string,
    wordId: string,
    translation: Pick<ReviewTranslation, 'prompt' | 'answer' | 'keyword' | 'kind'>,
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
    progress: {
        stage: 'complete'
        translations: ReviewTranslation[]
        conversation: ReviewConversation | null
    } | null,
) {
    await redis.eval(
        `
        local stored = redis.call('GET', KEYS[1])
        if not stored then return 0 end
        local progress = cjson.decode(stored)
        if progress.generationId ~= ARGV[1] then return 0 end
        if ARGV[2] == '' then return redis.call('DEL', KEYS[1]) end
        return redis.call('SET', KEYS[1], ARGV[2])
        `,
        [key],
        [generationId, progress ? JSON.stringify(progress) : ''],
    )
}

type ReviewContent = {
    translations: ReviewTranslation[]
    conversation: ReviewConversation | null
}

const cachedProgressSchema = z.looseObject({
    stage: z.string(),
    generationId: z.string().optional(),
    translations: z.unknown().optional(),
    conversation: z.unknown().optional(),
})

type CachedReviewProgress = z.infer<typeof cachedProgressSchema>

async function updateReviewProgress(
    key: string,
    transform: (current: CachedReviewProgress | null) => CachedReviewProgress | null | undefined,
) {
    // Merge in JavaScript so an empty feedback array keeps its JSON array type.
    for (let attempt = 0; attempt < 6; attempt++) {
        // The prefix prevents the SDK from deserializing the Redis string used in the comparison.
        const raw = await redis.eval<[], string>(`return 'v' .. (redis.call('GET', KEYS[1]) or '')`, [key], [])
        const stored = raw.slice(1)
        const current = stored ? cachedProgressSchema.parse(JSON.parse(stored)) : null
        const updated = transform(current)
        if (updated === undefined) return
        const committed = await redis.eval<[string, string], number>(
            `
            if (redis.call('GET', KEYS[1]) or '') ~= ARGV[1] then return 0 end
            if ARGV[2] == '' then
                redis.call('DEL', KEYS[1])
            else
                redis.call('SET', KEYS[1], ARGV[2])
            end
            return 1
            `,
            [key],
            [stored, updated ? JSON.stringify(updated) : ''],
        )
        if (committed === 1) return
    }
    throw new Error('Review progress changed while saving')
}

export async function publishReviewEvaluation(key: string, review: ReviewContent) {
    await updateReviewProgress(key, (progress) => {
        const { translations, conversation } = review
        return { ...progress, stage: 'complete', translations, conversation }
    })
}
