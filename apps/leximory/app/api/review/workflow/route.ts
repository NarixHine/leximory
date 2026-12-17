import { serve } from '@upstash/workflow/nextjs'
import { generateObject, generateText } from 'ai'
import { getWordsWithin } from '@repo/supabase/word'
import type { GlossLanguage } from '@repo/schema/mobile'
import { getWordsSavedBetween } from '@/server/db/word'
import { reviewDayRange } from '@/lib/review-day'
import { z } from '@repo/schema'
import { parseCommentParams } from '@/lib/comment'
import { reviewAI } from '@/server/ai/config'
import { Lang } from '@repo/env/config'
import incrCommentaryQuota from '@repo/user/quota'
import { ACTION_QUOTA_COST } from '@repo/env/config'
import { redis } from '@repo/kv/redis'
import { createFlashback, getFlashback } from '@/server/db/flashback'
import { getReviewLanguageCopy, REVIEW_EXPLANATION_NAMES, reviewExerciseKind } from '@/lib/review-language'
import { supportedGloss } from '@/lib/prompt'
import { LEXIMORY_WORLD_VIEW, type ReviewConversation } from '@/lib/review'

import { publishReviewTranslation, replaceNativeReviewProgress } from '@/server/review/native-progress'

const nativeTranslationSchema = z.object({
    prompt: z.string().trim().min(1),
    answer: z.string().trim().min(1),
})

interface ReviewWorkflowPayload {
    date: string
    lang: string
    userId: string
    progressKey: string
    generationId?: string
    timeZone?: string
    gloss?: GlossLanguage
}

interface GeneratedConversation {
    prompt: string
    keywords: string[]
}

interface ReviewGenerationProgress {
    stage: 'translations' | 'conversation' | 'complete'
    translations: Array<{ prompt: string; answer: string; keyword: string }> | null
    conversation: ReviewConversation | null
}

type PendingReviewResult =
    | { kind: 'translations'; value: Array<{ prompt: string; answer: string; keyword: string }> }
    | { kind: 'conversation'; value: GeneratedConversation | null }

async function generateConversation(
    words: Awaited<ReturnType<typeof getWordsWithin>>,
    reviewCopy: ReturnType<typeof getReviewLanguageCopy>,
): Promise<GeneratedConversation> {
    const selectedWords = [...words].sort(() => 0.5 - Math.random()).slice(0, Math.min(8, words.length))
    const selectedKeywords = selectedWords
        .map((word) => {
            const parts = word.word.replace(/\{\{|\}\}/g, '').split('||')
            return parts[1] || parts[0]
        })
        .filter(Boolean)

    const { object } = await generateObject({
        ...reviewAI,
        schema: z.object({
            prompt: z.string(),
        }),
        temperature: 1.2,
        prompt: `
${LEXIMORY_WORLD_VIEW}

你要为 Leximory 语言学习软件的每日练笔生成一个简明而有新意的写作情境，供用户回答小黑猫。

严格要求：
1. 输出内容必须使用用户正在学习词汇的目标语言：${reviewCopy.targetLanguageName}。
2. 叙述口吻必须是小黑猫，语气娴静、探问、好奇。假定双方并非初次接触。
3. 情境必须围绕这些关键词，尽量与尽可能多的关键词产生自然关联：${selectedKeywords.join(' / ')}；但是禁止刻意堆砌场景设定。且注意：**禁止在你的情境设定本身中出现这些关键词！**
4. 情境必须基于现实生活且具体、针对性强，可以邀请小白猫谈谈生活中的点滴思考、关于自身生活方方面面的介绍，如家中的陈设、学校里的社团、参与的社会实践课题，或对社会热点和新闻事件的倡议或异议。
5. 构建设定必须基于一个类人类社会，但禁止脱离猫忆世界的大体世界观。
6. 把这当作一次真实交流，鼓励用户选用新学习的关键词，也不要把要求写得像考试说明。语气、句式要自然，可以多样。
7. 成品要简明，像小黑猫轻声发来的一个练笔邀约，不要超过140个目标语言字符为宜。
8. 只生成练笔情境本身，不要添加标题、编号、解释或中文。
`,
    })

    return {
        prompt: object.prompt.trim(),
        keywords: selectedKeywords,
    }
}

