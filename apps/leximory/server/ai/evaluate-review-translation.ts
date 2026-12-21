import { generateObject } from 'ai'
import { Lang } from '@repo/env/config'
import { reviewAI } from './config'
import { ReviewTranslationFeedbackSchema, type ReviewTranslationFeedback } from '@/lib/review'
import type { GlossLanguage } from '@repo/schema/mobile'
import { getReviewLanguageCopy, REVIEW_EXPLANATION_NAMES, type ReviewExerciseKind } from '@/lib/review-language'

export async function evaluateReviewTranslation({
    prompt,
    answer,
    keyword,
    submission,
    lang,
    explanation = 'zh-Hans',
    kind = 'translation',
}: {
    prompt: string
    answer: string
    keyword: string
    submission: string
    lang: Lang
    /** The language of the prompt sentence and of the feedback. */
    explanation?: GlossLanguage
    kind?: ReviewExerciseKind
}): Promise<ReviewTranslationFeedback> {
    if (kind === 'rewrite') {
        return evaluateReviewRewrite({
            prompt,
            answer,
            keyword,
            submission,
            language: lang === 'ja' ? 'Japanese' : 'English',
        })
    }
    const reviewCopy = getReviewLanguageCopy(lang)
    const language = REVIEW_EXPLANATION_NAMES[explanation]
    const promptLabel = explanation === 'zh-Hans' ? reviewCopy.promptLabel : `${language} prompt`

    const { object } = await generateObject({
        ...reviewAI,
        prompt: `<prompt>
<role>You are a strict, objective marker for a ${reviewCopy.targetLanguageName} translation exercise.</role>

<task>
Mark the student's ${reviewCopy.targetLanguageName} translation.

${promptLabel}: ${prompt}
Required keyword: ${keyword}
Reference ${reviewCopy.targetLanguageName} translation: ${answer}
Student's ${reviewCopy.targetLanguageName} translation: ${submission}
</task>

<criteria>
- ALWAYS accept natural variants when they preserve the meaning of the ${language} prompt and use the keyword appropriately. NEVER penalize for minor differences if the usage is standard and natural. 
- Be EXTREMELY FLEXIBLE with expressions, in particular word choices, tones and tenses, as long as they are reasonable (regardless of the reference translation answer).
- Look for mistranslations, missing meaning, incorrect grammar, unnatural keyword usage, or omitting the keyword when it should appear.
</criteria>

<annotation_guidelines>
- badPairs must ALWAYS point to the exact substrings from the student's answer (narrow down to the most precise chunk possible instead of including a large portion).
- improved should contain a corrected version plus a brief ${language} explanation (use symbols like \`→\`; be concrete with the "why" and "how", not just the "where").
- rationale should be one short ${language} sentence about the overall quality.
</annotation_guidelines>

<output_format>
Return a JSON object: {
  "rationale": string,
  "badPairs": [{"original": string, "improved": string}]
}
</output_format>
</prompt>`,
        schema: ReviewTranslationFeedbackSchema,
    })

    return object
}

async function evaluateReviewRewrite({
    prompt,
    answer,
    keyword,
    submission,
    language,
}: {
    prompt: string
    answer: string
    keyword: string
    submission: string
    language: string
}): Promise<ReviewTranslationFeedback> {
    const { object } = await generateObject({
        ...reviewAI,
        prompt: `<prompt>
<role>You are a strict, objective marker for a ${language} rewrite exercise.</role>

<task>
The student rewrote a plain ${language} sentence so that it uses the keyword.

Plain sentence: ${prompt}
Required keyword: ${keyword}
Reference rewrite: ${answer}
Student's rewrite: ${submission}
</task>

<criteria>
- ALWAYS accept natural variants that keep the meaning of the plain sentence and use the keyword appropriately, whatever the reference says.
- Be flexible with word choice, tone and tense as long as they are reasonable.
- Look for changed or missing meaning, incorrect grammar, unnatural or incorrect use of the keyword, or a missing keyword.
</criteria>

<annotation_guidelines>
- badPairs must ALWAYS point to the exact substrings from the student's answer, narrowed to the most precise chunk.
- improved should contain a corrected version plus a brief plain ${language} explanation (use symbols like \`→\`; say why and how, not just where).
- rationale should be one short plain ${language} sentence about the overall quality.
</annotation_guidelines>

<output_format>
Return a JSON object: {
  "rationale": string,
  "badPairs": [{"original": string, "improved": string}]
}
</output_format>
</prompt>`,
        schema: ReviewTranslationFeedbackSchema,
    })

    return object
}
