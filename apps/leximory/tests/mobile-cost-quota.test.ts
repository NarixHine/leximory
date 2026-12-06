import 'next/dist/server/node-environment-baseline.js'
import assert from 'node:assert/strict'
import { test } from 'node:test'
import { createHash } from 'node:crypto'
import { workAsyncStorage } from 'next/dist/server/app-render/work-async-storage.external.js'
import { createWorkStore } from 'next/dist/server/async-storage/work-store.js'
import { z } from 'zod'
import { MobileDependencyError } from '../server/mobile/errors'

// Production SDKs use fake external HTTP services, never live credentials or accounts.
for (const key of [
    'ELEVENLABS_API_KEY',
    'UPSTASH_REDIS_REST_TOKEN',
    'VAPID_PRIVATE_KEY',
    'CREEM_API_KEY',
    'CREEM_WEBHOOK_SECRET',
    'SUPABASE_SERVICE_ROLE_KEY',
    'AI_GATEWAY_API_KEY',
    'TABSTACK_API_KEY',
    'QSTASH_TOKEN',
    'QSTASH_CURRENT_SIGNING_KEY',
    'QSTASH_NEXT_SIGNING_KEY',
    'INNGEST_EVENT_KEY',
    'INNGEST_SIGNING_KEY',
    'NEXT_PUBLIC_VAPID_PUBLIC_KEY',
    'NEXT_PUBLIC_SUPABASE_ANON_KEY',
])
    process.env[key] = 'quota-fixture'
for (const key of [
    'SUPABASE_URL',
    'NEXT_PUBLIC_SUPABASE_URL',
    'UPSTASH_REDIS_REST_URL',
    'QSTASH_URL',
    'NEXT_PUBLIC_LEXIMORY_URL',
    'NEXT_PUBLIC_SIGN_IN_URL',
])
    process.env[key] = 'https://quota-fixture.test'

