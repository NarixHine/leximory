import * as glossGuides from '../lib/prompt/gloss-word.prompt'
import { testMobileHandler } from './helpers/mobile'
import { test } from 'node:test'
import assert from 'node:assert/strict'
import { writeFile } from 'node:fs/promises'
import { mobileSubjectSchema } from '@repo/schema/mobile'
import {
    createDefinitionOperations,
    parseGeneratedDefinition,
    type DefinitionServices,
    type Receipt,
} from '../server/mobile/definitions'
import { renderDocument } from '../server/mobile/render-document'
import {
    englishAccentPrompt,
    instruction,
    mobileDefinitionInstructions,
    mobileWordGuide,
    supportedGloss,
    wordGuide,
} from '../lib/prompt'
import { prepareDefinition } from '../server/mobile/definition-generation'
import type { CatalogStore } from '../server/mobile/catalog'
const subject = mobileSubjectSchema.parse({ userId: 'reader' })

test('mobile NL guide examples preserve language-specific lemmas in the real definition parser', () => {
    const guide = mobileWordGuide('nl')
    assert.notEqual(guide, instruction.nl)
    // Article and web word paths retain their existing guides.
    assert.equal(wordGuide('nl'), instruction.nl)
    for (const language of ['fr', 'ja', 'zh'] as const) {
        assert.equal(wordGuide(language), instruction[language])
    }
    const examples = [...guide.slice(guide.indexOf('## 示例')).matchAll(/^\{\{[^\n]+\}\}$/gm)].map(([output]) =>
        parseGeneratedDefinition(output),
    )
    assert.deepEqual(
        examples.map(({ lemma }) => lemma),
        ['beschönigen', 'çekince', 'ذريعة', 'esgrimir'],
    )
    assert.deepEqual(
        examples.map(({ etymology, cognates }) => [etymology !== null, cognates !== null]),
        [
            [true, true],
            [false, false],
            [false, false],
            [true, false],
        ],
    )
    const [german, turkish, arabic] = examples
    assert.ok(german?.cognates && turkish && arabic)
    assert.match(german.definition, /etwas Negatives günstiger darstellen/)
    assert.match(german.cognates, /ver\*\*schön\*\*ern/)
    assert.match(turkish.definition, /bir düşünceye veya karara/)
    assert.match(arabic.definition, /جمعها ذَرَائِع/)
    for (const { definition } of examples) {
        const body = definition.replace(/^\*\*[^*]+\*\*\s*/, '')
        assert.doesNotMatch(body, /\p{Script=Han}/u)
        assert.match(body, /: \*[^*]+\*$/u)
    }
})

