import { randomUUID } from 'node:crypto'
import { shortcutSelectionInputSchema, shortcutSelectionMaxBytes, shortcutSelectionResultSchema } from '@repo/api'
import type { Lang } from '@repo/schema/library'
import type { BrowserStore } from './browser'
import type { DefinitionServices } from './definitions'
import { checkedResponse, jsonBody, query, requestGlossLanguage, type MobileOperation } from './http'
import { MobileError, mobileDependency } from './errors'
import { prepareDefinition, type DefinitionGenerationServices } from './definition-generation'
import { retryShortcutPersistence } from './shortcuts'

export function createScreenAnnotationOperations(dependencies: {
    charge(userId: string, signal: AbortSignal): Promise<void>
    readSelection(
        image: Uint8Array,
        signal: AbortSignal,
    ): Promise<{ quote: string; context: string; language: Lang } | null>
    shadowLibrary: BrowserStore['shadowLibrary']
    definitions: DefinitionGenerationServices & Pick<DefinitionServices, 'save'>
    after(work: () => Promise<void>): void
}) {
    return {
        annotateShortcutSelection: async ({ request, subject, signal }) => {
            query(request, [])
            const { image, format } = shortcutSelectionInputSchema.parse(await jsonBody(request, 2_670_000, signal))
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
            const selection = await dependencies.readSelection(jpeg, signal)
            signal.throwIfAborted()
            if (!selection) return { annotation: null }

            const { quote, context, language } = selection
            const annotation = await mobileDependency('screen.definition', async () => {
                const generate = await prepareDefinition(dependencies.definitions, {
                    subject,
                    language,
                    context,
                    cacheVersion: 'browser-definition-v1',
                    gloss: requestGlossLanguage(request),
                    signal,
                    prepaid: true,
                })
                return generate(signal)
            })
            const result = checkedResponse(shortcutSelectionResultSchema, {
                annotation: {
                    selection: quote,
                    explanation: annotation.definition,
                    ...(format === 'definition' ? { lookup: { language, annotation } } : {}),
                },
            })
            signal.throwIfAborted()
            const requestId = randomUUID()
            dependencies.after(async () => {
                await mobileDependency('screen.save', () =>
                    retryShortcutPersistence(async () => {
                        const library = await dependencies.shadowLibrary(subject, language)
                        await dependencies.definitions.save(subject, library, language, annotation, requestId)
                    }),
                )
            })
            return result
        },
    } satisfies Record<string, MobileOperation>
}
