import { randomUUID } from 'node:crypto'
import { z } from 'zod'
import { resourceID } from '@repo/api'
import { deploymentRevision } from '@repo/env/deployment'
import {
    GLOSS_LANGUAGE_HEADER,
    TIME_ZONE_HEADER,
    glossLanguageSchema,
    type GlossLanguage,
    type MobileSubject,
} from '@repo/schema/mobile'
import { requireMobileSubject, type BearerVerifier } from './auth'
import { MobileError, MobileDependencyError, mobileErrorResponse } from './errors'
import { ExternalServiceError } from '../errors/external-service'

export interface MobileRequestContext {
    request: Request
    signal: AbortSignal
    params: Record<string, string>
    traceId: string
}
export interface MobileContext extends MobileRequestContext {
    subject: MobileSubject
}
export type MobileOperation = (context: MobileContext) => Promise<unknown>
export type PublicMobileOperation = (context: MobileRequestContext) => Promise<unknown>

const upstreamFailure = z.object({
    code: z
        .string()
        .regex(/^[A-Z0-9_]{1,32}$/)
        .optional(),
    name: z
        .string()
        .regex(/^[A-Za-z][A-Za-z0-9]{0,63}$/)
        .optional(),
})

function requestEndpoint<Identity extends object>(
    authenticate: (request: Request) => Promise<Identity>,
    operation: (context: MobileRequestContext & Identity) => Promise<unknown>,
    timeout: number,
) {
    return async (request: Request, context: { params: Promise<Record<string, string>> }): Promise<Response> => {
        const supplied = request.headers.get('X-Leximory-Request-ID')
        const traceId = supplied && /^[a-zA-Z0-9-]{1,64}$/.test(supplied) ? supplied : randomUUID()
        try {
            const identity = await authenticate(request)
            const params = z.record(z.string(), resourceID).parse((await context.params) ?? {})
            const signal = AbortSignal.any([request.signal, AbortSignal.timeout(timeout)])
            signal.throwIfAborted()
            const result = await operation({ request, ...identity, signal, params, traceId })
            signal.throwIfAborted()
            const response = result instanceof Response ? result : Response.json(result)
            response.headers.set('Cache-Control', 'private, no-store')
            response.headers.set('X-Leximory-Request-ID', traceId)
            if (deploymentRevision) response.headers.set('X-Leximory-Revision', deploymentRevision)
            return response
        } catch (error) {
            const response = mobileErrorResponse(error, request)
            if (response.status >= 500 && !request.signal.aborted) {
                let cause = error
                while (cause instanceof MobileError && cause.cause !== undefined) cause = cause.cause
                const upstream = upstreamFailure.safeParse(cause)
                console.error('mobile.request.failed', {
                    traceId,
                    operation: operation.name || 'anonymous',
                    method: request.method,
                    status: response.status,
                    ...(error instanceof MobileDependencyError ? { step: error.step } : {}),
                    ...(cause instanceof ExternalServiceError
                        ? { upstreamStatus: cause.status, service: cause.service }
                        : {}),
                    ...(upstream.success ? { upstreamCode: upstream.data.code, errorType: upstream.data.name } : {}),
                })
            }
            response.headers.set('X-Leximory-Request-ID', traceId)
            if (deploymentRevision) response.headers.set('X-Leximory-Revision', deploymentRevision)
            return response
        }
    }
}

export function mobileEndpoint(verify: BearerVerifier, operation: MobileOperation, timeout = 20000) {
    return requestEndpoint(
        async (request) => ({ subject: await requireMobileSubject(request, verify) }),
        operation,
        timeout,
    )
}

export function publicMobileEndpoint(operation: PublicMobileOperation, timeout = 20000) {
    return requestEndpoint(async () => ({}), operation, timeout)
}

/** The explanation language a request asks for. Builds that predate the header keep Simplified Chinese. */
export function requestGlossLanguage(request: Request): GlossLanguage {
    const parsed = glossLanguageSchema.safeParse(request.headers.get(GLOSS_LANGUAGE_HEADER))
    return parsed.success ? parsed.data : 'zh-Hans'
}

/** The reader's IANA time zone, or undefined when the header is missing or unknown, which keeps today's behaviour. */
export function requestTimeZone(request: Request): string | undefined {
    const zone = request.headers.get(TIME_ZONE_HEADER)
    if (!zone || zone.length > 64) return undefined
    try {
        return new Intl.DateTimeFormat('en-US', { timeZone: zone }).resolvedOptions().timeZone
    } catch {
        return undefined
    }
}

export async function bodyBytes(
    request: Request,
    maxBytes: number,
    signal = request.signal,
): Promise<Uint8Array<ArrayBuffer>> {
    const length = Number(request.headers.get('content-length') ?? 0)
    if (!Number.isFinite(length) || length < 0 || length > maxBytes) throw new MobileError('invalid_input')
    const reader = request.body?.getReader()
    if (!reader) throw new MobileError('invalid_input')
    const chunks: Uint8Array[] = []
    let size = 0
    const abort = () => {
        void reader.cancel().catch(() => {})
    }
    signal.addEventListener('abort', abort, { once: true })
    try {
        signal.throwIfAborted()
        while (true) {
            const { value, done } = await reader.read()
            signal.throwIfAborted()
            if (done) break
            size += value.byteLength
            if (size > maxBytes) {
                await reader.cancel()
                throw new MobileError('invalid_input')
            }
            chunks.push(value)
        }
        if (!size) throw new MobileError('invalid_input')
        return new Uint8Array(Buffer.concat(chunks))
    } finally {
        signal.removeEventListener('abort', abort)
        reader.releaseLock()
    }
}

export async function jsonBody(request: Request, maxBytes = 8192, signal = request.signal): Promise<unknown> {
    const bytes = await bodyBytes(request, maxBytes, signal)
    try {
        return JSON.parse(new TextDecoder('utf-8', { fatal: true }).decode(bytes))
    } catch {
        throw new MobileError('invalid_input')
    }
}

export function query(request: Request, allowed?: string[]): Record<string, string> {
    const parameters = new URL(request.url).searchParams
    const entries = new Map<string, string>()
    for (const [key, value] of parameters) {
        if ((allowed && !allowed.includes(key)) || entries.has(key)) throw new MobileError('invalid_input')
        entries.set(key, value)
    }
    return Object.fromEntries(entries)
}

export function checkedResponse<T>(schema: z.ZodType<T>, value: unknown): T {
    const parsed = schema.safeParse(value)
    if (!parsed.success) throw new MobileError('service_unavailable', { cause: parsed.error })
    return parsed.data
}

export function jsonOperation<Input, Output>(
    contract: { input: z.ZodType<Input>; output: z.ZodType<Output>; bodyLimit?: number },
    run: (input: Input, context: Pick<MobileContext, 'subject' | 'signal'>) => Promise<Output>,
): MobileOperation {
    return async ({ request, params, signal, subject }) => {
        const search = query(request)
        const body = contract.bodyLimit === undefined ? undefined : await jsonBody(request, contract.bodyLimit, signal)
        const input = contract.input.parse({ params, query: search, body })
        return checkedResponse(contract.output, await run(input, { subject, signal }))
    }
}