for (const { language, lemmas, fieldCounts } of [
    { language: 'fr', lemmas: ['entériner', 'se prévaloir de', 'illusoire'], fieldCounts: [3, 5, 5] },
    {
        language: 'ja',
        lemmas: ['瓜実顔', '可哀想', '逃げだす', '腑に落ちない', '怒り狂う'],
        fieldCounts: [3, 3, 3, 3, 4],
    },
    { language: 'zh', lemmas: ['乘', '衡人', '秋', '度'], fieldCounts: [3, 3, 3, 3] },
] as const) {
    test(`mobile ${language} word examples parse with the language's lemma and field contract`, () => {
        const guide = mobileWordGuide(language)
        assert.notEqual(guide, instruction[language])
        assert.equal(wordGuide(language), instruction[language])
        assert.ok(guide.length < instruction[language]!.length)
        const outputs = [...guide.slice(guide.indexOf('## 示例')).matchAll(/^\{\{[^\n]+\}\}$/gm)].map(
            ([output]) => output,
        )
        assert.deepEqual(
            outputs.map((output) => output.split('||').length),
            fieldCounts,
        )
        const definitions = outputs.map(parseGeneratedDefinition)
        assert.deepEqual(
            definitions.map(({ lemma }) => lemma),
            lemmas,
        )
        if (language === 'ja') {
            assert.ok(definitions.every(({ cognates }) => cognates === null))
            for (const { definition } of definitions) {
                assert.match(definition, /^\*\*［[^］]+］（[^）]+／[^）]+）\*\* /)
            }
            assert.match(definitions[1]?.definition ?? '', /<ruby>不憫<rt>ふびん<\/rt><\/ruby>/)
            assert.doesNotMatch(definitions[0]?.definition ?? '', /<ruby>/)
            assert.match(definitions[2]?.definition ?? '', /（逃げ出す／にげだす／逃走）/)
            assert.match(definitions[3]?.definition ?? '', /理屈は分かっても/)
        }
        if (language === 'zh') {
            assert.ok(definitions.every(({ etymology, cognates }) => etymology === null && cognates === null))
            for (const output of outputs) {
                const [original, lemma] = output.slice(2, -2).split('||')
                assert.equal(original, lemma)
            }
            assert.match(definitions[0]?.definition ?? '', /`shèng`/)
            assert.match(definitions[1]?.definition ?? '', /衡，同“横”/)
            assert.match(definitions[2]?.definition ?? '', /时机/)
        }
        if (language === 'fr') {
            assert.match(definitions[0]?.definition ?? '', /consacrer un déséquilibre/)
            assert.match(definitions[1]?.definition ?? '', /v\.pr\./)
            assert.match(definitions[2]?.cognates ?? '', /\[英\]/)
        }
    })
}

test('mobile English usage example preserves the word lemma and parenthesized phrase through parsing', () => {
    const output = mobileWordGuide('en').match(/^\{\{capable\|\|[^\n]+\}\}$/m)?.[0]
    assert.ok(output)
    const definition = parseGeneratedDefinition(output)
    assert.equal(definition.lemma, 'capable')
    assert.equal(
        definition.definition,
        '**adj. 有能力的** `ˈkeɪpəbl` *(be capable of)* having the ability to do something: *He is capable of working independently.*',
    )
})

test('a definition missing its final brace still parses', () => {
    assert.deepEqual(parseGeneratedDefinition('{{bore ... out||bear out||**phr. v. confirm** support}'), {
        lemma: 'bear out',
        definition: '**phr. v. confirm** support',
        etymology: null,
        cognates: null,
    })
})

test('every example in the Japanese and English explanation guides satisfies the mobile contract', () => {
    const { englishAccentPromptInEnglish: _accent, ...guides } = glossGuides
    for (const guide of Object.values(guides)) {
        const examples = [...guide.matchAll(/^\{\{[^\n]+\}\}$/gm)]
        assert.ok(examples.length >= 3)
        for (const [output] of examples) assert.doesNotThrow(() => parseGeneratedDefinition(output), output)
    }
})

test('adapted English article shots preserve contextual senses, lemmas, usage and optional fields', () => {
    const guide = mobileWordGuide('en')
    const examples = [...guide.matchAll(/^\{\{[^\n]+\}\}$/gm)].map(([output]) => parseGeneratedDefinition(output))
    const transpire = examples.find(({ lemma }) => lemma === 'transpire')
    const obsessed = examples.find(({ lemma }) => lemma === 'obsessed')
    const dawn = examples.find(({ lemma }) => lemma === 'dawn')
    assert.ok(transpire && obsessed && dawn)
    assert.equal(
        transpire.definition,
        '**v. 被发现；显露** `trænˈspaɪə` become known: *It later transpired that the documents were forged.*',
    )
    assert.match(transpire.etymology ?? '', /spirare/)
    assert.match(transpire.cognates ?? '', /in\*\*spir\*\*e/)
    assert.equal(
        obsessed.definition,
        '**adj. 被某念头困扰的** `əbˈsest` *(be obsessed with)* unable to stop thinking about something: *He was obsessed with the fear of making a mistake.*',
    )
    assert.match(obsessed.etymology ?? '', /过去分词转为形容词/)
    assert.match(obsessed.cognates ?? '', /\*\*sed\*\*entary/)
    assert.equal(
        dawn.definition,
        '**v. 开始变得明白** `dɔːn` *(dawn on somebody)* begin to become clear to someone: *It dawned on Mara that she had misread the timetable.*',
    )
    assert.equal(dawn.etymology, '由“天亮”引申为“开始明白”')
    assert.equal(dawn.cognates, null)
})

