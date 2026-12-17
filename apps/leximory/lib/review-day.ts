import momentTz from 'moment-timezone'
import { stdMoment } from '@repo/utils'

/**
 * Review days follow the reader's time zone when the client sends one (docs/native-ios/i18n-plan.md, 3.7).
 * Without it, days keep the server's own boundaries, so the web and older builds are unchanged.
 */
export const reviewMoment = (input?: momentTz.MomentInput, timeZone?: string) =>
    timeZone ? momentTz(input).tz(timeZone) : stdMoment(input)

/** The `YYYY-MM-DD` review day an instant belongs to. */
export const reviewDayKey = (instant: momentTz.MomentInput, timeZone?: string) =>
    reviewMoment(instant, timeZone).format('YYYY-MM-DD')

/** The instants bounding a review day in the reader's time zone, start inclusive and end exclusive. */
export function reviewDayRange(date: string, timeZone: string) {
    const start = momentTz.tz(date, 'YYYY-MM-DD', true, timeZone)
    if (!start.isValid()) throw new Error(`Invalid review date: ${date}`)
    return { start: start.toISOString(), end: start.clone().add(1, 'day').toISOString() }
}

/** Whether a review day is the reader's current day. */
export const isReviewToday = (date: string, timeZone?: string) => reviewDayKey(undefined, timeZone) === date
