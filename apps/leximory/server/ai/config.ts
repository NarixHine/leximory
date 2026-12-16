import { GoogleLanguageModelOptions } from '@ai-sdk/google'

export const GEMINI_FLASH_MODEL = 'google/gemini-3.8-flash'
export const DEEPSEEK_FLASH_MODEL = 'deepseek/deepseek-v4.1-flash-1214'

export const nanoAI = {
    model: GEMINI_FLASH_MODEL,
    providerOptions: {
        google: {
            thinkingConfig: {
                thinkingLevel: 'low',
            },
            safetySettings: [
                {
                    category: 'HARM_CATEGORY_DANGEROUS_CONTENT',
                    threshold: 'BLOCK_NONE',
                },
                {
                    category: 'HARM_CATEGORY_SEXUALLY_EXPLICIT',
                    threshold: 'BLOCK_NONE',
                },
                {
                    category: 'HARM_CATEGORY_HATE_SPEECH',
                    threshold: 'BLOCK_NONE',
                },
                {
                    category: 'HARM_CATEGORY_HARASSMENT',
                    threshold: 'BLOCK_NONE',
                },
            ],
        } satisfies GoogleLanguageModelOptions,
    },
} as const

export const miniAI = {
    model: GEMINI_FLASH_MODEL,
    providerOptions: {
        google: {
            thinkingConfig: {
                thinkingLevel: 'medium',
            },
            safetySettings: [
                {
                    category: 'HARM_CATEGORY_DANGEROUS_CONTENT',
                    threshold: 'BLOCK_NONE',
                },
                {
                    category: 'HARM_CATEGORY_SEXUALLY_EXPLICIT',
                    threshold: 'BLOCK_NONE',
                },
                {
                    category: 'HARM_CATEGORY_HATE_SPEECH',
                    threshold: 'BLOCK_NONE',
                },
                {
                    category: 'HARM_CATEGORY_HARASSMENT',
                    threshold: 'BLOCK_NONE',
                },
            ],
        } satisfies GoogleLanguageModelOptions,
    },
} as const

/**
 * Fast path for the location resolver. It only has to fill a small structured
 * extraction, so a lite model with low reasoning beats the annotation model on latency.
 */
export const locationAI = {
    model: 'google/gemini-3.5-flash-lite',
    providerOptions: {
        google: {
            safetySettings: [...nanoAI.providerOptions.google.safetySettings],
        } satisfies GoogleLanguageModelOptions,
    },
} as const

/**
 * Dynamic per-word annotation
 */
export const wordAI = {
    model: DEEPSEEK_FLASH_MODEL,
    reasoning: 'none',
} as const

/**
 * Daily review generation and answer evaluation
 */
export const reviewAI = {
    model: DEEPSEEK_FLASH_MODEL,
    reasoning: 'low',
} as const