test('mobile English sojourn example uses the checked British noun pronunciation', () => {
    const guide = mobileWordGuide('en')
    const output = guide.match(/^\{\{sojourn\|\|[^\n]+\}\}$/m)?.[0]
    assert.ok(output)
    const definition = parseGeneratedDefinition(output)
    assert.equal(definition.lemma, 'sojourn')
    assert.match(definition.definition, /`ˈsɒdʒɜːn`/)
})
const document = renderDocument('A bank and another bank.\n\n{{embracing||embrace||欣然接受||来自法语||brace}}')
const selected = {
    textId: 'text',
    revision: document.revision,
    blockId: document.blocks[0]!.id,
    range: { location: 19, length: 4 },
}
const definition = { lemma: 'bank', definition: '河岸 🙂', etymology: null, cognates: null }
const store: CatalogStore = {
    library: async () => ({
        id: 'library',
        name: 'Library',
        lang: 'en',
        owner: 'reader',
        access: 0,
        starred_by: null,
        shadow: false,
    }),
    text: async () => ({
        id: 'text',
        lib: 'library',
        title: 'Title',
        content: document.source,
        no: null,
        created_at: null,
        updated_at: null,
        topics: [],
        emoji: null,
        has_ebook: false,
    }),
    libraries: async () => [],
    texts: async () => [],
    archived: async () => [],
    audio: async () => null,
}
function harness(overrides: Partial<DefinitionServices> = {}) {
    const receipts = new Map<string, Receipt>()
    const metrics = { charges: 0, generations: 0, saves: 0 }
    const services: DefinitionServices = {
        preferences: async () => ({ accent: 'British English', limit: 20 }),
        cached: async () => null,
        cache: async () => {},
        charge: async () => {
            metrics.charges++
            return true
        },
        async *generate(context) {
            metrics.generations++
            assert.ok(context.includes('another [[bank]]'))
            yield '{{bank||bank||河'
            yield '岸 🙂}}'
        },
        complete: async (id, receipt) => {
            receipts.set(id, receipt)
        },
        receipt: async (id) => receipts.get(id) ?? null,
        save: async (verified, library, lang, completed) => {
            metrics.saves++
            assert.equal(verified.userId, 'reader')
            assert.equal(library, 'library')
            assert.equal(lang, 'en')
            assert.ok(completed.lemma)
            return { id: 'word', libraryId: 'library' }
        },
        ...overrides,
    }
    return {
        handler: testMobileHandler(
            createDefinitionOperations({ store, services, requestID: () => 'request-native-fixture' }),
            async () => ({ kind: 'authenticated', subject }),
        ),
        metrics,
        receipts,
    }
}
function request(operation = 'definitions', input: unknown = selected) {
    let body = input
    if (operation === 'definitions' && input && typeof input === 'object' && 'textId' in input) {
        const { textId: _, ...rest } = input
        body = rest
    }
    return new Request(`https://example.com/api/mobile/v1/texts/text/${operation}`, {
        method: 'POST',
        headers: { authorization: 'Bearer verified', 'content-type': 'application/json' },
        body: JSON.stringify(body),
    })
}
test('actual HTTP handler streams the second occurrence and stores completed provenance', async () => {
    const h = harness()
    const response = await h.handler(request())
    assert.equal(response.headers.get('content-type'), 'application/x-ndjson')
    const bytes = await response.text()
    const frames = bytes
        .trim()
        .split('\n')
        .map((line) => JSON.parse(line))
    assert.deepEqual(
        frames.map((frame) => frame.kind),
        ['started', 'delta', 'delta', 'completed'],
    )
    assert.equal(frames.at(-1).definition.definition, '河岸 🙂')
    assert.equal(h.metrics.charges, 1)
    await writeFile(
        new URL('../../leximory-ios/Core/Tests/LeximoryCoreTests/Fixtures/definition-stream.ndjson', import.meta.url),
        bytes,
    )
    const saved = await h.handler(
        request('vocabulary', { occurrence: selected, completionId: frames[0].requestId, requestId: 'save' }),
    )
    assert.equal(saved.status, 200)
    assert.equal(h.metrics.saves, 1)
})
test('cache hit uses the same terminal contract without charging or generation', async () => {
    const h = harness({ cached: async () => definition })
    const frames = (await (await h.handler(request())).text())
        .trim()
        .split('\n')
        .map((line) => JSON.parse(line))
    assert.deepEqual(
        frames.map((frame) => frame.kind),
        ['started', 'completed'],
    )
    assert.equal(h.metrics.charges, 0)
    assert.equal(h.metrics.generations, 0)
})
test('provider bursts retain every character and flush before completion', async () => {
    const h = harness({
        async *generate() {
            for (const character of '{{bank||bank||河岸 🙂||古英语||bench}}') yield character
        },
    })
    const frames = (await (await h.handler(request())).text())
        .trim()
        .split('\n')
        .map((line) => JSON.parse(line))
    const deltas = frames.filter((frame) => frame.kind === 'delta')
    assert.equal(deltas.map((frame) => frame.text).join(''), '{{bank||bank||河岸 🙂||古英语||bench}}')
    assert.equal(deltas.length, 2)
    assert.equal(frames.at(-1).kind, 'completed')
    assert.deepEqual(frames.at(-1).definition, {
        lemma: 'bank',
        definition: '河岸 🙂',
        etymology: '古英语',
        cognates: 'bench',
    })
})
test('a phrase with omitted optional fields completes the streamed answer without regenerating', async () => {
    const output =
        '{{bridge the gap||bridge the gap||**phr. 弥合差距** reduce a difference: *Reading helps bridge the gap.*||||}}'
    const h = harness({
        async *generate() {
            h.metrics.generations++
            yield output
        },
    })
    const frames = (await (await h.handler(request())).text())
        .trim()
        .split('\n')
        .map((line) => JSON.parse(line))
    assert.equal(
        frames
            .filter((frame) => frame.kind === 'delta')
            .map((frame) => frame.text)
            .join(''),
        output,
    )
    assert.deepEqual(frames.at(-1), {
        kind: 'completed',
        requestId: 'request-native-fixture',
        definition: {
            lemma: 'bridge the gap',
            definition: '**phr. 弥合差距** reduce a difference: *Reading helps bridge the gap.*',
            etymology: null,
            cognates: null,
        },
    })
    assert.equal(h.metrics.generations, 1)
    assert.equal(h.receipts.size, 1)
})
test('an optional definition cache outage cannot fail an already generated answer', async () => {
    const h = harness({
        cache: async () => {
            throw new Error('Cache unavailable')
        },
    })
    const frames = (await (await h.handler(request())).text())
        .trim()
        .split('\n')
        .map((line) => JSON.parse(line))
    assert.equal(frames.at(-1).kind, 'completed')
    assert.deepEqual(frames.at(-1).definition, definition)
    assert.equal(h.metrics.generations, 1)
    assert.equal(h.receipts.size, 1)
})
test('empty required fields and malformed annotation structure still fail validation', () => {
    for (const output of [
        '{{||bank||meaning}}',
        '{{bank||||meaning}}',
        '{{bank||bank||||etymology}}',
        '{{bank||bank||meaning||source||cognate||extra}}',
        '{{bank||bank||unfinished',
    ]) {
        assert.throws(() => parseGeneratedDefinition(output))
    }
    assert.deepEqual(parseGeneratedDefinition('{{bank||bank||meaning||||bench}}'), {
        lemma: 'bank',
        definition: 'meaning',
        etymology: null,
        cognates: 'bench',
    })
})
test('a large multilingual provider chunk is split into bounded, decodable frames', async () => {
    const meaning = '🙂漢'.repeat(5000)
    const output = `{{bank||bank||${meaning}}}`
    const h = harness({
        async *generate() {
            yield output
        },
    })
    const records = (await (await h.handler(request())).text()).trim().split('\n')
    const frames = records.map((line) => JSON.parse(line))
    for (const record of records) assert.ok(Buffer.byteLength(record) < 65536)
    for (const frame of frames.filter((frame) => frame.kind === 'delta'))
        assert.ok(Buffer.byteLength(frame.text) < 8192)
    assert.equal(
        frames
            .filter((frame) => frame.kind === 'delta')
            .map((frame) => frame.text)
            .join(''),
        output,
    )
    assert.equal(frames.at(-1).definition.definition, meaning)
})
test('buffered text is delivered during a provider pause before generation completes', async () => {
    let resume: () => void = () => {}
    const paused = new Promise<void>((resolve) => {
        resume = resolve
    })
    const h = harness({
        async *generate() {
            yield '{{bank||bank||河'
            yield '岸'
            await paused
            yield '}}'
        },
    })
    const response = await h.handler(request())
    const reader = response.body!.getReader()
    try {
        const decoder = new TextDecoder()
        let received = ''
        while (!received.includes('"text":"岸"')) {
            const next = await reader.read()
            assert.equal(next.done, false)
            received += decoder.decode(next.value, { stream: true })
        }
        assert.doesNotMatch(received, /"kind":"completed"/)
        assert.equal(h.receipts.size, 0)
    } finally {
        resume()
        while (!(await reader.read()).done) {}
        reader.releaseLock()
    }
})
test('quota denial happens before streaming headers or generation', async () => {
    const h = harness({ charge: async () => false })
    const response = await h.handler(request())
    assert.equal(response.status, 429)
    assert.equal(h.metrics.generations, 0)
})
test('malformed provider output ends in failed and cannot create a save receipt', async () => {
    const h = harness({
        async *generate() {
            yield 'malformed'
        },
    })
    const frames = (await (await h.handler(request())).text())
        .trim()
        .split('\n')
        .map((line) => JSON.parse(line))
    assert.equal(frames.at(-1).kind, 'failed')
    assert.equal(h.receipts.size, 0)
})
test('save requires provenance or an actual embedded definition', async () => {
    const h = harness()
    const forged = await h.handler(
        request('vocabulary', { occurrence: selected, completionId: 'forged', requestId: 'save' }),
    )
    assert.equal(forged.status, 400)
    const incomplete = await h.handler(
        request('vocabulary', { occurrence: selected, completionId: null, requestId: 'save' }),
    )
    assert.equal(incomplete.status, 400)
    const block = document.blocks[1]!
    const span = block.spans[0]!
    const saved = await h.handler(
        request('vocabulary', {
            occurrence: { ...selected, blockId: block.id, range: span.range },
            completionId: null,
            requestId: 'save',
        }),
    )
    assert.equal(saved.status, 200)
    assert.equal(h.metrics.saves, 1)
})
test('forged destination, stale revision and invalid range never charge or save', async () => {
    const h = harness()
    const invalid = await h.handler(request('definitions', { ...selected, range: { location: 99, length: 4 } }))
    assert.equal(invalid.status, 400)
    const stale = await h.handler(request('definitions', { ...selected, revision: '0'.repeat(64) }))
    assert.equal(stale.status, 409)
    const forged = await h.handler(
        request('vocabulary', { occurrence: selected, completionId: null, requestId: 'save', libraryId: 'other' }),
    )
    assert.equal(forged.status, 400)
    assert.equal(h.metrics.charges, 0)
    assert.equal(h.metrics.saves, 0)
})
test('cache keys separate accent, language and context', async () => {
    const keys: string[] = []
    for (const accent of ['British English', 'American English']) {
        const h = harness({
            preferences: async () => ({ accent, limit: 20 }),
            cached: async (key) => {
                keys.push(key)
                return definition
            },
        })
        await (await h.handler(request())).text()
    }
    assert.notEqual(keys[0], keys[1])
})

