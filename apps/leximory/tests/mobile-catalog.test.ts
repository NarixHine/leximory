import { createClient } from '@supabase/supabase-js'
import type { Database } from '@repo/supabase/types'
import { createTextPageReader } from '../server/mobile/text-page-store'
import { Redis } from '@upstash/redis'
import { readAccountAllowance } from '../server/mobile/account-allowance'
import { testMobileHandler } from './helpers/mobile'
import { test } from 'node:test'
import assert from 'node:assert/strict'
import { mobileSubjectSchema } from '@repo/schema/mobile'
import {
    createCatalog,
    decodeTextCursor,
    PAGE_SIZE,
    type CatalogStore,
    type LibraryRow,
    type TextRow,
} from '../server/mobile/catalog'
import { createCatalogOperations } from '../server/mobile/catalog-operations'
const subject = mobileSubjectSchema.parse({ userId: 'reader' })
const own: LibraryRow = {
    id: 'library',
    name: '文库',
    lang: 'en',
    owner: 'reader',
    access: 0,
    starred_by: null,
    shadow: false,
}
const article: TextRow = {
    id: 'text',
    lib: own.id,
    title: 'Title',
    content: 'Opening\n\n:::recording\nThe final passage\n:::',
    topics: null,
    emoji: null,
    has_ebook: false,
    created_at: null,
    updated_at: null,
    no: null,
}
function store(overrides: Partial<CatalogStore> = {}): CatalogStore {
    return {
        library: async () => own,
        text: async () => article,
        libraries: async () => [own],
        texts: async () => [article],
        archived: async () => ['library'],
        audio: async () => 'https://example.com/signed.mp3',
        ...overrides,
    }
}
const signal = new AbortController().signal
for (const [label, owner, access, starred, allowed] of [
    ['owner', 'reader', 0, null, true],
    ['starred public', 'other', 1, ['reader'], true],
    ['private starred', 'other', 0, ['reader'], false],
    ['unstarred public', 'other', 1, [], false],
] as const) {
    test(`document authorization: ${label}`, async () => {
        const catalog = createCatalog(
            store({ library: async () => ({ ...own, owner, access, starred_by: starred ? [...starred] : null }) }),
        )
        if (allowed) assert.equal((await catalog.document(subject, 'text', signal)).document?.source, article.content)
        else await assert.rejects(catalog.document(subject, 'text', signal), { code: 'inaccessible' })
    })
}
test('ebook body is never returned as a complete document', async () => {
    const result = await createCatalog(store({ text: async () => ({ ...article, has_ebook: true }) })).document(
        subject,
        'text',
        signal,
    )
    assert.equal(result.text.format, 'ebook')
    assert.equal(result.document, null)
})
test('audio membership is checked before the signer is called', async () => {
    let signed = 0
    const catalog = createCatalog(
        store({
            audio: async () => {
                signed++
                return 'https://example.com/audio.mp3'
            },
        }),
    )
    await assert.rejects(catalog.audio(subject, 'text', 'unrelated', signal), { code: 'inaccessible' })
    assert.equal(signed, 0)
    const descriptor = await catalog.audio(subject, 'text', 'recording', signal)
    assert.equal(signed, 1)
    assert.ok(Date.parse(descriptor.expiresAt) > Date.now() + 3590_000)
})
test('archived and shadow metadata survive catalog mapping', async () => {
    const result = await createCatalog(store({ libraries: async () => [{ ...own, shadow: true }] })).libraries(
        subject,
        undefined,
        signal,
    )
    assert.equal(result.items[0]?.archived, true)
    assert.equal(result.items[0]?.shadow, true)
})
test('catalog pages fetch metadata only and keep bookmark URLs and cursor positions', async () => {
    const row = { ...article, bookmark_url: 'https://example.com/', no: 17 }
    const database = createClient<Database>('https://database.test', 'test-key', {
        global: {
            fetch: async (input) => {
                const params = new URL(String(input)).searchParams
                assert.equal(params.get('lib'), 'eq.' + own.id)
                assert.equal(params.get('limit'), String(PAGE_SIZE + 1))
                const columns = params.get('select')?.split(',') ?? ['*']
                assert.ok(!columns.includes('*') && !columns.includes('content'))
                const rows = Array.from({ length: PAGE_SIZE + 1 }, (_, i) => ({ ...row, id: 'text-' + i }))
                return Response.json(
                    rows.map((item) =>
                        Object.fromEntries(Object.entries(item).filter(([key]) => columns.includes(key))),
                    ),
                )
            },
        },
    })
    const catalog = createCatalog(store({ texts: createTextPageReader(database) }))
    const page = await catalog.texts(subject, own.id, undefined, signal)
    assert.equal(page.items.length, PAGE_SIZE)
    assert.equal(page.items[0]?.format, 'bookmark')
    assert.equal(page.items[0]?.bookmarkURL, row.bookmark_url)
    assert.deepEqual(decodeTextCursor(page.nextCursor ?? undefined, own.id), {
        libraryId: own.id,
        no: 17,
        createdAt: null,
        id: 'text-' + (PAGE_SIZE - 1),
    })
})
test('pagination reaches beyond 1000 rows with tied dates and null manual positions', async () => {
    const rows = Array.from(
        { length: 1107 },
        (_, index): TextRow => ({
            ...article,
            id: String(index).padStart(5, '0'),
            no: index < 600 ? null : 3,
            created_at: '2026-10-02T00:00:00Z',
        }),
    )
    const catalog = createCatalog(
        store({
            texts: async (libraryId, after) => {
                assert.equal(libraryId, own.id)
                const start = after ? rows.findIndex((row) => row.id === after.id) + 1 : 0
                return rows.slice(start, start + PAGE_SIZE + 1)
            },
        }),
    )
    let cursor: string | undefined
    const ids: string[] = []
    do {
        const result = await catalog.texts(subject, own.id, cursor, signal)
        ids.push(...result.items.map((item) => item.id))
        cursor = result.nextCursor ?? undefined
    } while (cursor)
    assert.equal(ids.length, rows.length)
    assert.equal(new Set(ids).size, rows.length)
})
test('cursor cannot be replayed in another library', async () => {
    const catalog = createCatalog(
        store({
            library: async (id) => ({ ...own, id }),
            texts: async () =>
                Array.from({ length: PAGE_SIZE + 1 }, (_, index) => ({ ...article, id: `text-${index}` })),
        }),
    )
    const page = await catalog.texts(subject, own.id, undefined, signal)
    await assert.rejects(catalog.texts(subject, 'other', page.nextCursor ?? undefined, signal), {
        code: 'invalid_input',
    })
})
test('inaccessible library never queries its texts', async () => {
    let calls = 0
    const catalog = createCatalog(
        store({
            library: async () => null,
            texts: async () => {
                calls++
                return []
            },
        }),
    )
    await assert.rejects(catalog.texts(subject, 'missing', undefined, signal), { code: 'inaccessible' })
    assert.equal(calls, 0)
})
test('accidental store scope mismatch fails closed', async () => {
    await assert.rejects(
        createCatalog(store({ texts: async () => [{ ...article, lib: 'other' }] })).texts(
            subject,
            own.id,
            undefined,
            signal,
        ),
        { code: 'service_unavailable' },
    )
})
test('HTTP adapter ignores cookies and returns private typed errors', async () => {
    const handler = testMobileHandler(
        createCatalogOperations({
            store: store(),
            account: async () => ({
                userId: subject.userId,
                plan: 'beginner',
                definitions: { used: 0, limit: 20, resetsIn: -2 },
            }),
        }),
        async () => ({ kind: 'authenticated', subject }),
    )
    const denied = await handler(
        new Request('https://example.com/api/mobile/v1/libraries', { headers: { cookie: 'session=anything' } }),
    )
    assert.equal(denied.status, 401)
    assert.equal(denied.headers.get('cache-control'), 'private, no-store')
    const success = await handler(
        new Request('https://example.com/api/mobile/v1/texts/text', { headers: { authorization: 'Bearer verified' } }),
    )
    assert.equal(success.status, 200)
    const payload = await success.json()
    assert.ok(payload.document.source.endsWith(':::'))
    assert.ok(
        payload.document.blocks.some((block: { displayText: string }) => block.displayText === 'The final passage'),
    )
})

