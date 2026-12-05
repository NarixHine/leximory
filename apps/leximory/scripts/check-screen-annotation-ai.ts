import { createGateway } from '@ai-sdk/gateway'
import { z } from 'zod'
import { mobileNanoAI } from '../server/mobile/ai-config'

const catalogSchema = z.object({ data: z.array(z.object({ id: z.string(), tags: z.array(z.string()).optional() })) })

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
    const model = catalog.data.find(({ id }) => id === mobileNanoAI.model)
    if (!model?.tags?.includes('vision') || !model.tags.includes('structured-output')) {
        throw new Error(`${mobileNanoAI.model} must support image input and structured output.`)
    }
    console.info(`Verified AI Gateway access and ${model.id} capabilities for screen annotation.`)
}

check().catch((error: unknown) => {
    console.error(error instanceof Error ? error.message : 'Screen annotation AI configuration check failed.')
    process.exitCode = 1
})
