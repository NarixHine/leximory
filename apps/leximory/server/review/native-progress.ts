import 'server-only'
import { redis } from '@repo/kv/redis'
import { z } from '@repo/schema'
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
        if progress.generationId ~= ARGV[1] or progress.exercisesReady then return 0 end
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
        story: string
        translations: ReviewTranslation[]
        conversation: ReviewConversation | null
    } | null,
) {
    await redis.eval(
        `
        local stored = redis.call('GET', KEYS[1])
        if not stored then return 0 end
        local progress = cjson.decode(stored)
        if progress.generationId ~= ARGV[1] or progress.exercisesReady then return 0 end
        if ARGV[2] == '' then return redis.call('DEL', KEYS[1]) end
        return redis.call('SET', KEYS[1], ARGV[2])
        `,
        [key],
        [generationId, progress ? JSON.stringify(progress) : ''],
    )
}

type ReviewContent = {
    story: string
    translations: ReviewTranslation[]
    conversation: ReviewConversation | null
}

const cachedProgressSchema = z.looseObject({
    stage: z.string(),
    story: z.string().nullish(),
    generationId: z.string().optional(),
    exercisesReady: z.literal(true).optional(),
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
        const committed = await redis.eval<[string, string, number], number>(
            `
            if (redis.call('GET', KEYS[1]) or '') ~= ARGV[1] then return 0 end
            if ARGV[2] == '' then
                redis.call('DEL', KEYS[1])
            elseif ARGV[3] == '1' then
                redis.call('SET', KEYS[1], ARGV[2], 'KEEPTTL')
            else
                redis.call('SET', KEYS[1], ARGV[2])
            end
            return 1
            `,
            [key],
            [stored, updated ? JSON.stringify(updated) : '', updated?.exercisesReady ? 1 : 0],
        )
        if (committed === 1) return
    }
    throw new Error('Review progress changed while saving')
}

export async function publishNativeReviewExercises(key: string, generationId: string, review: ReviewContent) {
    await updateReviewProgress(key, (progress) => {
        if (progress?.generationId !== generationId || progress.exercisesReady) return
        const { story, translations, conversation } = review
        return { ...progress, exercisesReady: true, story, translations, conversation }
    })
}

export async function finishNativeReviewStory(key: string, generationId: string, story: string | null) {
    await updateReviewProgress(key, (progress) => {
        if (progress?.generationId !== generationId) {
            if (story && progress?.stage === 'complete' && !progress.story) return { ...progress, story }
            return
        }
        if (!progress.exercisesReady) return null
        return {
            stage: 'complete',
            story: story ?? progress.story,
            translations: progress.translations,
            conversation: progress.conversation,
        }
    })
}

export async function publishReviewEvaluation(key: string, review: ReviewContent) {
    await updateReviewProgress(key, (progress) => {
        const { story, translations, conversation } = review
        return {
            ...progress,
            stage: progress?.exercisesReady ? progress.stage : 'complete',
            story: progress?.story || story,
            translations,
            conversation,
        }
    })
}
