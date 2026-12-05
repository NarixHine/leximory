import 'server-only'
import {
    experimental_evaluate as evaluate,
    type Experimental_EvaluationQuestion,
    type Experimental_EvaluationResult,
} from 'ai'

export const EVALUATION_MODEL = 'typesafe-ai/jev'
export const VISION_EVALUATION_MODEL = 'typesafe-ai/jev-1.14.0'

export const EVALUATION_STATE_CONTENT_LIMIT = 12000

export type EvaluationState = Parameters<typeof evaluate>[0]['state']

export type EvaluationAnswers<QUESTIONS extends Record<string, Experimental_EvaluationQuestion>> =
    Experimental_EvaluationResult<QUESTIONS>['answers']

export async function runEvaluation<const QUESTIONS extends Record<string, Experimental_EvaluationQuestion>>({
    state,
    questions,
    abortSignal,
    image,
}: {
    state: EvaluationState
    questions: QUESTIONS
    abortSignal?: AbortSignal
    image?: { mediaType: 'image/jpeg'; data: string }
}): Promise<{ answers: EvaluationAnswers<QUESTIONS> }> {
    const { answers } = await evaluate(
        image
            ? {
                  model: VISION_EVALUATION_MODEL,
                  state: [
                      { type: 'text', text: JSON.stringify(state) },
                      { type: 'file', ...image },
                  ],
                  questions,
                  abortSignal,
                  maxRetries: 0,
                  providerOptions: { gateway: { zeroDataRetention: true } },
              }
            : { model: EVALUATION_MODEL, state, questions, abortSignal },
    )
    return { answers }
}
