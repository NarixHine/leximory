import { serve } from '@upstash/workflow/nextjs'
import { generateObject, generateText } from 'ai'
import { getWordsWithin } from '@repo/supabase/word'
import { z } from '@repo/schema'
import { getLanguageStrategy } from '@/lib/languages/strategies'
import { parseCommentParams } from '@/lib/comment'
import { miniAI, nanoAI } from '@/server/ai/config'
import getLanguageServerStrategy from '@/lib/languages/strategies.server'
import { Lang } from '@repo/env/config'
import incrCommentaryQuota from '@repo/user/quota'
import { ACTION_QUOTA_COST } from '@repo/env/config'
import { articleAnnotationPrompt } from '@/server/ai/annotate'
import { fixDumbPunctuation } from '@repo/utils'
import { redis } from '@repo/kv/redis'
import { createFlashback, getFlashback, saveFlashbackStory } from '@/server/db/flashback'
import { getReviewLanguageCopy } from '@/lib/review-language'
import { LEXIMORY_WORLD_VIEW, type ReviewConversation } from '@/lib/review'

import {
    finishNativeReviewStory,
    publishNativeReviewExercises,
    publishReviewTranslation,
    replaceNativeReviewProgress,
} from '@/server/review/native-progress'

const nativeTranslationSchema = z.object({
    prompt: z.string().trim().min(1),
    answer: z.string().trim().min(1),
})

interface StoryWorkflowPayload {
    date: string
    lang: string
    userId: string
    storyStyle?: string
    progressKey: string
    generationId?: string
    exercisesFirst?: true
}

interface GeneratedConversation {
    prompt: string
    keywords: string[]
}

interface ReviewGenerationProgress {
    stage: 'story' | 'translations' | 'conversation' | 'complete'
    story: string | null
    translations: Array<{ prompt: string; answer: string; keyword: string }> | null
    conversation: ReviewConversation | null
}

type PendingReviewResult =
    | { kind: 'story'; value: string }
    | { kind: 'translations'; value: Array<{ prompt: string; answer: string; keyword: string }> }
    | { kind: 'conversation'; value: GeneratedConversation | null }

const buildStoryConfig = async (comments: string[], lang: Lang, userId: string, storyStyle?: string) => ({
    instructions: `
        你是一位专业的${getLanguageStrategy(lang).name}教师，擅长为语言学习者创作包含指定词汇的短篇故事，帮助他们记忆单词。
        
        规则：
        1. 必须使用所有给定的词汇
        2. 建议保持故事精悍短小，但故事性、可读性必须高且体裁、叙事、情节不落俗套（且尽可能使中国高中生感兴趣），语言生动且毫无LLM风写作痕迹
        3. 故事要有趣且符合逻辑，易读性高
        4. 可以对词汇根据语境进行屈折变化，但不要改变词性；可以把诸如someone之类的代词用him/her/it/them等词代替
        5. 故事全文使用关键词所属语言
        6. 所有给定词汇必须在文中以<must></must>包裹（如<must>word</must>）
        7. 直接输出故事文本，前后不要附带其他内容
        8. 故事必须按照以下风格与内容创作：${storyStyle || '无特定要求'}
        9. 请给故事起一个合适的标题，使用 markdown "##" 语法（如 ## 标题）
    `,
    prompt: `
        ${await getLanguageServerStrategy(lang).getAccentPrompt(userId)}
        请使用以下关键词创作一个短故事，全文使用${getLanguageStrategy(lang).name}。关键词在文中用<must></must>包裹来表示。
        关键词：
        ${comments.map((comment) => `${parseCommentParams(comment)[1]}（义项：${parseCommentParams(comment)[2]}）`).join('\n')}
    `,
    maxOutputTokens: 6000,
    ...miniAI,
})

/**
 * Extracts the first markdown h2 title from the text and returns both the
 * cleaned title and the story body with the title line removed.
 *
 * Robust against:
 * - Missing titles (falls back to "Untitled Story")
 * - Multi-line titles (only the title line is removed)
 * - Other markdown headers like ### (ignored)
 * - Titles appearing anywhere in the text (first match wins)
 */
