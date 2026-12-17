import 'server-only'
import type { Lang } from '@repo/env/config'
import { supabase } from '@repo/supabase'
import type { GlossLanguage } from '@repo/schema/mobile'
import { supportedGloss } from '@/lib/prompt'
import { isReaderLevelLang, readerLevelPrompt } from '@/server/ai/reader-level'

/**
 * The reader's measured level for annotation prompts, or '' when they have not taken the check
 * in this language. A failed lookup also yields '': annotations then use the default level
 * rather than failing the import.
 */
export async function getReaderLevelPrompt(
    userId: string,
    lang: Lang,
    signal?: AbortSignal,
    gloss: GlossLanguage = 'zh-Hans',
): Promise<string> {
    if (!isReaderLevelLang(lang)) return ''
    let query = supabase
        .from('vocabulary_levels')
        .select('vocabulary_size,adjustment')
        .eq('user_id', userId)
        .eq('lang', lang)
    if (signal) query = query.abortSignal(signal)
    const { data, error } = await query.maybeSingle()
    if (error || !data) return ''
    return readerLevelPrompt(lang, data.vocabulary_size, data.adjustment, supportedGloss(lang, gloss))
}
