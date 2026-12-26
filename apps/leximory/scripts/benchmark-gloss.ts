/**
 * Evaluation gate for tap-to-define explanation languages (docs/native-ios/i18n-plan.md, 3.5).
 * Generates each case with the production word model under the zh-Hans baseline and the ja/en
 * profiles, validates the field contract, and has a judge score every output on the same rubric.
 *
 * Cases are passages from real texts kept outside the repository: a JSON object mapping en, fr and ja to
 * paragraphs in which [[ ]] marks one selection.
 *
 *   AI_GATEWAY_API_KEY=… node --conditions=react-server --import tsx scripts/benchmark-gloss.ts <cases.json> <out-dir> [arm…]
 */
import { mkdir, readFile, writeFile } from 'node:fs/promises'
import { join } from 'node:path'
import { generateText, Output } from 'ai'
import { z } from 'zod'
import { englishAccentPrompt, mobileWordGuide } from '@/lib/prompt'
import {
    ENGLISH_MOBILE_WORD_PROMPT_EN,
    ENGLISH_MOBILE_WORD_PROMPT_JA,
    FRENCH_MOBILE_WORD_PROMPT_EN,
    FRENCH_MOBILE_WORD_PROMPT_JA,
    JAPANESE_MOBILE_WORD_PROMPT_EN,
    englishAccentPromptInEnglish,
} from '@/lib/prompt/gloss-word.prompt'
import { wordAI } from '@/server/ai/config'

type Content = 'en' | 'fr' | 'ja'
type Gloss = 'zh-Hans' | 'ja' | 'en'

const JUDGE_MODEL = 'anthropic/claude-haiku-5.5'
/** USD per million tokens, input and output. */
const PRICES: Record<string, [number, number]> = {
    [wordAI.model]: [0.1, 0.29],
    [JUDGE_MODEL]: [0.1, 0.5],
}

interface Arm {
    id: string
    content: Content
    gloss: Gloss
    instructions: string
}
const ACCENT = 'AmE'
const ARMS: Arm[] = [
    {
        id: 'zh/en',
        content: 'en',
        gloss: 'zh-Hans',
        instructions: `${mobileWordGuide('en')}\n${englishAccentPrompt(ACCENT)}`,
    },
    { id: 'zh/fr', content: 'fr', gloss: 'zh-Hans', instructions: mobileWordGuide('fr') },
    { id: 'zh/ja', content: 'ja', gloss: 'zh-Hans', instructions: mobileWordGuide('ja') },
    {
        id: 'ja/en',
        content: 'en',
        gloss: 'ja',
        instructions: `${ENGLISH_MOBILE_WORD_PROMPT_JA}\n${englishAccentPromptInEnglish(ACCENT)}`,
    },
    { id: 'ja/fr', content: 'fr', gloss: 'ja', instructions: FRENCH_MOBILE_WORD_PROMPT_JA },
    {
        id: 'en/en',
        content: 'en',
        gloss: 'en',
        instructions: `${ENGLISH_MOBILE_WORD_PROMPT_EN}\n${englishAccentPromptInEnglish(ACCENT)}`,
    },
    { id: 'en/fr', content: 'fr', gloss: 'en', instructions: FRENCH_MOBILE_WORD_PROMPT_EN },
    { id: 'en/ja', content: 'ja', gloss: 'en', instructions: JAPANESE_MOBILE_WORD_PROMPT_EN },
]

const LANGUAGE_NAMES: Record<Content | Gloss, string> = {
    en: 'English',
    fr: 'French',
    ja: 'Japanese',
    'zh-Hans': 'Simplified Chinese',
}

/** The output guard from the plan: field contract, plus the explanation language of the definition field. */
function validate(text: string, gloss: Gloss, content: Content): string[] {
    const issues: string[] = []
    const match = /^\s*\{\{([^{}]+)\}\}?\s*$/u.exec(text)
    const fields = match?.[1]?.split('||').map((field) => field.trim())
    if (
        !fields ||
        fields.length < 3 ||
        fields.length > (content === 'ja' ? 4 : 5) ||
        fields.slice(0, 3).some((f) => !f)
    )
        return ['field contract']
    const definition = fields[2]!
    const han = /\p{Script=Han}/u.test(definition)
    const explanation = fields.slice(2).join(' ')
    if (gloss === 'ja' && !/[\p{Script=Hiragana}\p{Script=Katakana}]/u.test(explanation))
        issues.push('no kana in explanation')
    if (gloss === 'en' && content !== 'ja' && han) issues.push('Han in definition')
    if (gloss === 'zh-Hans' && !han) issues.push('no Han in definition')
    if (gloss === 'en' && content === 'ja' && !/[A-Za-z]{3,}.*[A-Za-z]{3,}/u.test(definition))
        issues.push('no English explanation')
    // Italic CJK renders as slanted glyphs in the reader. Emphasis runs pair up left to right.
    const italics = explanation.replace(/\*\*\*|\*\*/gu, '').match(/\*[^*]+\*/gu) ?? []
    if (italics.some((run) => /[\p{Script=Han}\p{Script=Hiragana}\p{Script=Katakana}]/u.test(run)))
        issues.push('italic CJK')
    return issues
}

