import { createGateway } from '@ai-sdk/gateway'
import { z } from 'zod'
import { locationAI, wordAI } from '../server/ai/config'
import { VISION_EVALUATION_MODEL } from '../server/ai/evaluate'

const catalogSchema = z.object({
    data: z.array(z.object({ id: z.string(), type: z.string().optional(), tags: z.array(z.string()).optional() })),
})

async function check() {
    if (process.argv.includes('--deployment') && process.env.VERCEL !== '1' && !process.env.VERCEL_ENV) return
    const apiKey = process.env.AI_GATEWAY_API_KEY
    if (!apiKey) throw new Error('Set AI_GATEWAY_API_KEY for the Leximory deployment.')

    const timedFetch: typeof fetch = (input, init) => fetch(input, { ...init, signal: AbortSignal.timeout(10_000) })
    const gateway = createGateway({ apiKey, fetch: timedFetch })
    const [response] = await Promise.all([
        timedFetch('https://ai-gateway.vercel.sh/v1/models'),
        gateway.getCredits().catch(() => {
            throw new Error('Verify that AI_GATEWAY_API_KEY can access Vercel AI Gateway.')
        }),
    ])
    if (!response.ok) throw new Error('Could not read the Vercel AI Gateway model catalog.')
    const catalog = catalogSchema.parse(await response.json())
    const reader = catalog.data.find(({ id }) => id === locationAI.model)
    if (reader?.type !== 'language' || !reader.tags?.includes('vision') || !reader.tags.includes('structured-output'))
        throw new Error(`${locationAI.model} must support image input and structured output.`)
    const decision = catalog.data.find(({ id }) => id === VISION_EVALUATION_MODEL)
    if (decision?.type !== 'evaluation' || !decision.tags?.includes('vision'))
        throw new Error(`${VISION_EVALUATION_MODEL} must support image evaluation.`)
    if (!catalog.data.some(({ id, type }) => id === wordAI.model && type === 'language'))
        throw new Error(`${wordAI.model} must be available for 猫忆查.`)
    console.info('Verified AI Gateway access and model capabilities for screen annotation.')
}

check().catch((error: unknown) => {
    console.error(error instanceof Error ? error.message : 'Screen annotation AI configuration check failed.')
    process.exitCode = 1
})
