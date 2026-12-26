import { Client } from '@upstash/workflow'
import env from '@repo/env'
import { prefixUrl } from '@repo/env/config'
import type { GlossLanguage } from '@repo/schema/mobile'

interface StartReviewWorkflowParams {
    date: string
    lang: string
    userId: string
    progressKey: string
    generationId?: string
    /** Present for native requests; see lib/review-day.ts and docs/native-ios/i18n-plan.md, 3.2. */
    timeZone?: string
    gloss?: GlossLanguage
}

const workflowClient = new Client({ token: env.QSTASH_TOKEN })

export async function startReviewWorkflow({
    date,
    lang,
    userId,
    progressKey,
    generationId,
    timeZone,
    gloss,
}: StartReviewWorkflowParams) {
    const { workflowRunId } = await workflowClient.trigger({
        url: prefixUrl('/api/review/workflow'),
        body: { date, lang, userId, progressKey, generationId, timeZone, gloss },
        retries: 2,
    })

    return { workflowRunId }
}
