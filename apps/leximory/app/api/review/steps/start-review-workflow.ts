import { Client } from '@upstash/workflow'
import env from '@repo/env'
import { prefixUrl } from '@repo/env/config'

interface StartReviewWorkflowParams {
    date: string
    lang: string
    userId: string
    progressKey: string
    generationId?: string
}

const workflowClient = new Client({ token: env.QSTASH_TOKEN })

export async function startReviewWorkflow({ date, lang, userId, progressKey, generationId }: StartReviewWorkflowParams) {
    const { workflowRunId } = await workflowClient.trigger({
        url: prefixUrl('/api/review/workflow'),
        body: { date, lang, userId, progressKey, generationId },
        retries: 2,
    })

    return { workflowRunId }
}
