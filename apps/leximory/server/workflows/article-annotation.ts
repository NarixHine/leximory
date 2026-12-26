import 'server-only'
import type { WorkflowContext } from '@upstash/workflow'
import type { z } from 'zod'
import { generateText } from 'ai'
import { isUserActive } from '@repo/supabase/user'
import { fixDumbPunctuation } from '@repo/utils'
import { revalidateTag } from 'next/cache'
import { getLanguageStrategy } from '@/lib/languages'
import getLanguageServerStrategy from '@/lib/languages/strategies.server'
import { FRENCH_ETYMOLOGY_GUIDE } from '@/lib/prompt/fr-word.prompt'
import { supportedGloss } from '@/lib/prompt'
import { articleAnnotationPrompt } from '../ai/annotate'
import { getReaderLevelPrompt } from '../db/vocabulary-level'
import { emojiPrompt } from '../ai/text-metadata'
import {
    annotateArticleSource,
    chunkText,
    extractGlossary,
    splitArticleSource,
    topicsPrompt,
    titlePrompt,
} from '../articles/annotation'
import {
    annotateWebpageBatch,
    applyWebpageEdits,
    cleanWebpage,
    webpageAnnotationBatches,
} from '../articles/webpage-annotation'
import { getLibIdAndLangOfText, setTextAnnotationProgress, updateText } from '../db/text'
import { mobileMiniAI, mobileNanoAI } from '../mobile/ai-config'
import { notifyArticleImported } from './notify'
import type { articleImportEventSchema } from './contracts'

export async function annotateArticle(context: WorkflowContext<z.infer<typeof articleImportEventSchema>>) {
    const { article, textId, userId, onlyComments, generateTitle, source } = context.requestPayload
    const preserveSource = source === 'ios' && !onlyComments
    const library = await context.run('prepare-annotation', async () => {
        if (!(await isUserActive(userId))) return null
        await setTextAnnotationProgress({ id: textId, progress: 'annotating' })
        const library = await getLibIdAndLangOfText({ id: textId })
        return { ...library, webpage: preserveSource }
    })
    if (!library) return
    const { libId, lang } = library
    // Payloads queued before explanation languages existed carry no gloss.
    const gloss = supportedGloss(lang, context.requestPayload.gloss ?? 'zh-Hans')
    // Workflow replays must follow the step names and results recorded before this deployment.
    const webpage = library.webpage === true
    const prose = webpage
        ? await context.run('clean-webpage', async () => {
              if (!(await isUserActive(userId))) return article
              return cleanWebpage(article, async (request) => {
                  const result = await generateText({ ...request, ...mobileNanoAI, maxOutputTokens: 4000 })
                  return result.finishReason === 'stop' ? result.text : ''
              })
          })
        : article
    const maxChunkSize = getLanguageStrategy(lang).maxChunkSize
    const legacyChunks = webpage
        ? []
        : preserveSource
          ? splitArticleSource(article, maxChunkSize)
          : chunkText(article, maxChunkSize)
    // Build AI configs inside their steps: model objects and credentials are never step output.
    const [topics, emoji, title, content] = await Promise.all([
        context.run('topics', async () => (await generateText({ ...topicsPrompt(prose), ...mobileNanoAI })).text),
        context.run('emoji', async () => (await generateText({ ...emojiPrompt(prose), ...mobileNanoAI })).text),
        context.run('title', async () =>
            generateTitle ? (await generateText({ ...titlePrompt(prose), ...mobileNanoAI })).text : null,
        ),
        webpage
            ? Promise.all(
                  webpageAnnotationBatches(prose, maxChunkSize).map((batch, index) =>
                      context.run(`webpage-annotation-${index}`, async () => {
                          if (!(await isUserActive(userId))) return []
                          const [accent, readerLevel] = await Promise.all([
                              getLanguageServerStrategy(lang).getAccentPrompt(userId, gloss),
                              getReaderLevelPrompt(userId, lang, undefined, gloss),
                          ])
                          const generate = async (request: { system: string; prompt: string }) => {
                              const result = await generateText({ ...request, ...mobileMiniAI, maxOutputTokens: 12000 })
                              return result.finishReason === 'stop' || result.finishReason === 'length'
                                  ? result.text
                                  : ''
                          }
                          return gloss === 'zh-Hans'
                              ? annotateWebpageBatch(
                                    batch,
                                    lang,
                                    [accent, readerLevel].filter(Boolean).join('\n'),
                                    generate,
                                )
                              : annotateWebpageBatch(batch, lang, accent, generate, { gloss, readerLevel })
                      }),
                  ),
              ).then((batches) => applyWebpageEdits(prose, batches.flat()))
            : Promise.all(
                  legacyChunks.map((chunk, index) =>
                      context.run(`annotation-${index}`, async () => {
                          if (!(await isUserActive(userId))) return ''
                          const config = await articleAnnotationPrompt(
                              lang,
                              chunk,
                              onlyComments,
                              userId,
                              !preserveSource,
                              gloss,
                          )
                          const instructions =
                              source === 'ios' && lang === 'fr' && gloss === 'zh-Hans'
                                  ? `${config.instructions}\n${FRENCH_ETYMOLOGY_GUIDE}`
                                  : config.instructions
                          const result = await generateText({ ...config, ...mobileMiniAI, instructions })
                          return preserveSource && result.finishReason !== 'stop' && result.finishReason !== 'length'
                              ? ''
                              : result.text
                      }),
                  ),
              ).then((annotations) => {
                  if (preserveSource)
                      return legacyChunks
                          .map((chunk, index) => annotateArticleSource(chunk, annotations[index] ?? ''))
                          .join('')
                  if (source === 'ios' && lang === 'fr' && onlyComments)
                      return annotations.map(extractGlossary).filter(Boolean).join('\n\n') || article
                  return fixDumbPunctuation(annotations.join('\n\n'))
              }),
    ])
    await context.run('save-article', async () => {
        if (!(await isUserActive(userId))) return
        await setTextAnnotationProgress({ id: textId, progress: 'saving' })
        await updateText({
            id: textId,
            content,
            topics: (topics ?? '').split('||'),
            emoji: emoji?.trim() || undefined,
            title: title?.trim().replace(/^["'“”‘’《》]+|["'“”‘’《》]+$/g, '') || undefined,
        })
        revalidateTag(`texts:${libId}`, 'max')
    })
    await context.run('complete-annotation', async () => {
        if (await isUserActive(userId)) await setTextAnnotationProgress({ id: textId, progress: 'completed' })
    })
    await context.run('notify-imported', () => notifyArticleImported(userId, `/library/${libId}/${textId}`))
}
