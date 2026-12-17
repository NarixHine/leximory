import 'server-only'
import { setTimeout as delay } from 'node:timers/promises'
import { z } from 'zod'
import {
    reviewSelectionSchema,
    reviewSnapshotSchema,
    reviewTimelineSchema,
    reviewStartSchema,
    reviewTranslationSchema,
    reviewConversationSchema,
} from '@repo/api'
import { parseCommentParams } from '@/lib/comment'
import type { TimelineData } from '@/server/db/review'
import { mobileErrorFromStatus } from './errors'
import { checkedResponse, jsonBody, query, requestTimeZone, type MobileContext, type MobileOperation } from './http'

const reviewStreamType = 'application/x-ndjson'

type ReviewBackendOperation = (request: Request, userId: string) => Promise<Response>
type ReviewDependencies = {
    timeline(userId: string, cursor: string | undefined, timeZone: string | undefined): Promise<TimelineData>
    check: ReviewBackendOperation
    start: ReviewBackendOperation
    translation: ReviewBackendOperation
    conversation: ReviewBackendOperation
    charge(userId: string, action: 'reviewTranslation' | 'reviewConversation', signal: AbortSignal): Promise<void>
}

async function forwardSubmission(
    context: MobileContext,
    operation: ReviewBackendOperation,
    schema: z.ZodType,
    charge?: () => Promise<void>,
) {
    query(context.request, [])
    const input = schema.parse(await jsonBody(context.request, 8192, context.signal))
    const headers = new Headers(context.request.headers)
    const body = JSON.stringify(input)
    headers.set('Content-Type', 'application/json')
    headers.delete('Content-Length')
    const request = new Request(context.request.url, {
        method: 'POST',
        headers,
        body,
        signal: context.signal,
    })
    await charge?.()
    const response = await operation(request, context.subject.userId)
    if (!response.ok) throw mobileErrorFromStatus(response.status)
    return checkedResponse(z.object({ success: z.boolean() }), await response.json())
}

export function createReviewOperations(dependencies: ReviewDependencies) {
    return {
        reviewTimeline: async ({ request, subject }) => {
            const parameters = query(request, ['cursor'])
            const cursor = z.string().max(100).optional().parse(parameters.cursor)
            const timeline = await dependencies.timeline(subject.userId, cursor, requestTimeZone(request))
            const days = timeline.days.map((day) => ({
                ...day,
                words: day.words.map((word) => {
                    const [original, lemma, definition, etymology, cognates] = parseCommentParams(word.word)
                    return {
                        ...word,
                        word: original ?? lemma ?? '',
                        fields: definition
                            ? {
                                  original: original ?? '',
                                  lemma: lemma ?? original ?? '',
                                  definition,
                                  etymology: etymology || null,
                                  cognates: cognates || null,
                              }
                            : null,
                    }
                }),
            }))
            return checkedResponse(reviewTimelineSchema, { ...timeline, days, nextCursor: timeline.nextCursor ?? null })
        },
        reviewCheck: async ({ request, subject, signal }) => {
            reviewSelectionSchema.parse(query(request, ['date', 'lang']))
            const read = async (signal: AbortSignal) => {
                signal.throwIfAborted()
                const forwarded = new Request(request.url, { method: 'GET', headers: request.headers, signal })
                const response = await dependencies.check(forwarded, subject.userId)
                if (!response.ok) throw mobileErrorFromStatus(response.status)
                return checkedResponse(reviewSnapshotSchema, await response.json())
            }
            const first = await read(signal)
            if (request.headers.get('accept') !== reviewStreamType) {
                return first
            }

            const encoder = new TextEncoder()
            const frame = (snapshot: typeof first) =>
                JSON.stringify(checkedResponse(reviewSnapshotSchema, snapshot)) + '\n'
            const started = performance.now()
            const cancel = new AbortController()
            const streamSignal = AbortSignal.any([signal, cancel.signal])
            let previous = frame(first)
            return new Response(
                new ReadableStream<Uint8Array>({
                    start(controller) {
                        controller.enqueue(encoder.encode(previous))
                        if (!first.inProgress) controller.close()
                    },
                    async pull(controller) {
                        try {
                            while (performance.now() - started < 20_000) {
                                await delay(performance.now() - started < 10_000 ? 300 : 900, undefined, {
                                    signal: streamSignal,
                                })
                                const snapshot = await read(streamSignal)
                                const next = frame(snapshot)
                                if (next !== previous) {
                                    previous = next
                                    controller.enqueue(encoder.encode(next))
                                    if (!snapshot.inProgress) controller.close()
                                    return
                                }
                            }
                            controller.close()
                        } catch (error) {
                            if (!cancel.signal.aborted) controller.error(error)
                        }
                    },
                    cancel() {
                        cancel.abort()
                    },
                }),
                {
                    headers: { 'Content-Type': reviewStreamType, 'X-Accel-Buffering': 'no' },
                },
            )
        },
        reviewStart: async (context) => forwardSubmission(context, dependencies.start, reviewStartSchema),
        reviewTranslation: async (context) =>
            forwardSubmission(context, dependencies.translation, reviewTranslationSchema, () =>
                dependencies.charge(context.subject.userId, 'reviewTranslation', context.signal),
            ),
        reviewConversation: async (context) =>
            forwardSubmission(context, dependencies.conversation, reviewConversationSchema, () =>
                dependencies.charge(context.subject.userId, 'reviewConversation', context.signal),
            ),
    } satisfies Record<string, MobileOperation>
}
