import assert from 'node:assert/strict'
import { test } from 'node:test'
import { spawn } from 'node:child_process'
import { mkdtemp, mkdir, readFile, writeFile, symlink, rm } from 'node:fs/promises'
import { createServer } from 'node:net'
import { createRequire } from 'node:module'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { fileURLToPath } from 'node:url'
import { setTimeout as delay } from 'node:timers/promises'
import { startBackendFixture } from './helpers/backend-fixture'

const require = createRequire(import.meta.url)

test(
    'built Next.js invokes authenticated handlers and the production import pipeline',
    { timeout: 180000 },
    async () => {
        const root = await mkdtemp(join(tmpdir(), 'leximory-next-boundary-'))
        const reservation = createServer()
        await new Promise<void>((resolve) => reservation.listen(0, '127.0.0.1', resolve))
        const address = reservation.address()
        if (!address || typeof address === 'string') throw new Error('No local test port')
        const port = address.port
        await new Promise<void>((resolve, reject) => reservation.close((error) => (error ? reject(error) : resolve())))
        let output = ''
        let server: ReturnType<typeof spawn> | undefined
        const backend = await startBackendFixture()
        try {
            await symlink(fileURLToPath(new URL('../node_modules', import.meta.url)), join(root, 'node_modules'))
            await writeFile(
                join(root, 'package.json'),
                JSON.stringify({ name: 'mobile-boundary-runtime-test', private: true }),
            )
            // Each fixture builds once in a fresh directory, so a disk cache can never be reused.
            await writeFile(
                join(root, 'next.config.mjs'),
                `export default {
                    cacheComponents: true,
                    experimental: { webpackBuildWorker: true },
                    webpack(config) {
                        config.cache = false
                        return config
                    }
                }`,
            )
            await writeFile(
                join(root, 'tsconfig.json'),
                JSON.stringify({
                    compilerOptions: {
                        target: 'ES2022',
                        moduleResolution: 'bundler',
                        allowImportingTsExtensions: true,
                        strictNullChecks: true,
                        baseUrl: fileURLToPath(new URL('../', import.meta.url)),
                        paths: { '@/*': ['./*'] },
                    },
                }),
            )
            for (const workflow of ['article-annotation', 'account-deletion', 'apple-subscription', 'apple-recovery']) {
                const directory = join(root, 'app/api/workflows/ios', workflow)
                await mkdir(directory, { recursive: true })
                await writeFile(
                    join(directory, 'route.ts'),
                    await readFile(new URL(`../app/api/workflows/ios/${workflow}/route.ts`, import.meta.url), 'utf8'),
                )
            }
            const importDirectory = join(root, 'app/api/mobile/v1/libraries/[libraryId]/articles')
            await mkdir(importDirectory, { recursive: true })
            await writeFile(
                join(importDirectory, 'route.ts'),
                await readFile(
                    new URL('../app/api/mobile/v1/libraries/[libraryId]/articles/route.ts', import.meta.url),
                    'utf8',
                ),
            )
            const foldersDirectory = join(root, 'app/api/mobile/v1/libraries')
            await mkdir(foldersDirectory, { recursive: true })
            await writeFile(
                join(foldersDirectory, 'route.ts'),
                await readFile(new URL('../app/api/mobile/v1/libraries/route.ts', import.meta.url), 'utf8'),
            )
            const handler = `
            import { mobileEndpoint } from ${JSON.stringify(fileURLToPath(new URL('../server/mobile/http.ts', import.meta.url)))}
            import { mobileSubjectSchema } from '@repo/schema/mobile'
            const subject = mobileSubjectSchema.parse({ userId: 'runtime-reader' })
            const endpoint = mobileEndpoint(async token => token === 'runtime-test'
                ? { kind: 'authenticated', subject } : { kind: 'unauthenticated' },
                async ({ params, subject }) => ({ params, userId: subject.userId }))
            export const GET = endpoint
            export const POST = endpoint
        `
            for (const route of ['static', 'dynamic/[libraryId]']) {
                const directory = join(root, 'app/api', route)
                await mkdir(directory, { recursive: true })
                await writeFile(join(directory, 'route.ts'), handler)
            }
            const archiveDirectory = join(root, 'app/api/mobile/v1/libraries/[libraryId]/archive')
            await mkdir(archiveDirectory, { recursive: true })
            await writeFile(
                join(archiveDirectory, 'route.ts'),
                await readFile(
                    new URL('../app/api/mobile/v1/libraries/[libraryId]/archive/route.ts', import.meta.url),
                    'utf8',
                ),
            )
            for (const path of [
                'guest/session',
                'guest/session/revoke',
                'guest/definitions',
                'guest/definitions/[requestId]',
                'vocabulary',
                'review/check',
                'browser/home-pins',
                'browser/home-pins/[pinId]',
                'ebook-upload-grants',
                'libraries/[libraryId]/ebooks',
                'texts/[textId]/ebook-replace',
            ]) {
                const destination = join(root, 'app/api/mobile/v1', path)
                await mkdir(destination, { recursive: true })
                await writeFile(
                    join(destination, 'route.ts'),
                    await readFile(new URL('../app/api/mobile/v1/' + path + '/route.ts', import.meta.url), 'utf8'),
                )
            }
            // A deployment platform's adapter would package this throwaway app; it is only built to be served locally.
            const { NEXT_ADAPTER_PATH: _platformAdapter, ...hostEnv } = process.env
            const runNext = (args: string[]) => {
                const child = spawn(process.execPath, [require.resolve('next/dist/bin/next'), ...args], {
                    cwd: root,
                    env: { ...hostEnv, ...backend.env, NEXT_TELEMETRY_DISABLED: '1' },
                    stdio: ['ignore', 'pipe', 'pipe'],
                })
                child.stdout?.on('data', (data) => {
                    output += String(data)
                })
                child.stderr?.on('data', (data) => {
                    output += String(data)
                })
                return child
            }
            server = runNext(['build', root, '--webpack'])
            const build = server
            const stopBuild = setTimeout(() => build.kill('SIGTERM'), 90000)
            try {
                const code = await new Promise<number | null>((resolve, reject) => {
                    build.once('error', reject)
                    build.once('exit', resolve)
                })
                assert.equal(code, 0, 'Production route build failed:\n' + output)
            } finally {
                clearTimeout(stopBuild)
            }
            server = runNext(['start', root, '--hostname', '127.0.0.1', '--port', String(port)])
            const origin = `http://127.0.0.1:${port}`
            const deadline = Date.now() + 90000
            while (true) {
                if (server.exitCode !== null) throw new Error(`Next exited early:\n${output}`)
                try {
                    await fetch(origin + '/api/static', { signal: AbortSignal.timeout(1000) })
                    break
                } catch {
                    if (Date.now() > deadline) throw new Error(`Next did not start:\n${output}`)
                    await delay(100)
                }
            }
            for (const workflow of ['article-annotation', 'account-deletion', 'apple-subscription', 'apple-recovery']) {
                const response = await fetch(`${origin}/api/workflows/ios/${workflow}`, {
                    method: 'POST',
                    headers: { 'content-type': 'application/json' },
                    body: '{}',
                })
                assert.equal(
                    response.status,
                    403,
                    `unsigned ${workflow} must be rejected before external I/O: ${await response.text()}`,
                )
            }
            const guestInput = await fetch(origin + '/api/mobile/v1/guest/session', {
                method: 'POST',
                headers: { 'content-type': 'application/json' },
                body: JSON.stringify({ unsupported: true }),
            })
            assert.equal(guestInput.status, 400, output + '\n' + (await guestInput.clone().text()))
            const guestDenied = await fetch(origin + '/api/mobile/v1/guest/definitions', {
                method: 'POST',
                headers: { 'content-type': 'application/json', authorization: 'Bearer forged' },
                body: '{}',
            })
            assert.equal(guestDenied.status, 401)
            const saveDenied = await fetch(origin + '/api/mobile/v1/vocabulary', {
                method: 'POST',
                headers: { 'content-type': 'application/json' },
                body: '{}',
            })
            assert.equal(saveDenied.status, 401)
            const headers = { authorization: 'Bearer runtime-test' }
            const review = await fetch(origin + '/api/mobile/v1/review/check?date=2026-10-12&lang=en', {
                headers: { authorization: 'Bearer fixture-token' },
            })
            assert.equal(review.status, 200, output + '\n' + (await review.clone().text()))
            const snapshot = await review.json()
            assert.equal(snapshot.exists, true)
            const pinsURL = origin + '/api/mobile/v1/browser/home-pins'
            const pinHeaders = { authorization: 'Bearer fixture-token', 'content-type': 'application/json' }
            const pinId = '11111111-1111-4111-8111-111111111112'
            const pinBody = {
                title: ' Reading ',
                destination: { kind: 'webpage', url: 'https://reading.example' },
                sortOrder: 0,
                revision: '11111111-1111-4111-8111-111111111113',
                deleted: false,
            }
            const initialPins = await fetch(pinsURL, { headers: pinHeaders })
            assert.equal(initialPins.status, 200, await initialPins.clone().text())
            assert.deepEqual(await initialPins.json(), { items: [], nextCursor: null })
            const savePin = (body: unknown) =>
                fetch(pinsURL + '/' + pinId, { method: 'POST', headers: pinHeaders, body: JSON.stringify(body) })
            const beforeInvalidPin = backend.requests.length
            const invalidPin = await savePin({ ...pinBody, pinId })
            assert.equal(invalidPin.status, 400)
            assert.equal((await invalidPin.json()).error.code, 'invalid_input')
            assert.ok(backend.requests.slice(beforeInvalidPin).every((request) => !request.startsWith('POST ')))
            const savedPin = await savePin(pinBody)
            assert.equal(savedPin.status, 200, await savedPin.clone().text())
            assert.equal(savedPin.headers.get('cache-control'), 'private, no-store')
            const pin = await savedPin.json()
            assert.equal(pin.id, pinId)
            assert.equal(pin.title, 'Reading')
            assert.equal(pin.destination.url, 'https://reading.example/')
            const listedPins = await fetch(pinsURL, { headers: pinHeaders })
            assert.deepEqual(await listedPins.json(), { items: [pin], nextCursor: null })
            for (const method of ['GET', 'POST']) {
                const response = await fetch(origin + '/api/static', { method, headers })
                assert.equal(response.status, 200, output + '\n' + (await response.clone().text()))
                assert.deepEqual(await response.json(), { params: {}, userId: 'runtime-reader' })
                assert.equal(response.headers.get('cache-control'), 'private, no-store')
            }
            const dynamic = await fetch(origin + '/api/dynamic/library-123', { headers })
            assert.equal(dynamic.status, 200, output)
            assert.deepEqual(await dynamic.json(), { params: { libraryId: 'library-123' }, userId: 'runtime-reader' })
            const folderInput = { name: 'Reading', language: 'en', requestId: 'fresh-account-folder' }
            const createFolder = () =>
                fetch(origin + '/api/mobile/v1/libraries', {
                    method: 'POST',
                    headers: { authorization: 'Bearer fixture-token', 'content-type': 'application/json' },
                    body: JSON.stringify(folderInput),
                })
            const created = await createFolder()
            assert.equal(created.status, 200, output + '\n' + (await created.clone().text()))
            const folder = await created.json()
            assert.equal(folder.name, 'Reading')
            assert.equal(folder.owned, true)
            assert.equal(backend.balance(), 20)
            assert.equal(backend.words.size, 1)
            backend.setBalance(73)
            const folderReplay = await createFolder()
            assert.equal(folderReplay.status, 200)
            assert.deepEqual(await folderReplay.json(), folder)
            assert.equal(backend.folders.size, 1)
            assert.equal(backend.words.size, 1)
            assert.equal(backend.balance(), 73, 'account bootstrap must preserve an existing balance')
            const ebookGrants = await fetch(origin + '/api/mobile/v1/ebook-upload-grants', {
                method: 'POST',
                headers: { authorization: 'Bearer fixture-token', 'content-type': 'application/json' },
                body: JSON.stringify({
                    kind: 'import',
                    targetId: folder.id,
                    title: 'Book',
                    filename: 'book.pdf',
                    requestId: 'runtime-ebook',
                    size: 15_000_000,
                    sha256: 'a'.repeat(64),
                }),
            })
            assert.equal(ebookGrants.status, 403, output + '\n' + (await ebookGrants.clone().text()))
            assert.equal((await ebookGrants.json()).error.code, 'ebook_subscription_required')
            const finalizeEbook = await fetch(
                origin +
                    '/api/mobile/v1/libraries/' +
                    folder.id +
                    '/ebooks?' +
                    new URLSearchParams({
                        title: 'Book',
                        filename: 'book.pdf',
                        requestId: 'runtime-ebook',
                        uploadId: 'b'.repeat(64),
                    }),
                {
                    method: 'POST',
                    headers: { authorization: 'Bearer fixture-token' },
                },
            )
            assert.equal(finalizeEbook.status, 403, output + '\n' + (await finalizeEbook.clone().text()))
            assert.equal((await finalizeEbook.json()).error.code, 'ebook_subscription_required')
            const archiveURL = origin + '/api/mobile/v1/libraries/' + folder.id + '/archive'

            for (const archived of [true, true, false]) {
                const response = await fetch(archiveURL, {
                    method: 'POST',
                    headers: { authorization: 'Bearer fixture-token', 'content-type': 'application/json' },
                    body: JSON.stringify({ archived }),
                })
                assert.equal(response.status, 200, output + '\n' + (await response.clone().text()))
                assert.deepEqual(await response.json(), { archived })
                assert.equal(response.headers.get('cache-control'), 'private, no-store')
                assert.deepEqual(backend.archived(), archived ? [folder.id] : [])
            }
            const denied = await fetch(origin + '/api/static')
            assert.equal(denied.status, 401)
            assert.equal((await denied.json()).error.code, 'unauthenticated')
            const importURL = origin + '/api/mobile/v1/libraries/' + folder.id + '/articles'
            const article = {
                requestId: 'production-import',
                title: 'River',
                content: 'Along the river bank.',
                annotate: true,
                onlyComments: false,
                generateTitle: false,
            }
            const importRequest = (body: unknown) =>
                fetch(importURL, {
                    method: 'POST',
                    headers: { authorization: 'Bearer fixture-token', 'content-type': 'application/json' },
                    body: JSON.stringify(body),
                })
            const imported = await importRequest(article)
            assert.equal(
                imported.status,
                200,
                output + '\n' + (await imported.clone().text()) + '\n' + backend.requests.join('\n'),
            )
            const saved = await imported.json()
            assert.equal(imported.headers.get('x-leximory-revision'), 'a'.repeat(40))
            const replay = await importRequest(article)
            assert.equal(replay.status, 200, await replay.clone().text())
            assert.deepEqual(await replay.json(), saved)
            assert.equal(backend.texts.size, 1)
            assert.equal(new Set(backend.events.map((event) => event.id)).size, 1)
            assert.equal(backend.events[0]?.name, '/api/workflows/ios/article-annotation')
            assert.equal(backend.events[0]?.environment, undefined)
            backend.rejectQueue({ status: 401, error: 'Event key not found' })
            const rejected = await importRequest({ ...article, requestId: 'rejected-import' })
            assert.equal(rejected.status, 503)
            assert.equal(
                (await rejected.json()).error.retryable,
                false,
                'a rejected queue credential must not be treated as a transient retry',
            )
            const acceptedCount = backend.events.length
            const textCount = backend.texts.size
            backend.rejectProfile(true)
            const unavailableProfile = await importRequest({ ...article, requestId: 'unavailable-profile' })
            assert.equal(unavailableProfile.status, 503)
            assert.equal(backend.events.length, acceptedCount)
            assert.equal(backend.texts.size, textCount, 'failed account initialization must stop downstream writes')
            backend.rejectProfile(false)
            await delay(1000)
            assert.match(
                output,
                /QUEUE_AUTHENTICATION_REJECTED/,
                'the production rejection must retain its safe provider code',
            )
            assert.match(output, /upstreamStatus: 401/, 'the production rejection must retain the provider status')
            assert.doesNotMatch(
                output,
                /fixture-event-key|fixture-service-key/,
                'request diagnostics must not expose service credentials',
            )
            assert.doesNotMatch(output, /mobile\.mutation\.effect_failed/, output)
        } finally {
            if (server && server.exitCode === null) {
                const child = server
                const stopped = new Promise<void>((resolve) => child.once('exit', () => resolve()))
                child.kill('SIGTERM')
                await stopped
            }
            await rm(root, { recursive: true, force: true })
            await backend.close()
        }
    },
)