void test('production mobile stores reject paid work when quota is exhausted and reuse cached results', async (t) => {
    const userId = '6f4701e4-541b-4003-a1f6-ed8094d221da'
    const commands: unknown[][] = []
    let cachedOutline = false
    let cachedLanguage = false
    let allow = false
    const pages = ['Chapter one']
    const entries = [{ title: 'Chapter one', page: 1, depth: 0 }]
    const texts = new Map<string, Record<string, unknown>>()
    const vocabulary = new Map<string, { id: string; lib: string; word: string }>()
    let loseSaveResponse = true
    let rejectSave = false
    const screenModelCalls: string[] = []
    let screenSelection = 'They camped on the [[banks]] of the river.'
    t.mock.method(globalThis, 'fetch', async (input: RequestInfo | URL, init?: RequestInit) => {
        const url = new URL(input instanceof Request ? input.url : String(input))
        if (url.hostname === 'ai-gateway.vercel.sh') {
            const body = JSON.parse(String(init?.body))
            if (url.pathname.endsWith('/ai/evaluation-model')) {
                screenModelCalls.push('language')
                assert.deepEqual(body.state, {
                    selectedText: 'banks',
                    context: 'They camped on the [[banks]] of the river.',
                })
                return Response.json({ answers: { language: { type: 'choice', choice: 'en' } } })
            }
            assert.ok(url.pathname.endsWith('/ai/language-model'))
            const headers = new Headers(init?.headers)
            if (headers.get('ai-language-model-streaming') === 'false') {
                screenModelCalls.push('screenshot')
                assert.equal(body.prompt.at(-1).content[0].type, 'file')
                return Response.json({
                    content: [
                        {
                            type: 'text',
                            text: JSON.stringify({ selection: screenSelection }),
                        },
                    ],
                    finishReason: { unified: 'stop', raw: 'stop' },
                    usage: { inputTokens: { total: 836 }, outputTokens: { total: 41 } },
                })
            }
            screenModelCalls.push('definition')
            assert.deepEqual(body.prompt.at(-1).content, [
                { type: 'text', text: 'They camped on the [[banks]] of the river.' },
            ])
            return definitionStream('{{banks||bank||河岸||来自古诺尔斯语。||banking}}')
        }
        if (url.hostname === 'bookmark.test')
            return new Response('<title>Saved page</title>', {
                headers: { 'content-type': 'text/html' },
            })
        assert.equal(url.hostname, 'quota-fixture.test', 'Unexpected provider request')
        if (url.pathname === '/auth/v1/user' || url.pathname === `/auth/v1/admin/users/${userId}`)
            return Response.json({ id: userId, app_metadata: {} })
        if (url.pathname.endsWith('/users')) return Response.json([{ id: userId, plan: 'beginner' }])
        if (url.pathname.endsWith('/apple_subscriptions')) return Response.json([])
        if (url.pathname.endsWith('/libraries')) {
            if (url.searchParams.has('shadow')) assert.equal(url.searchParams.get('lang'), 'eq.en')
            return Response.json({ id: 'english-warehouse', owner: userId })
        }
        if (url.pathname.endsWith('/lexicon')) {
            if (init?.method === 'POST') {
                if (rejectSave) return Response.json({ code: 'XX000', message: 'Write rejected' }, { status: 503 })
                const row = z
                    .object({ id: z.uuid(), lib: z.string(), word: z.string() })
                    .parse(JSON.parse(String(init.body)))
                vocabulary.set(row.id, row)
                if (loseSaveResponse) {
                    loseSaveResponse = false
                    throw new Error('Response lost after vocabulary commit')
                }
                return new Response(null, { status: 201 })
            }
            return Response.json(vocabulary.get(url.searchParams.get('id')?.slice(3) ?? '') ?? null)
        }
        if (url.pathname.endsWith('/texts')) {
            if (init?.method === 'POST') {
                const row = JSON.parse(String(init.body))
                texts.set(row.id, { ...row, no: null, created_at: null, updated_at: null, topics: [] })
                return new Response(null, { status: 201 })
            }
            return Response.json(texts.get(url.searchParams.get('id')?.slice(3) ?? '') ?? null)
        }
        const execute = (command: unknown[]) => {
            commands.push(command)
            const [name, key] = command
            if (name === 'set') return 'OK'
            if (name === 'get') {
                if (cachedOutline && String(key).startsWith('mobile:pdf-outline-generation:'))
                    return JSON.stringify({
                        fingerprint: createHash('sha256').update(JSON.stringify(pages)).digest('hex'),
                        result: { entries },
                    })
                if (cachedLanguage && String(key).startsWith('browser:language:')) return JSON.stringify('en')
                return null
            }
            if (name === 'eval') return String(key).includes('INCRBYFLOAT') ? (allow ? 1 : 0) : 1
            throw Error('Unexpected Redis command: ' + name)
        }
        const body = JSON.parse(String(init?.body))
        return Response.json(
            Array.isArray(body[0]) ? body.map((c: unknown[]) => ({ result: execute(c) })) : { result: execute(body) },
        )
    })
    const { pdfOutlineStore } = await import('../server/mobile/pdf-outline-store')
    const { detectLanguage } = await import('../server/mobile/language-detection')
    const { browserStore } = await import('../server/mobile/browser-store')
    const { requireCommentaryQuota } = await import('../server/mobile/quota-store')
    const { POST: annotateScreen } = await import('../app/api/mobile/v1/shortcuts/screen-annotation/route')
    const { mobileSubjectSchema } = await import('@repo/schema/mobile')
    const signal = new AbortController().signal
    for (const requestId of ['one', 'two']) {
        await assert.rejects(
            pdfOutlineStore.generate(
                { userId, textId: 'book', sourceVersion: 'v1' },
                { requestId, pages, sourceVersion: 'v1' },
                signal,
            ),
            { code: 'quota_exceeded' },
        )
    }
    await assert.rejects(detectLanguage('[[hello]]', 'hello', userId), { code: 'quota_exceeded' })
    const bookmark = await browserStore.bookmark(
        mobileSubjectSchema.parse({ userId }),
        {
            id: 'library',
            name: 'Books',
            lang: 'en',
            owner: userId,
            access: 0,
            shadow: false,
            starred_by: null,
        },
        { requestId: 'bookmark-one', url: 'https://bookmark.test/page' },
    )
    assert.equal(bookmark.emoji, '🌐')
    const screenRequest = new Request('https://leximory.test/api/mobile/v1/shortcuts/screen-annotation', {
        method: 'POST',
        headers: { authorization: 'Bearer fixture' },
        body: JSON.stringify({ image: '/9j/2Q==' }),
    })
    const screen = await annotateScreen(screenRequest, { params: Promise.resolve({}) })
    assert.equal(screen.status, 429)
    const charges = () => commands.filter((c) => c[0] === 'eval' && String(c[1]).includes('INCRBYFLOAT'))
    assert.deepEqual(
        charges().map((c) => c.at(-2)),
        [1, 1, 0.01, 0.01, 0.6],
    )
    cachedOutline = true
    cachedLanguage = true
    assert.deepEqual(
        await pdfOutlineStore.generate(
            { userId, textId: 'book', sourceVersion: 'v1' },
            { requestId: 'one', pages, sourceVersion: 'v1' },
            signal,
        ),
        { entries },
    )
    assert.equal(await detectLanguage('[[hello]]', 'hello', userId), 'en')
    assert.equal(charges().length, 5)
    allow = true
    await requireCommentaryQuota(userId, 0.01, signal)
    assert.equal(charges().length, 6)
    cachedLanguage = false
    const jpeg = Buffer.alloc(90_000)
    jpeg.writeUInt16BE(0xffd8)
    jpeg.writeUInt16BE(0xffd9, jpeg.length - 2)
    const afterErrors: unknown[] = []
    const lookupScreen = async () => {
        const closers: (() => void)[] = []
        const tasks: Promise<unknown>[] = []
        const store = createWorkStore({
            page: '/api/mobile/v1/shortcuts/screen-annotation/route',
            buildId: 'fixture',
            previouslyRevalidatedTags: [],
            renderOpts: {
                assetPrefix: '',
                supportsDynamicResponse: true,
                cacheComponents: false,
                experimental: { isRoutePPREnabled: false, authInterrupts: false },
                waitUntil: (task) => {
                    tasks.push(task)
                },
                onClose: (close) => {
                    closers.push(close)
                },
                onAfterTaskError: (error) => {
                    afterErrors.push(error)
                },
            },
        })
        const response = await workAsyncStorage.run(store, () =>
            annotateScreen(
                new Request(screenRequest.url, {
                    method: 'POST',
                    headers: screenRequest.headers,
                    body: JSON.stringify({ image: jpeg.toString('base64'), format: 'definition' }),
                }),
                { params: Promise.resolve({}) },
            ),
        )
        return {
            response,
            async finish() {
                for (const close of closers) close()
                await Promise.all(tasks)
            },
        }
    }
    const { response: annotation, finish } = await lookupScreen()
    assert.equal(annotation.status, 200)
    assert.deepEqual(await annotation.json(), {
        annotation: {
            selection: 'banks',
            explanation: '河岸',
            lookup: {
                language: 'en',
                annotation: { lemma: 'bank', definition: '河岸', etymology: '来自古诺尔斯语。', cognates: 'banking' },
            },
        },
    })
    assert.deepEqual(screenModelCalls, ['screenshot', 'language', 'definition'])
    assert.equal(vocabulary.size, 0)
    await finish()
    assert.equal(afterErrors.length, 0)
    assert.deepEqual(
        Array.from(vocabulary.values(), ({ lib, word }) => ({ lib, word })),
        [{ lib: 'english-warehouse', word: '{{bank||bank||河岸||来自古诺尔斯语。||banking}}' }],
    )
    assert.deepEqual(
        charges()
            .slice(6)
            .map((c) => c.at(-2)),
        [0.6],
    )
    rejectSave = true
    const failedSave = await lookupScreen()
    assert.equal(failedSave.response.status, 200)
    await failedSave.finish()
    assert.equal(afterErrors.length, 1)
    assert.ok(afterErrors[0] instanceof MobileDependencyError)
    assert.equal(afterErrors[0].step, 'screen.save')
    assert.equal(vocabulary.size, 1)
    screenSelection = 'They camped on the banks of the river.'
    const beforeUnmarked = screenModelCalls.length
    const unmarked = await lookupScreen()
    assert.equal(unmarked.response.status, 200)
    assert.deepEqual(await unmarked.response.json(), { annotation: null })
    await unmarked.finish()
    assert.deepEqual(screenModelCalls.slice(beforeUnmarked), ['screenshot'])
    assert.equal(vocabulary.size, 1)
})

