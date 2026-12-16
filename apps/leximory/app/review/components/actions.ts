'use server'

import { getUserOrThrow } from '@repo/user'
import saveSubs, { delSubs } from '@/server/db/subs'
import { PushSubscription } from 'web-push'
import { getTimelineData } from '@/server/db/review'

export async function save({ subs, hour }: { subs: PushSubscription; hour: number }) {
    const { userId } = await getUserOrThrow()
    await saveSubs({ userId, subs, hour })
}

export async function remove() {
    const { userId } = await getUserOrThrow()
    await delSubs({ userId })
}

export async function loadMoreTimelineDays(cursor?: string) {
    const { userId } = await getUserOrThrow()
    return await getTimelineData(userId, cursor)
}