const extractTitleAndStory = (text: string): { title: string; rawStory: string } => {
    const lines = text.split('\n')
    const titleIndex = lines.findIndex((line) => /^##[^#]/.test(line.trim()))

    if (titleIndex === -1) {
        return { title: 'Untitled Story', rawStory: text.trim() }
    }

    const title = lines[titleIndex]
        .trim()
        .replace(/^##\s*/, '')
        .trim()
    const rawStory = [...lines.slice(0, titleIndex), ...lines.slice(titleIndex + 1)].join('\n').trim()

    return { title: title || 'Untitled Story', rawStory }
}

const chunkText = (text: string, maxLength: number): string[] => {
    if (!text) return []
    if (text.length <= maxLength) return [text]

    const chunks: string[] = []
    const paragraphs = text.split(/\n\s*\n/).filter((p) => p.trim())
    let currentChunk = ''

    for (const paragraph of paragraphs) {
        if (paragraph.length >= maxLength) {
            if (currentChunk) {
                chunks.push(currentChunk.trim())
                currentChunk = ''
            }

            const sentences = paragraph.match(/[^.!?]+[.!?]+/g) || [paragraph]

            let sentenceChunk = ''
            for (const sentence of sentences) {
                if (sentence.length >= maxLength) {
                    if (sentenceChunk) {
                        chunks.push(sentenceChunk.trim())
                        sentenceChunk = ''
                    }
                    for (let i = 0; i < sentence.length; i += maxLength) {
                        chunks.push(sentence.slice(i, Math.min(i + maxLength, sentence.length)).trim())
                    }
                } else if ((sentenceChunk + sentence).length >= maxLength) {
                    chunks.push(sentenceChunk.trim())
                    sentenceChunk = sentence
                } else {
                    sentenceChunk += sentence
                }
            }
            if (sentenceChunk) chunks.push(sentenceChunk.trim())
            continue
        }

        if ((currentChunk + paragraph).length >= maxLength) {
            chunks.push(currentChunk.trim())
            currentChunk = paragraph + '\n\n'
        } else {
            currentChunk += paragraph + '\n\n'
        }
    }

    if (currentChunk) {
        chunks.push(currentChunk.trim())
    }

    return chunks.filter((chunk) => chunk)
}

async function generateConversation(
    words: Awaited<ReturnType<typeof getWordsWithin>>,
    reviewCopy: ReturnType<typeof getReviewLanguageCopy>,
    model: typeof miniAI | typeof nanoAI = miniAI,
): Promise<GeneratedConversation> {
    const selectedWords = [...words].sort(() => 0.5 - Math.random()).slice(0, Math.min(8, words.length))
    const selectedKeywords = selectedWords
        .map((word) => {
            const parts = word.word.replace(/\{\{|\}\}/g, '').split('||')
            return parts[1] || parts[0]
        })
        .filter(Boolean)

    const { object } = await generateObject({
        ...model,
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

export const { POST } = serve<StoryWorkflowPayload>(async context => {
    const { date, lang, userId, storyStyle, progressKey, generationId, exercisesFirst } = context.requestPayload
    const reviewLang = lang as Lang
    const languageStrategy = getLanguageStrategy(reviewLang)
    const reviewCopy = getReviewLanguageCopy(reviewLang)

    // Step 1: Get words once
    const { comments, words, translationQuotaExceeded, selectedNativeWords } = await context.run(
        'get-words-and-check-quotas',
        async () => {
            const targetDate = new Date(date)
            const today = new Date()
            const daysDiff = Math.floor((today.getTime() - targetDate.getTime()) / (1000 * 60 * 60 * 24))

            const allWords = await getWordsWithin({
                fromDayAgo: daysDiff,
                toDayAgo: daysDiff - 1,
                userId,
            })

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
                comments: words.map((w) => w.word),
                words,
                translationQuotaExceeded,
                selectedNativeWords: generationId ? [...words].sort(() => 0.5 - Math.random()).slice(0, 5) : [],
            }
        },
    )

    if (generationId) {
        const generateRawStory = () =>
            context.run('generate-native-story', async () => {
                const config = await buildStoryConfig(comments, reviewLang, userId, storyStyle)
                const { text } = await generateText({ ...config, temperature: 1.2 })
                return extractTitleAndStory(text)
            })
        const generateWriting = () =>
            context.run('generate-native-conversation', () =>
                generateConversation(words, reviewCopy, exercisesFirst ? nanoAI : miniAI),
            )
        const generateTranslations = () =>
            selectedNativeWords.map((word) =>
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
                        ...nanoAI,
                        schema: nativeTranslationSchema,
                        maxOutputTokens: 300,
                        instructions: `Create one translation exercise. Write a natural Chinese sentence and its correct ${reviewCopy.targetLanguageName} translation. Include the given word or its inflected form in the translation.`,
                        prompt: JSON.stringify({ keyword, meaning: definition || lemma }),
                    })
                    await publishReviewTranslation(progressKey, generationId, word.id, { ...object, keyword })
                }),
            )

        // Keep the original step order for runs which started before exercises were saved separately.
        const [raw, writing] = exercisesFirst
            ? ([null, (await Promise.all([generateWriting(), ...generateTranslations()]))[0]] as const)
            : await Promise.all([generateRawStory(), generateWriting(), ...generateTranslations()])

        if (exercisesFirst) {
            const active = await context.run('save-native-exercises', async () => {
                const progress = await redis.get<{
                    generationId?: string
                    exercisesReady?: boolean
                    translations: ReviewGenerationProgress['translations']
                }>(progressKey)
                if (progress?.generationId !== generationId) return false
                if (progress.exercisesReady) return true
                const existing = await getFlashback({ userId, date, lang })
            const review = existing ?? {
                story: '',
                translations: progress.translations ?? [],
                conversation: reviewConversation(writing),
            }
            if (!existing) await createFlashback({ userId, date, lang, ...review })
            await publishNativeReviewExercises(progressKey, generationId, review)
            return true
            })
            if (!active) return
        }

        const { rawStory, title } = raw ?? (await generateRawStory())
        const annotated = await Promise.all(
            chunkText(rawStory, languageStrategy.maxChunkSize).map((chunk, index) =>
                context.run(`annotate-native-chunk-${index}`, async () => {
                    const config = await articleAnnotationPrompt(reviewLang, chunk, false, userId, true)
                    return (await generateText(config)).text
                }),
            ),
        )

        const annotatedStory = `## ${title}\n\n${fixDumbPunctuation(annotated.join('\n\n'))}`
        if (exercisesFirst) {
            await context.run('save-native-story', async () => {
                await saveFlashbackStory({ userId, date, lang, story: annotatedStory })
                await finishNativeReviewStory(progressKey, generationId, annotatedStory)
            })
            return
        }

        await context.run('save-native-flashback', async () => {
            const progress = await redis.get<{
                generationId?: string
                translations: ReviewGenerationProgress['translations']
            }>(progressKey)
            if (progress?.generationId !== generationId) return
            const existing = await getFlashback({ userId, date, lang })
            const content = existing ?? {
                story: annotatedStory,
                translations: progress.translations ?? [],
                conversation: reviewConversation(writing),
            }

            // The published order is the same order used by submission indexes.
            if (!existing) await createFlashback({ userId, date, lang, ...content })
            const { story, translations, conversation } = content
            await replaceNativeReviewProgress(progressKey, generationId, {
                stage: 'complete',
                story,
                translations,
                conversation,
            })
        })
        return
    }

    const progress: ReviewGenerationProgress = {
        stage: 'story',
        story: null,
        translations: null,
        conversation: null,
    }

    let storyReady = false
    let translationsReady = false
    let conversationReady = false

    const getStage = (): ReviewGenerationProgress['stage'] => {
        if (storyReady && translationsReady && conversationReady) return 'complete'
        if (storyReady && translationsReady) return 'conversation'
        if (storyReady) return 'translations'
        return 'story'
    }

    const updateProgress = async (patch: Partial<Omit<ReviewGenerationProgress, 'stage'>>) => {
        Object.assign(progress, patch)
        progress.stage = getStage()
        await redis.set(progressKey, progress)
    }

    // Write initial progress so the frontend shows loading UI immediately
    await context.run('init-progress', async () => {
        await redis.set(progressKey, {
            stage: 'story',
            story: null,
            translations: null,
            conversation: null,
        })
    })

    // Step 2: Generate the three visible review items in parallel.
    const storyPromise = (async () => {
        const { rawStory, title } = await context.run('generate-story', async () => {
            const config = await buildStoryConfig(comments, reviewLang, userId, storyStyle)
            const { text } = await generateText({ ...config, temperature: 1.2 }) // Higher temperature for more creative stories
            return extractTitleAndStory(text)
        })

        const annotationConfigs = await context.run('build-annotation-configs', async () => {
            const chunks = chunkText(rawStory, languageStrategy.maxChunkSize)
            return Promise.all(
                chunks.map((chunk) => articleAnnotationPrompt(reviewLang, chunk, false, userId, true)),
            )
        })

        const annotatedChunks = await Promise.all(
            annotationConfigs.map((config, index) =>
                context.run(`annotate-chunk-${index}`, async () => {
                    const { text } = await generateText(config)
                    return text
                }),
            ),
        )

        const annotatedStory = await context.run('combine-annotations', async () => {
            const content = annotatedChunks.join('\n\n')
            return fixDumbPunctuation(content)
        })

        return `## ${title}\n\n${annotatedStory}`
    })()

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
            ...miniAI,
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
        ['story', storyPromise.then((story) => ({ kind: 'story' as const, value: story }))],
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

    let fullStory = ''
    let translations: Array<{ prompt: string; answer: string; keyword: string }> = []
    let conversation: ReviewConversation | null = null

    while (pending.size > 0) {
        const settled = await Promise.race(pending.values())
        pending.delete(settled.kind)

        if (settled.kind === 'story') {
            fullStory = settled.value
            storyReady = true

            await context.run('update-progress-story', async () => {
                await updateProgress({ story: fullStory })
            })
            continue
        }

        if (settled.kind === 'translations') {
            translations = settled.value

            // Reveal translations one by one through Redis so they appear
            // incrementally on the frontend instead of all at once.
            for (let i = 0; i < translations.length; i++) {
                const partial = translations.slice(0, i + 1)
                await context.run(`reveal-translation-${i}`, async () => {
                    const data = (await redis.get(progressKey)) as any
                    data.translations = partial
                    if (storyReady) {
                        data.stage = getStage()
                    }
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

    // Step 3: Save final result once all items are ready.
    await context.run('save-flashback', async () => {
        await redis.set(progressKey, {
            stage: 'complete',
            story: fullStory,
            translations,
            conversation,
        })

        await createFlashback({
            userId,
            date,
            lang,
            story: fullStory,
            translations,
            conversation,
        })
    })
}, {
    failureFunction: async ({ context }) => {
        const { progressKey, generationId } = context.requestPayload
        if (generationId) await finishNativeReviewStory(progressKey, generationId, null)
    },
})