test('library archive action validates access and derives the account from its bearer token', async () => {
    const { createLibraryArchiveOperations } = await import('../server/mobile/library-preferences')
    const changes: unknown[] = []
    const handler = testMobileHandler(
        createLibraryArchiveOperations({
            catalog: store(),
            setArchived: async (...input) => {
                changes.push(input.slice(0, 3))
            },
        }),
        async () => ({ kind: 'authenticated', subject }),
    )
    const request = (body: unknown) =>
        new Request('https://example.com/api/mobile/v1/libraries/library/archive', {
            method: 'POST',
            headers: { authorization: 'Bearer token' },
            body: JSON.stringify(body),
        })
    assert.equal((await handler(request({ archived: true, userId: 'other' }))).status, 400)
    assert.deepEqual(changes, [])
    assert.equal((await handler(request({ archived: true }))).status, 200)
    assert.equal((await handler(request({ archived: false }))).status, 200)
    assert.deepEqual(changes, [
        ['reader', 'library', true],
        ['reader', 'library', false],
    ])
    const denied = testMobileHandler(
        createLibraryArchiveOperations({
            catalog: store({ library: async () => null }),
            setArchived: async () => {
                throw Error('unauthorized write')
            },
        }),
        async () => ({ kind: 'authenticated', subject }),
    )
    assert.equal((await denied(request({ archived: true }))).status, 404)
})

