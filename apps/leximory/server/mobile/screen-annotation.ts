import { shortcutSelectionInputSchema, shortcutSelectionMaxBytes, shortcutSelectionResultSchema } from '@repo/api'
import { checkedResponse, jsonBody, query, type MobileOperation } from './http'
import { MobileError } from './errors'

export function createScreenAnnotationOperations(dependencies: {
    charge(userId: string, signal: AbortSignal): Promise<void>
    generate(image: Uint8Array, signal: AbortSignal): Promise<unknown>
}) {
    return {
        annotateShortcutSelection: async ({ request, subject, signal }) => {
            query(request, [])
            const { image } = shortcutSelectionInputSchema.parse(await jsonBody(request, 2_670_000, signal))
            const jpeg = Buffer.from(image, 'base64')
            if (
                jpeg.length < 4 ||
                jpeg.length > shortcutSelectionMaxBytes ||
                jpeg[0] !== 0xff ||
                jpeg[1] !== 0xd8 ||
                jpeg.at(-2) !== 0xff ||
                jpeg.at(-1) !== 0xd9
            ) {
                throw new MobileError('invalid_input')
            }
            await dependencies.charge(subject.userId, signal)
            signal.throwIfAborted()
            return checkedResponse(shortcutSelectionResultSchema, await dependencies.generate(jpeg, signal))
        },
    } satisfies Record<string, MobileOperation>
}