test('save forwards a validated retry identity after checking provenance', async () => {
    let identity: string | undefined
    const h = harness({
        save: async (_, __, ___, ____, requestId) => {
            identity = requestId
            return { id: 'word', libraryId: 'library' }
        },
    })
    const block = document.blocks[1]!
    const body = {
        occurrence: { ...selected, blockId: block.id, range: block.spans[0]!.range },
        completionId: null,
        requestId: 'retry-identity',
    }
    assert.equal((await h.handler(request('vocabulary', body))).status, 200)
    assert.equal(identity, 'retry-identity')
    assert.equal((await h.handler(request('vocabulary', { ...body, requestId: 'invalid/key' }))).status, 400)
})

test('mobile definitions end with the parser contract after guide and dialect selection', () => {
    const english = mobileDefinitionInstructions('en', 'zh-Hans', 'BrE')
    assert.ok(english.startsWith(`${mobileWordGuide('en')}\n${englishAccentPrompt('BrE')}\n\n`))
    for (const language of ['en', 'fr', 'ja', 'zh', 'nl'] as const) {
        const instructions = mobileDefinitionInstructions(language, 'zh-Hans', 'BrE')
        assert.ok(instructions.startsWith(mobileWordGuide(language)))
        assert.match(instructions, /解析会失败.*{{.*}}.*\|\|.*不得添加任何额外内容.*$/)
    }
    for (const gloss of ['ja', 'en'] as const) {
        assert.match(
            mobileDefinitionInstructions('en', gloss, 'AmE'),
            /parsing will fail.*{{.*}}.*\|\|.*Add nothing else/,
        )
    }
})