const verdictSchema = z.object({
    accuracy: z.number().int().min(1).max(5),
    language: z.number().int().min(1).max(5),
    usefulness: z.number().int().min(1).max(5),
    presentation: z.number().int().min(1).max(5),
    hallucinatedEtymology: z.boolean(),
    comment: z.string(),
})
type Verdict = z.infer<typeof verdictSchema>

/** The house format of each pair, so the judge does not score deliberate choices as mistakes. */
function design(content: Content, gloss: Gloss): string {
    const reader = LANGUAGE_NAMES[gloss]
    if (content === 'en')
        return `The definition field is: a bold head with an English part-of-speech abbreviation and a short sense in ${reader}; the IPA in backticks; an optional italic collocation; then a short English definition and an italic English example sentence. The English definition and example are deliberate, so the reader meets a plain monolingual definition next to the gloss.`
    if (content === 'fr')
        return `The definition field is: a bold head with a French part-of-speech abbreviation (n.m., n.f., v., v.pr., adj. …) and a sense in ${reader}; the IPA in backticks; an optional italic construction; then a French definition and a French note starting "Ici," on the sense in this passage. The French definition and note are deliberate immersion.`
    return gloss === 'zh-Hans'
        ? 'The definition field is: a bold head ［part of speech］（reading／Simplified Chinese sense）, then an explanation in Japanese. The Japanese explanation is deliberate: Chinese readers read kanji.'
        : `The definition field is: a bold head ［part of speech］（reading／${reader} sense）, then an explanation in ${reader}.`
}

const JUDGE = (
    content: Content,
    gloss: Gloss,
) => `You review dictionary annotations produced for language learners. Score one annotation.

The annotation has fields separated by ||: form in text || lemma || definition || optional etymology || optional cognates. ${design(content, gloss)} Etymology is written as ***morpheme*** (gloss) + ***morpheme*** (gloss) and cognates as ***root*** (gloss) → **shared part**rest (gloss); that markup is the house style. Glosses inside the etymology and cognates are in ${LANGUAGE_NAMES[gloss]}.

Score each from 1 (poor) to 5 (excellent):
- accuracy: the lemma, part of speech, sense in this context, pronunciation and any grammar note are correct. A wrong contextual sense caps accuracy at 2. Lower it only for errors you are certain of.
- language: the parts written in ${LANGUAGE_NAMES[gloss]} (the bold sense, notes in it, etymology and cognate glosses) are natural and idiomatic for a native reader and at a learner's register. The deliberate source-language parts described above do not count against it.
- usefulness: it helps this reader understand and remember the item: clear contextual meaning, notes on false friends or misleading loanwords for this reader where relevant, readings for kanji, no padding.
- presentation: the reader can skim it. Every part sits in its slot, markup and punctuation separate the parts consistently, and there is no clutter: no redundant restatement, stray symbols or extra notes. Japanese or Chinese text must never be italic.
- hallucinatedEtymology: true if the etymology or cognates contain a claim you are confident is false or invented. False when those fields are absent or correct.
When the whole sentence is selected, the first two fields repeat the sentence and the third translates and explains it; that is by design.
Give a one-sentence comment naming the main problem, or "fine".`

const usage = new Map<string, { input: number; output: number }>()
function record(model: string, result: { usage: { inputTokens?: number; outputTokens?: number } }) {
    const total = usage.get(model) ?? { input: 0, output: 0 }
    total.input += result.usage.inputTokens ?? 0
    total.output += result.usage.outputTokens ?? 0
    usage.set(model, total)
}
const cost = () =>
    [...usage].reduce((sum, [model, { input, output }]) => {
        const [i, o] = PRICES[model] ?? [0, 0]
        return sum + (input * i + output * o) / 1e6
    }, 0)

async function limited<T>(tasks: (() => Promise<T>)[], concurrency: number): Promise<T[]> {
    const results: T[] = new Array(tasks.length)
    let next = 0
    await Promise.all(
        Array.from({ length: concurrency }, async () => {
            while (next < tasks.length) {
                const index = next++
                results[index] = await tasks[index]!()
            }
        }),
    )
    return results
}

