import assert from 'node:assert/strict'
import { test } from 'node:test'
import { passageAnnotationGuide } from '@/lib/prompt'
import { annotationPrompt } from '../server/ai/annotation-prompt'
import { readerLevelPrompt } from '../server/ai/reader-level'
import { annotateWebpageBatch, webpageAnnotationBatches } from '../server/articles/webpage-annotation'

const pairs = [
    ['en', 'ja'],
    ['en', 'en'],
    ['fr', 'ja'],
    ['fr', 'en'],
    ['ja', 'en'],
] as const

test('passage guides for Japanese and English readers reuse the evaluated tap-to-define guides', () => {
    for (const [lang, gloss] of pairs) {
        for (const format of ['inline', 'jsonl'] as const) {
            const guide = passageAnnotationGuide(lang, format, gloss)
            assert.match(guide, /# Format and context examples/)
            assert.doesNotMatch(guide, /\[\[|Annotate only the settled target|Usually there is one marked span/)
            assert.doesNotMatch(guide, /输出|示例|注解/, `${lang}/${gloss} must not carry Chinese instructions`)
        }
    }
    assert.match(passageAnnotationGuide('en', 'inline', 'ja'), /\*\*adj\. 能力がある\*\*/)
    assert.match(passageAnnotationGuide('ja', 'inline', 'en'), /（かわいそう／pitiful）/)
})

test('pairs without an evaluated guide keep the Chinese passage prompts', () => {
    assert.equal(passageAnnotationGuide('ja', 'inline', 'ja'), passageAnnotationGuide('ja'))
    assert.equal(passageAnnotationGuide('zh', 'inline', 'en'), passageAnnotationGuide('zh'))
    const options = { lang: 'nl', input: 'passage', compact: true } as const
    assert.deepEqual(annotationPrompt({ ...options, gloss: 'en' }), annotationPrompt(options))
})

test('selection follows the reader’s first language', () => {
    const japanese = annotationPrompt({ lang: 'en', input: 'passage', compact: true, gloss: 'ja' }).instructions
    assert.match(japanese, /英検2級/)
    assert.match(japanese, /katakana loanword/)
    const english = annotationPrompt({ lang: 'fr', input: 'passage', compact: true, gloss: 'en' }).instructions
    assert.match(english, /False friends/)
    assert.match(english, /Cognates that look and mean the same/)
    const kanji = annotationPrompt({ lang: 'ja', input: 'passage', compact: true, gloss: 'en' }).instructions
    assert.match(kanji, /does not read kanji on sight/)
    const measured = annotationPrompt({
        lang: 'en',
        input: 'passage',
        compact: true,
        gloss: 'en',
        readerLevel: 'MEASURED',
    }).instructions
    assert.match(measured, /MEASURED\./)
    assert.doesNotMatch(measured, /CEFR B1–B2/)
    const glossary = annotationPrompt({ lang: 'fr', input: 'passage', onlyComments: true, gloss: 'ja' }).instructions
    assert.match(glossary, /Do not output the text/)
})

test('reader levels name exams the reader knows', () => {
    assert.match(
        readerLevelPrompt('en', 7200, 0, 'ja'),
        /^The reader's English vocabulary is 英検2級 \(about B1\): they mostly know/,
    )
    assert.match(readerLevelPrompt('en', 7200, 0, 'en'), /is about B1–B2/)
    assert.match(readerLevelPrompt('ja', 2800, 0, 'en'), /Japanese vocabulary is about JLPT N3/)
    assert.match(readerLevelPrompt('fr', 4900, 0, 'ja'), /French vocabulary is about B2/)
    assert.match(readerLevelPrompt('en', 44000, 0, 'en'), /is near-native/)
    assert.doesNotMatch(readerLevelPrompt('en', 11000, 0, 'en'), /[一-鿿]/)
})

test('article import asks Japanese and English readers in English and keeps their level out of the accent line', async () => {
    const [batch] = webpageAnnotationBatches('Along the river.', 5000)
    let system = ''
    await annotateWebpageBatch(
        batch!,
        'en',
        'ACCENT',
        async (request) => {
            system = request.system
            return '{"id":0,"annotations":[]}'
        },
        { gloss: 'ja', readerLevel: 'LEVEL' },
    )
    assert.match(system, /^You are annotating an article whose paragraphs are numbered/)
    assert.match(system, /LEVEL\./)
    assert.match(system, /\nACCENT\n/)
    assert.match(system, /日本語訳/)
    assert.doesNotMatch(system, /中文|逐段/)
})
