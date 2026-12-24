import { beforeEach, describe, expect, test, vi } from 'vitest'
import { dayOf, instant, minuteOf, stamp, weekday, addDays, MIN } from '../lib/time'
import { daysOf, firstDay, hooks, inTime } from './rules'
import { demoRepo as make } from './demo'
import { memoryShelf } from './shelf'

const demoRepo = () => make(memoryShelf())

vi.stubGlobal('BroadcastChannel', class { postMessage() {} })

const TZ = 'Africa/Cairo'
const NOW = instant('2027-01-12', 9 * 60, TZ)! // a Tuesday, an hour before opening
beforeEach(() => { vi.useFakeTimers({ now: NOW }) })

const at = (day: string, h: number) => instant(day, h * 60, TZ)!
const ask = (start: number, o = {}) => ({ serviceId: 'cut', personId: 'nadia', start, lang: 'en' as const, requestId: Math.random() + '', ...o })
const no = (p: Promise<unknown>, why: string) => expect(p).rejects.toMatchObject({ why })

describe('the clock is the shop\'s', () => {
  test('goes there and back', () => {
    expect(dayOf(NOW, TZ)).toBe('2027-01-12')
    expect(minuteOf(NOW, TZ)).toBe(540)
    expect(weekday('2027-01-12')).toBe(2)
    expect([600, 720, 780, 1050].map(stamp)).toEqual(['10:00', '12:00', '1:00', '5:30'])
  })
  test('skips the hour that never happens, and takes the first of one that happens twice', () => {
    expect(instant('2027-03-28', 90, 'Europe/London')).toBeNull()
    expect(instant('2027-10-31', 90, 'Europe/London')).toBe(Date.UTC(2027, 9, 31, 0, 30))
  })
})

describe('the days on show', () => {
  test('today and as many more as the shop opens ahead, down to today alone', async () => {
    const { shop } = await demoRepo().shop()
    expect(daysOf({ ...shop, daysAhead: 0 }, '2027-01-12')).toEqual(['2027-01-12'])
    expect(daysOf({ ...shop, daysAhead: 2 }, '2027-01-30')).toEqual(['2027-01-30', '2027-01-31', '2027-02-01'])
  })
  test('the desk opens on the next working day, and on today when nobody has hours', async () => {
    const { people } = await demoRepo().shop(), idle = people.map((p) => ({ ...p, hours: p.hours.map(() => []) }))
    expect(firstDay(people, '2027-01-12', 540)).toBe('2027-01-12') // Tuesday, before opening
    expect(firstDay(people, '2027-01-10', 1200)).toBe('2027-01-12') // Sunday night, and Monday is off
    expect(firstDay(idle, '2027-01-12', 540)).toBe('2027-01-12')
    expect(firstDay([], '2027-01-12', 540)).toBe('2027-01-12')
  })
})

describe('one key for each time', () => {
  test('a taken key leaves an empty hook, and only for that person', async () => {
    const r = demoRepo()
    const { shop, services, people } = await r.shop()
    const see = async () => hooks(shop, people, services[1], '2027-01-14', await r.busy(at('2027-01-14', 0), at('2027-01-15', 0)), Date.now())
    const key = (await see()).find((h) => h.free.includes('nadia'))!
    await r.hold(ask(key.at!))
    const after = (await see()).find((h) => h.at === key.at)!
    expect(after.free).toEqual(key.free.filter((p) => p !== 'nadia'))
  })
  test('two people reach for it and one gets it', async () => {
    const r = demoRepo()
    const start = at('2027-01-21', 17)
    const got = await Promise.allSettled([r.hold(ask(start)), r.hold(ask(start)), r.hold(ask(start - 30 * MIN))])
    expect(got.map((g) => g.status)).toEqual(['fulfilled', 'rejected', 'rejected'])
  })
  test('asking twice is asking once', async () => {
    const r = demoRepo()
    const a = ask(at('2027-01-21', 17), { requestId: 'same' })
    expect((await r.hold(a)).id).toBe((await r.hold(a)).id)
  })
  test('the time right after is still free', async () => {
    const r = demoRepo()
    await r.hold(ask(at('2027-01-21', 16)))
    await r.hold(ask(at('2027-01-21', 17)))
  })
  test('not in the past, not outside hours, not off the hooks, not by someone who does not do it', async () => {
    const r = demoRepo()
    await no(r.hold(ask(NOW - MIN)), 'too_soon')
    await no(r.hold(ask(at('2027-01-21', 17.5))), 'closed')
    await no(r.hold(ask(at('2027-01-21', 16) + 10 * MIN)), 'closed')
    await no(r.hold(ask(at('2027-01-21', 14), { personId: 'omar', serviceId: 'keratin' })), 'closed')
    await no(r.hold(ask(at(addDays('2027-01-12', 16), 12))), 'closed')
  })
})

