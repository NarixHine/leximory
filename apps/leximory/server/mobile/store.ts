import { checkedResponse } from './http'
import 'server-only'
import { supabase } from '@repo/supabase'
import { z } from 'zod'
import { getTextAnnotationProgress } from '@/server/db/text'
import { libraryRowSchema, textRowSchema, PAGE_SIZE, type CatalogStore } from './catalog'
import { createTextPageReader } from './text-page-store'
import { createLibraryPreferenceStore } from './library-preference-store'

export const libraryPreferences = createLibraryPreferenceStore(supabase)

export const catalogStore: CatalogStore = {
    async library(id, signal) {
        const { data } = await supabase
            .from('libraries')
            .select('id,name,lang,owner,access,starred_by,shadow')
            .eq('id', id)
            .abortSignal(signal)
            .maybeSingle()
            .throwOnError()
        return data ? checkedResponse(libraryRowSchema, data) : null
    },
    async text(id, signal) {
        const { data } = await supabase
            .from('texts')
            .select('*')
            .eq('id', id)
            .abortSignal(signal)
            .maybeSingle()
            .throwOnError()
        return data ? checkedResponse(textRowSchema, data) : null
    },
    async libraries(subject, after, signal) {
        // Auth provider IDs are interpolated only after UUID validation.
        const userId = checkedResponse(z.uuid(), subject.userId)
        let query = supabase
            .from('libraries')
            .select('id,name,lang,owner,access,starred_by,shadow')
            .or(`owner.eq.${userId},and(access.eq.1,starred_by.cs.{${userId}})`)
            .order('id')
            .limit(PAGE_SIZE + 1)
            .abortSignal(signal)
        if (after) query = query.gt('id', after)
        const { data } = await query.throwOnError()
        return checkedResponse(z.array(libraryRowSchema), data)
    },
    texts: createTextPageReader(supabase),
    async archived(subject, signal) {
        return libraryPreferences.archived(subject.userId, signal)
    },
    async progress(id) {
        return getTextAnnotationProgress({ id })
    },
    async audio(id, signal) {
        signal.throwIfAborted()
        const { data, error } = await supabase.storage.from('user-files').createSignedUrl(`audio/${id}.mp3`, 3600)
        signal.throwIfAborted()
        if (error) return null
        return data?.signedUrl ?? null
    },
}