test('store identity mismatches fail closed before following library membership', async () => {
    const wrongLibrary = createCatalog(store({ library: async () => ({ ...own, id: 'other' }) }))
    await assert.rejects(wrongLibrary.document(subject, 'text', signal), { code: 'service_unavailable' })
    const wrongText = createCatalog(store({ text: async () => ({ ...article, id: 'other' }) }))
    await assert.rejects(wrongText.document(subject, 'text', signal), { code: 'service_unavailable' })
})

for (const [raw, expected] of [
    [null, 0],
    ['0', 0],
    ['0.25', 0.25],
    ['0.29999999999999999', 0.3],
    ['1.05000000000000000004', 1.05],
    ['100.00000000000000001', 100],
] as const) {
    test(`sign-in account endpoint accepts Redis usage ${raw}`, async (t) => {
        t.mock.method(globalThis, 'fetch', async () => Response.json({ result: raw }))
        const redis = new Redis({ url: 'https://quota.fixture.invalid', token: 'fixture', enableAutoPipelining: false })
        const quotaStore = { get: (key: string) => redis.get(key), ttl: async () => (raw === null ? -2 : 300) }
        const handler = testMobileHandler(
            createCatalogOperations({
                store: store(),
                account: async ({ userId }) => ({
                    userId,
                    plan: 'beginner',
                    definitions: await readAccountAllowance({
                        store: quotaStore,
                        userId,
                        type: 'commentary',
                        limit: 20,
                    }),
                }),
            }),
            async () => ({ kind: 'authenticated', subject }),
        )
        const response = await handler(
            new Request('https://example.com/api/mobile/v1/me', {
                headers: { authorization: 'Bearer verified' },
            }),
        )
        assert.equal(response.status, 200)
        assert.equal(response.headers.get('cache-control'), 'private, no-store')
        assert.deepEqual(await response.json(), {
            userId: 'reader',
            plan: 'beginner',
            definitions: { used: expected, limit: 20, resetsIn: raw === null ? -2 : 300 },
        })
    })
}

for (const used of ['', ' ', 'not-a-number', 'Infinity', '1e999', '-1', -1, true, {}, undefined]) {
    test(`invalid stored usage still fails as a service error: ${JSON.stringify(used)}`, async () => {
        await assert.rejects(
            readAccountAllowance({
                store: { get: async () => used, ttl: async () => 300 },
                userId: 'reader',
                type: 'audio',
                limit: 3,
            }),
            { code: 'service_unavailable' },
        )
    })
}