test('explanation language picks an evaluated guide', () => {
    assert.equal(supportedGloss('en', 'ja'), 'ja')
    assert.equal(supportedGloss('ja', 'en'), 'en')
    assert.equal(supportedGloss('ja', 'ja'), 'zh-Hans')
    assert.equal(supportedGloss('zh', 'en'), 'zh-Hans')
    assert.equal(supportedGloss('nl', 'ja'), 'zh-Hans')
    assert.match(mobileDefinitionInstructions('en', 'ja', 'AmE'), /a Japanese reader[\s\S]*American English/)
})

test('definitions are generated and cached per explanation language', async () => {
    const requested: (string | undefined)[] = []
    const cache = new Map<string, unknown>()
    const services = {
        preferences: async () => ({ accent: 'AmE', limit: 10 }),
        cached: async (key: string) => (cache.get(key) as never) ?? null,
        cache: async (key: string, value: unknown) => void cache.set(key, value),
        charge: async () => true,
        async *generate(_context: string, _language: string, _accent: string, _signal: AbortSignal, gloss?: string) {
            requested.push(gloss)
            yield `{{bank||bank||**n. ${gloss}** side of a river}}`
        },
    }
    const subject = mobileSubjectSchema.parse({ userId: 'reader' })
    const signal = new AbortController().signal
    const define = async (gloss?: 'zh-Hans' | 'ja' | 'en') =>
        (
            await prepareDefinition(services, {
                subject,
                language: 'en',
                context: '[[bank]]',
                cacheVersion: 'v',
                gloss,
                signal,
            })
        )(signal)
    assert.match((await define('ja')).definition, /ja/)
    assert.match((await define()).definition, /zh-Hans/)
    assert.match((await define('zh-Hans')).definition, /zh-Hans/)
    assert.deepEqual(requested, ['ja', 'zh-Hans'])
})