function reviewConversation(value: GeneratedConversation | null): ReviewConversation | null {
    return value
        ? {
              prompt: value.prompt,
              keywords: value.keywords,
              submission: null,
              status: 'idle',
              feedback: null,
              reply: null,
              submittedAt: null,
              evaluatedAt: null,
          }
        : null
}

export const { POST } = serve<ReviewWorkflowPayload>(
    async (context) => {
        const { date, lang, userId, progressKey, generationId, timeZone } = context.requestPayload
        const reviewLang = lang as Lang
        const reviewCopy = getReviewLanguageCopy(reviewLang)
        // Payloads queued before explanation languages existed carry no gloss.
        const explanation = supportedGloss(reviewLang, context.requestPayload.gloss ?? 'zh-Hans')
        const exercise = reviewExerciseKind(reviewLang, explanation)

        const { words, translationQuotaExceeded, selectedNativeWords } = await context.run(
            'get-words-and-check-quotas',
            async () => {
                const allWords = timeZone
                    ? await getWordsSavedBetween({ userId, ...reviewDayRange(date, timeZone) })
                    : await (() => {
                          const daysDiff = Math.floor((Date.now() - new Date(date).getTime()) / (1000 * 60 * 60 * 24))
                          return getWordsWithin({ fromDayAgo: daysDiff, toDayAgo: daysDiff - 1, userId })
                      })()

                const words = allWords.filter((word) => word.lang === reviewLang)

                if (words.length === 0) {
                    throw new Error('No words found for the specified date')
                }

                const translationQuotaExceeded = await incrCommentaryQuota(
                    ACTION_QUOTA_COST.wordAnnotation,
                    userId,
                    true,
                )

                if (translationQuotaExceeded) {
                    throw new Error('Daily quota exceeded')
                }

                return {
                    words,
                    translationQuotaExceeded,
                    selectedNativeWords: generationId ? [...words].sort(() => 0.5 - Math.random()).slice(0, 5) : [],
                }
            },
        )

        if (generationId) {
            const [writing] = await Promise.all([
                context.run('generate-native-conversation', () => generateConversation(words, reviewCopy)),
                ...selectedNativeWords.map((word) =>
                    context.run(`generate-native-translation-${word.id}`, async () => {
                        const progress = await redis.get<{
                            generationId?: string
                            published?: Record<string, boolean>
                        }>(progressKey)
                        if (progress?.generationId !== generationId || progress.published?.[word.id]) return
                        const [original, lemma, definition] = parseCommentParams(word.word)
                        const keyword = original || lemma
                        if (!keyword) throw new Error('Review word has no keyword')
                        const { object } = await generateObject({
                            ...reviewAI,
                            schema: nativeTranslationSchema,
                            maxOutputTokens: 300,
                            instructions:
                                exercise === 'rewrite'
                                    ? 'Create one rewrite exercise for a learner of English. In prompt, write a natural, plain English sentence that carries the meaning of the given word without using it or any form of it; phrase it so that using the word means restructuring the sentence, not swapping in one synonym. In answer, rewrite that sentence naturally so that it uses the word or an inflected form of it.'
                                    : `Create one translation exercise. Write a natural ${REVIEW_EXPLANATION_NAMES[explanation]} sentence and its correct ${reviewCopy.targetLanguageName} translation. Include the given word or its inflected form in the translation.`,
                            prompt: JSON.stringify({ keyword, meaning: definition || lemma }),
                        })
                        await publishReviewTranslation(progressKey, generationId, word.id, {
                            ...object,
                            keyword,
                            ...(exercise === 'rewrite' && { kind: 'rewrite' as const }),
                        })
                    }),
                ),
            ])

            await context.run('save-native-flashback', async () => {
                const progress = await redis.get<{
                    generationId?: string
                    translations: ReviewGenerationProgress['translations']
                }>(progressKey)
                if (progress?.generationId !== generationId) return
                const existing = await getFlashback({ userId, date, lang })
                const content = existing ?? {
                    translations: progress.translations ?? [],
                    conversation: reviewConversation(writing),
                }

                // The published order is the same order used by submission indexes.
                if (!existing) await createFlashback({ userId, date, lang, ...content })
                const { translations, conversation } = content
                await replaceNativeReviewProgress(progressKey, generationId, {
                    stage: 'complete',
                    translations,
                    conversation,
                })
            })
            return
        }

        const progress: ReviewGenerationProgress = {
            stage: 'translations',
            translations: null,
            conversation: null,
        }

        let translationsReady = false
        let conversationReady = false

        const getStage = (): ReviewGenerationProgress['stage'] => {
            if (translationsReady && conversationReady) return 'complete'
            if (translationsReady) return 'conversation'
            return 'translations'
        }

        const updateProgress = async (patch: Partial<Omit<ReviewGenerationProgress, 'stage'>>) => {
            Object.assign(progress, patch)
            progress.stage = getStage()
            await redis.set(progressKey, progress)
        }

        // Write initial progress so the frontend shows loading UI immediately
        await context.run('init-progress', async () => {
            await redis.set(progressKey, progress)
        })

        // Generate the visible review items in parallel.
        const translationsPromise = context.run('generate-translations', async () => {
            if (translationQuotaExceeded) {
                console.log('Translation quota exceeded, skipping translations')
                return []
            }

            const selectedWords = [...words].sort(() => 0.5 - Math.random()).slice(0, Math.min(5, words.length))

            const { text } = await generateText({
                instructions: `Create translation exercises for learners of ${reviewCopy.targetLanguageName}. Return ONLY a JSON array, no markdown, no explanation.

For each vocabulary word:
1. Create a natural Chinese sentence that conveys the word's meaning clearly.
2. Provide the correct ${reviewCopy.targetLanguageName} translation of that sentence.
3. Ensure the ${reviewCopy.targetLanguageName} translation naturally includes the keyword or a grammatically correct inflected form of it.
4. Identify the key word being tested.

Format: [{"prompt": "...", "answer": "...", "keyword": "..."}]`,
                prompt: `Create ${selectedWords.length} translation exercises for these ${reviewCopy.targetLanguageName} vocabulary words:
${selectedWords
    .map((w, i) => {
        const parts = w.word.replace(/\{\{|\}\}/g, '').split('||')
        return `${i + 1}. ${parts[0]} - ${parts[2] || parts[1]}`
    })
    .join('\n')}`,
                maxOutputTokens: 2000,
                ...reviewAI,
            })

            try {
                const match = text.match(/\[[\s\S]*\]/)
                if (match) {
                    return JSON.parse(match[0])
                }
                return []
            } catch (error) {
                console.error('Error parsing translations:', error)
                return []
            }
        })

        const conversationPromise = context.run('generate-conversation', () => generateConversation(words, reviewCopy))

        const pending = new Map<string, Promise<PendingReviewResult>>([
            [
                'translations',
                translationsPromise.then((translations) => ({
                    kind: 'translations' as const,
                    value: translations,
                })),
            ],
            [
                'conversation',
                conversationPromise.then((generatedConversation) => ({
                    kind: 'conversation' as const,
                    value: generatedConversation,
                })),
            ],
        ])

        let translations: Array<{ prompt: string; answer: string; keyword: string }> = []
        let conversation: ReviewConversation | null = null

        while (pending.size > 0) {
            const settled = await Promise.race(pending.values())
            pending.delete(settled.kind)

            if (settled.kind === 'translations') {
                translations = settled.value

                // Reveal translations one by one through Redis so they appear
                // incrementally on the frontend instead of all at once.
                for (let i = 0; i < translations.length; i++) {
                    const partial = translations.slice(0, i + 1)
                    await context.run(`reveal-translation-${i}`, async () => {
                        const data = (await redis.get(progressKey)) as any
                        data.translations = partial
                        await redis.set(progressKey, data)
                    })
                }

                translationsReady = true

                await context.run('update-progress-translations', async () => {
                    await updateProgress({ translations })
                })
                continue
            }

            conversation = reviewConversation(settled.value)
            conversationReady = true

            await context.run('update-progress-conversation', async () => {
                await updateProgress({ conversation })
            })
        }

        // Save the final result once all items are ready.
        await context.run('save-flashback', async () => {
            await redis.set(progressKey, {
                stage: 'complete',
                translations,
                conversation,
            })

            await createFlashback({
                userId,
                date,
                lang,
                translations,
                conversation,
            })
        })
    },
    {
        failureFunction: async ({ context }) => {
            const { progressKey, generationId } = context.requestPayload
            if (generationId) await replaceNativeReviewProgress(progressKey, generationId, null)
        },
    },
)
