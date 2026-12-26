import 'server-only'
import { randomUUID } from 'node:crypto'
import { NextResponse } from 'next/server'
import { redis } from '@repo/kv/redis'
import { startReviewWorkflow } from '@/app/api/review/steps/start-review-workflow'
import { getFlashback } from '@/server/db/flashback'
import { replaceNativeReviewProgress } from './native-progress'
import { requestGlossLanguage, requestTimeZone } from '@/server/mobile/http'

export async function startReview(req: Request, userId: string, native = false) {
    try {
        const { date, lang } = await req.json()

        if (!date || !lang) {
            return NextResponse.json({ error: 'Missing date or lang' }, { status: 400 })
        }

        const progressKey = `review:${userId}:${date}:${lang}`

        const existingProgress = (await redis.get(progressKey)) as { stage?: string } | null
        if (existingProgress && existingProgress.stage !== 'complete') {
            return NextResponse.json({ success: true, inProgress: true })
        }

        // Check if we already have a flashback for this date
        const existingFlashback = await getFlashback({ userId, date, lang })

        if (existingFlashback) {
            // Return existing data immediately
            await redis.set(
                progressKey,
                {
                    stage: 'complete',
                    translations: existingFlashback.translations,
                    conversation: existingFlashback.conversation,
                },
                { nx: true },
            )
            console.log('Returning cached flashback for review generation')
            return NextResponse.json({ success: true, cached: true })
        }

        const generationId = native ? randomUUID() : undefined
        const initial = { stage: 'translations', translations: null, conversation: null }
        const claimed = generationId
            ? await redis.set(
                  progressKey,
                  { ...initial, translations: [], published: {}, generationId },
                  { nx: true, ex: 900 },
              )
            : await redis.set(progressKey, initial, { nx: true })

        if (!claimed) return NextResponse.json({ success: true, inProgress: true })

        try {
            await startReviewWorkflow({
                date,
                lang,
                userId,
                progressKey,
                generationId,
                // Only the native client sends these; the web keeps server days and Chinese.
                ...(native && { timeZone: requestTimeZone(req), gloss: requestGlossLanguage(req) }),
            })
        } catch (error) {
            if (generationId) await replaceNativeReviewProgress(progressKey, generationId, null)
            throw error
        }

        return NextResponse.json({ success: true })
    } catch (error) {
        console.error('Error starting review generation:', error)
        return NextResponse.json({ error: 'Failed to start generation' }, { status: 500 })
    }
}
