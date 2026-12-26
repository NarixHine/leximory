import 'server-only'
import type { supabase } from '@repo/supabase'
import { z } from 'zod'
import { PAGE_SIZE, textSummaryRowSchema, type CatalogStore, type TextCursor } from './catalog'
import { checkedResponse } from './http'

// Equal sort keys continue by ID; null manual positions precede numbered texts.
function textContinuation(cursor: TextCursor): string {
    const dateAfter =
        cursor.createdAt === null
            ? `and(created_at.is.null,id.gt.${cursor.id})`
            : `created_at.lt.${cursor.createdAt},created_at.is.null,and(created_at.eq.${cursor.createdAt},id.gt.${cursor.id})`
    const sameNo = cursor.no === null ? 'no.is.null' : `no.eq.${cursor.no}`
    return [cursor.no === null ? 'no.not.is.null' : `no.gt.${cursor.no}`, `and(${sameNo},or(${dateAfter}))`].join(',')
}

export function createTextPageReader(database: Pick<typeof supabase, 'from'>): CatalogStore['texts'] {
    return async (libraryId, after, signal) => {
        let query = database
            .from('texts')
            .select('id,lib,title,topics,emoji,has_ebook,created_at,no,bookmark_url')
            .eq('lib', libraryId)
            .order('no', { ascending: true, nullsFirst: true })
            .order('created_at', { ascending: false, nullsFirst: false })
            .order('id')
            .limit(PAGE_SIZE + 1)
            .abortSignal(signal)
        if (after) query = query.or(textContinuation(after))
        const { data } = await query.throwOnError()
        return checkedResponse(z.array(textSummaryRowSchema), data)
    }
}
