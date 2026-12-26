import { test } from 'node:test'
import assert from 'node:assert/strict'
import { reviewDayKey, reviewDayRange } from '../lib/review-day'

test('review days split at local midnight in the reader’s time zone', () => {
    // 23:30 UTC on 1 March is already 2 March in Tokyo and Shanghai, still 1 March in London.
    const instant = '2026-03-01T23:30:00Z'
    assert.equal(reviewDayKey(instant, 'Asia/Tokyo'), '2026-03-02')
    assert.equal(reviewDayKey(instant, 'Asia/Shanghai'), '2026-03-02')
    assert.equal(reviewDayKey(instant, 'Europe/London'), '2026-03-01')
    // One minute before Tokyo midnight stays on the earlier day.
    assert.equal(reviewDayKey('2026-03-02T14:59:00Z', 'Asia/Tokyo'), '2026-03-02')
    assert.equal(reviewDayKey('2026-03-02T15:00:00Z', 'Asia/Tokyo'), '2026-03-03')
})

test('a review day covers exactly the words saved between its local midnights', () => {
    assert.deepEqual(reviewDayRange('2026-03-02', 'Asia/Tokyo'), {
        start: '2026-03-01T15:00:00.000Z',
        end: '2026-03-02T15:00:00.000Z',
    })
    assert.deepEqual(reviewDayRange('2026-03-02', 'Asia/Shanghai'), {
        start: '2026-03-01T16:00:00.000Z',
        end: '2026-03-02T16:00:00.000Z',
    })
    // London's spring-forward day is 23 hours long.
    assert.deepEqual(reviewDayRange('2026-03-29', 'Europe/London'), {
        start: '2026-03-29T00:00:00.000Z',
        end: '2026-03-29T23:00:00.000Z',
    })
    assert.throws(() => reviewDayRange('2026-02-30', 'Asia/Tokyo'))
})