function definitionStream(output: string) {
    const parts = [
        { type: 'stream-start', warnings: [] },
        { type: 'text-start', id: 'annotation' },
        { type: 'text-delta', id: 'annotation', delta: output },
        { type: 'text-end', id: 'annotation' },
        {
            type: 'finish',
            finishReason: { unified: 'stop', raw: 'stop' },
            usage: { inputTokens: { total: 100 }, outputTokens: { total: 30 } },
        },
    ]
    return new Response(parts.map((part) => `data: ${JSON.stringify(part)}\n\n`).join(''), {
        headers: { 'content-type': 'text/event-stream' },
    })
}

test('production annotation generation leaves room for long selections and calls the provider once', async (t) => {
    const calls: number[] = []
    const output = '{{bridge the gap||bridge the gap||弥合差距}}'
    t.mock.method(globalThis, 'fetch', async (input: RequestInfo | URL, init?: RequestInit) => {
        const url = new URL(input instanceof Request ? input.url : String(input))
        assert.ok(url.pathname.endsWith('/ai/language-model'))
        const options = z.object({ maxOutputTokens: z.number() }).parse(JSON.parse(String(init?.body)))
        calls.push(options.maxOutputTokens)
        return definitionStream(output)
    })
    const { definitionServices } = await import('../server/mobile/definition-services')
    const quote = '字'.repeat(1024)
    for (const language of ['en', 'fr', 'ja', 'zh', 'nl'] as const) {
        let raw = ''
        for await (const delta of definitionServices.generate(
            `[[${quote}]]`,
            language,
            '',
            new AbortController().signal,
        ))
            raw += delta
        assert.equal(raw, output)
    }
    assert.equal(calls.length, 5)
    // The format repeats the selected text in two required fields before explaining it.
    assert.ok(
        calls.every((budget) => budget > quote.length * 2),
        'Long selections must leave room for the explanation after both required fields',
    )
})

