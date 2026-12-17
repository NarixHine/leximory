/**
 * Freezes every Simplified Chinese prompt the pure builders compose today, as a SHA-256 of each prompt. Localized explanation languages
 * (docs/native-ios/i18n-plan.md, 3.5) must leave these byte-identical. Regenerate only for a deliberate,
 * evaluated zh-Hans prompt change: UPDATE_PROMPT_SNAPSHOTS=1 node --conditions=react-server --import tsx --test tests/prompt-snapshots.test.ts
 */
import assert from 'node:assert/strict'
import { createHash } from 'node:crypto'
import { readFileSync, writeFileSync } from 'node:fs'
import { test } from 'node:test'
import { SUPPORTED_LANGS } from '@repo/schema/library'
import {
    englishAccentPrompt,
    mobileWordGuide,
    passageAnnotationGuide,
    wordAnnotationInstructions,
    wordAnnotationPrompt,
    wordGuide,
} from '../lib/prompt'
import { annotationPrompt } from '../server/ai/annotation-prompt'
import { readerLevelPrompt } from '../server/ai/reader-level'
import bank from '../server/ai/vocabulary-bank.json'

const snapshotURL = new URL('./fixtures/prompts.zh-Hans.json', import.meta.url)

function composeAll(): Record<string, unknown> {
    const prompts: Record<string, unknown> = {}
    for (const accent of ['BrE', 'AmE', 'British English'])
        prompts[`englishAccent:${accent}`] = englishAccentPrompt(accent)
    for (const lang of SUPPORTED_LANGS) {
        prompts[`wordGuide:${lang}`] = wordGuide(lang)
        prompts[`mobileWordGuide:${lang}`] = mobileWordGuide(lang)
        prompts[`wordAnnotationInstructions:${lang}`] = wordAnnotationInstructions(lang)
        for (const format of ['inline', 'jsonl'] as const)
            prompts[`passageAnnotationGuide:${lang}:${format}`] = passageAnnotationGuide(lang, format)
        prompts[`wordAnnotationPrompt:${lang}`] = wordAnnotationPrompt({
            lang,
            prompt: 'SENTENCE',
            exampleSentencePrompt: 'EXAMPLE',
            accent: 'ACCENT',
        })
        for (const compact of [false, true])
            for (const onlyComments of [false, true])
                for (const autoTrim of [false, true])
                    for (const readerLevel of ['', 'LEVEL'])
                        for (const accentPrompt of ['', 'ACCENT'])
                            prompts[
                                `annotationPrompt:${lang}:compact=${compact}:onlyComments=${onlyComments}:autoTrim=${autoTrim}:level=${readerLevel}:accent=${accentPrompt}`
                            ] = annotationPrompt({
                                lang,
                                input: 'INPUT',
                                compact,
                                onlyComments,
                                autoTrim,
                                readerLevel,
                                accentPrompt,
                            })
    }
    for (const [lang, { levels }] of Object.entries(bank.languages) as [
        keyof typeof bank.languages,
        { levels: { center: number }[] },
    ][])
        for (const { center } of levels)
            for (const adjustment of [-1, 0, 1])
                prompts[`readerLevelPrompt:${lang}:${center}:${adjustment}`] = readerLevelPrompt(
                    lang,
                    center,
                    adjustment,
                )
    return prompts
}

const digest = (value: unknown) => createHash('sha256').update(JSON.stringify(value)).digest('hex')

test('Simplified Chinese prompts are byte-identical to the frozen snapshot', () => {
    const prompts = Object.fromEntries(Object.entries(composeAll()).map(([key, value]) => [key, digest(value)]))
    if (process.env.UPDATE_PROMPT_SNAPSHOTS === '1') writeFileSync(snapshotURL, `${JSON.stringify(prompts, null, 1)}\n`)
    const frozen = JSON.parse(readFileSync(snapshotURL, 'utf8')) as Record<string, string>
    assert.deepEqual(Object.keys(prompts).sort(), Object.keys(frozen).sort())
    for (const [key, value] of Object.entries(prompts)) assert.equal(value, frozen[key], `${key} changed`)
})