async function main() {
    const [casesPath, out, ...only] = process.argv.slice(2)
    if (!casesPath || !out) throw new Error('Usage: benchmark-gloss.ts <cases.json> <out-dir> [arm…]')
    const CASES = JSON.parse(await readFile(casesPath, 'utf8')) as Record<Content, string[]>
    const arms = only.length ? ARMS.filter((arm) => only.includes(arm.id)) : ARMS
    const tasks = arms.flatMap((arm) =>
        CASES[arm.content].map((context) => async () => {
            const started = performance.now()
            let text = ''
            try {
                const result = await generateText({
                    ...wordAI,
                    maxOutputTokens: 4096,
                    instructions: arm.instructions,
                    prompt: context,
                    abortSignal: AbortSignal.timeout(120_000),
                })
                record(wordAI.model, result)
                text = result.text.trim()
            } catch (error) {
                text = `ERROR ${error instanceof Error ? error.message : String(error)}`
            }
            const durationMs = Math.round(performance.now() - started)
            const issues = validate(text, arm.gloss, arm.content)
            let verdict: Verdict | null = null
            try {
                const judged = await generateText({
                    model: JUDGE_MODEL,
                    instructions: JUDGE(arm.content, arm.gloss),
                    prompt: `Source language: ${LANGUAGE_NAMES[arm.content]}\nReader's explanation language: ${LANGUAGE_NAMES[arm.gloss]}\nPassage with the selection in [[ ]]: ${context}\n\nAnnotation:\n${text}`,
                    output: Output.object({ schema: verdictSchema }),
                    abortSignal: AbortSignal.timeout(120_000),
                })
                record(JUDGE_MODEL, judged)
                verdict = judged.output
            } catch (error) {
                console.error(`judge failed for ${arm.id}: ${error instanceof Error ? error.message : error}`)
            }
            console.log(`${arm.id.padEnd(32)} ${durationMs}ms ${issues.join(', ') || 'ok'}  $${cost().toFixed(4)}`)
            return { arm: arm.id, content: arm.content, gloss: arm.gloss, context, text, durationMs, issues, verdict }
        }),
    )
    const runs = await limited(tasks, 6)

    const summary = arms.map((arm) => {
        const mine = runs.filter((run) => run.arm === arm.id)
        const judged = mine.flatMap((run) => (run.verdict ? [run.verdict] : []))
        const mean = (key: 'accuracy' | 'language' | 'usefulness' | 'presentation') =>
            judged.reduce((sum, v) => sum + v[key], 0) / Math.max(judged.length, 1)
        return {
            arm: arm.id,
            cases: mine.length,
            accuracy: mean('accuracy'),
            language: mean('language'),
            usefulness: mean('usefulness'),
            presentation: mean('presentation'),
            hallucinations: judged.filter((v) => v.hallucinatedEtymology).length,
            guardFailures: mine.filter((run) => run.issues.length).length,
            medianMs: mine.map((run) => run.durationMs).sort((a, b) => a - b)[Math.floor(mine.length / 2)] ?? 0,
        }
    })

    const fmt = (n: number) => n.toFixed(2)
    const table = [
        '| Arm | Cases | Accuracy | Language | Usefulness | Presentation | Etymology flags | Guard failures | Median latency |',
        '| --- | --- | --- | --- | --- | --- | --- | --- | --- |',
        ...summary.map(
            (s) =>
                `| ${s.arm} | ${s.cases} | ${fmt(s.accuracy)} | ${fmt(s.language)} | ${fmt(s.usefulness)} | ${fmt(s.presentation)} | ${s.hallucinations} | ${s.guardFailures} | ${(s.medianMs / 1000).toFixed(1)} s |`,
        ),
    ].join('\n')
    const details = arms
        .map((arm) => {
            const rows = runs
                .filter((run) => run.arm === arm.id)
                .map((run) => {
                    const v = run.verdict
                    const scores = v
                        ? `${v.accuracy}/${v.language}/${v.usefulness}/${v.presentation}${v.hallucinatedEtymology ? ' etymology flag' : ''}`
                        : 'unjudged'
                    return `- ${run.context}\n  \`${run.text.replaceAll('`', 'ˋ')}\`\n  ${scores}${run.issues.length ? `, guard: ${run.issues.join(', ')}` : ''}. ${v?.comment ?? ''}`
                })
                .join('\n')
            return `### ${arm.id}\n\n${rows}`
        })
        .join('\n\n')
    const spend = [...usage]
        .map(([model, { input, output }]) => `${model}: ${input} input, ${output} output tokens`)
        .join('; ')
    await mkdir(out, { recursive: true })
    await writeFile(
        join(out, 'runs.json'),
        JSON.stringify({ generatedAt: new Date().toISOString(), summary, runs }, null, 2),
    )
    await writeFile(
        join(out, 'report.md'),
        `# Tap-to-define explanation-language benchmark\n\nGenerator ${wordAI.model} (reasoning ${wordAI.reasoning}); judge ${JUDGE_MODEL}. Scores are judge means on a 1–5 scale (accuracy/language/usefulness/presentation).\n\n${table}\n\nSpend: $${cost().toFixed(4)} (${spend}).\n\n## Every output\n\n${details}\n`,
    )
    console.log(`\n${table}\n\nSpend $${cost().toFixed(4)}. Report: ${join(out, 'report.md')}`)
}

void main()