test('ebook quota receipts survive retries and a quota reset without another deduction', async (t) => {
    const receipts = new Set<string>()
    let used = 0
    t.mock.method(globalThis, 'fetch', async (_input: RequestInfo | URL, init?: RequestInit) => {
        const raw = z.array(z.unknown()).parse(JSON.parse(String(init?.body)))
        const pipeline = Array.isArray(raw[0])
        const execute = (value: unknown) => {
            const command = z.array(z.union([z.string(), z.number()])).parse(value)
            assert.equal(command[0], 'eval')
            const key = String(command[4]),
                cost = Number(command[5]),
                limit = Number(command[6])
            assert.equal(command[7], '1', 'Ebook receipts must remain durable across quota periods')
            if (receipts.has(key)) return { result: 2 }
            if (used + cost > limit) return { result: 0 }
            used += cost
            receipts.add(key)
            return { result: 1 }
        }
        return Response.json(pipeline ? raw.map(execute) : execute(raw))
    })
    const { chargeCommentaryQuota } = await import('../server/mobile/quota-store')
    const charge = (id: string) =>
        chargeCommentaryQuota({ userId: 'reader', cost: 0.5, limit: 20, requestId: id, durableReceipt: true })
    assert.equal(await charge('ebook-passage-1'), true)
    assert.equal(await charge('ebook-passage-1'), true)
    assert.equal(used, 0.5)
    used = 20
    assert.equal(await charge('ebook-passage-1'), true)
    assert.equal(await charge('ebook-passage-2'), false)
    used = 0
    assert.equal(await charge('ebook-passage-1'), true)
    assert.equal(used, 0)
    assert.equal(await charge('ebook-passage-2'), true)
    assert.equal(used, 0.5)
})
