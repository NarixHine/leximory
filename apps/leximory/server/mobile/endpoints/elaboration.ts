import 'server-only'
import { streamText } from 'ai'
import { mobileEndpoint } from '../http'
import { verify } from './verify'
import { catalogStore } from '../store'
import { browserStore } from '../browser-store'
import { definitionServices } from '../definition-services'
import { createElaborationOperations, elaborationInstructionsFor } from '../elaboration'
import { mobileNanoAI } from '../ai-config'

const operations = createElaborationOperations({
    definitions: definitionServices,
    browser: browserStore,
    catalog: catalogStore,
    async *generate({ context, language, gloss, definition, signal }) {
        const result = streamText({
            ...mobileNanoAI,
            abortSignal: signal,
            maxOutputTokens: 4096,
            instructions: elaborationInstructionsFor(language, gloss),
            prompt: JSON.stringify({ language, context, annotation: definition }),
        })
        for await (const text of result.textStream) yield text
    },
})

export const elaborateDefinition = mobileEndpoint(verify, operations.elaborateDefinition, 60000)