describe('holding and paying', () => {
  test('a hold runs out and the key goes back', async () => {
    const r = demoRepo()
    const b = await r.hold(ask(at('2027-01-21', 17)))
    vi.setSystemTime(NOW + 10 * MIN)
    await no(r.confirm(b.id, 'Mariam', ''), 'hold_over')
    await r.hold(ask(at('2027-01-21', 17)))
  })
  test('three holds at once is the most', async () => {
    const r = demoRepo()
    for (const h of [15, 16, 17]) await r.hold(ask(at('2027-01-21', h)))
    await no(r.hold(ask(at('2027-01-23', 17))), 'too_many')
  })
  test('five keys to come is the most, and hanging one back makes room', async () => {
    const r = demoRepo(), keys = []
    for (const h of [15, 16, 17]) keys.push(await r.confirm((await r.hold(ask(at('2027-01-21', h)))).id, 'Mariam', ''))
    const { people, services, shop } = await r.shop(), day = '2027-01-23'
    const next = async () => { const h = hooks(shop, people, services[1]!, day, await r.busy(at(day, 0), at(day, 24)), Date.now()).find((h) => h.free.length)!; return ask(h.at!, { personId: h.free[0] }) }
    for (let i = 0; i < 2; i++) await r.confirm((await r.hold(await next())).id, 'Mariam', '')
    await no(r.hold(await next()), 'too_many')
    await r.handBack(keys[0]!.id)
    await r.hold(await next())
  })
  test('a name is needed, and the deposit is paid once', async () => {
    const r = demoRepo()
    const b = await r.hold(ask(at('2027-01-21', 17)))
    await no(r.confirm(b.id, '  ', ''), 'no_name')
    expect(await r.confirm(b.id, ' Mariam ', '')).toMatchObject({ status: 'booked', deposit: 'paid', name: 'Mariam' })
    expect(await r.confirm(b.id, 'Someone', '')).toMatchObject({ name: 'Mariam' })
  })
})

describe('handing it back', () => {
  test('to the minute', () => {
    const b = { start: NOW + 24 * 60 * MIN, handBackHours: 24 }
    expect(inTime(b, NOW)).toBe(true)
    expect(inTime(b, NOW + 1)).toBe(false)
  })
  test('in time returns the deposit, late keeps it, and the time is free either way', async () => {
    const r = demoRepo()
    for (const [day, h, back] of [['2027-01-21', 17, 'returned'], ['2027-01-14', 17, 'kept']] as const) {
      const start = at(day, h)
      const b = await r.hold(ask(start))
      await r.confirm(b.id, 'Mariam', '')
      if (back === 'kept') vi.setSystemTime(start - 60 * MIN)
      expect((await r.handBack(b.id)).deposit).toBe(back)
      expect((await r.busy(start, start + 1)).filter((x) => x.personId === 'nadia')).toEqual([])
    }
  })
  test('the rule is the one they agreed to, even if the shop changes it', async () => {
    const r = demoRepo()
    const b = await r.hold(ask(at('2027-01-21', 17)))
    await r.confirm(b.id, 'Mariam', '')
    await r.saveRule(24 * 30, 1)
    expect((await r.handBack(b.id)).deposit).toBe('returned')
  })
})

describe('the desk', () => {
  test('cancelling always returns the deposit; not coming keeps it', async () => {
    const r = demoRepo()
    const [b] = (await r.bookings(NOW, NOW + 86_400_000)).filter((x) => x.deposit === 'paid')
    await no(r.mark(b.id, 'missed'), 'too_soon')
    vi.setSystemTime(b.start + MIN)
    await no(r.cancel(b.id), 'too_late')
    await r.mark(b.id, 'missed')
    expect((await r.bookings(b.start, b.end)).find((x) => x.id === b.id)).toMatchObject({ status: 'missed', deposit: 'kept' })
  })
  test('two people saving the same price cannot lose one', async () => {
    const r = demoRepo()
    await r.saveService({ id: 'cut', minutes: 60, price: 70000, deposit: 20000, version: 1 })
    await no(r.saveService({ id: 'cut', minutes: 60, price: 60000, deposit: 0, version: 1 }), 'changed')
    await no(r.saveService({ id: 'cut', minutes: 60, price: 100, deposit: 200, version: 2 }), 'bad_amount')
  })
  test('the demo never books anyone twice', async () => {
    const r = demoRepo()
    for (let i = 0; i < 12; i++) await r.someoneElse()
    const all = (await r.bookings(0, NOW * 2)).filter((b) => b.status !== 'cancelled')
    for (const a of all) for (const b of all) if (a !== b && a.personId === b.personId) expect(a.start < b.end && b.start < a.end).toBe(false)
  })
})
