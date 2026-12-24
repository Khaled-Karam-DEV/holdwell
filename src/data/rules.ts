import { MIN, addDays, dayOf, instant, minuteOf, weekday } from '../lib/time'
import type { Booking, Busy, Person, Service, Shop } from './types'

/** One hook on the wall, and whose keys hang on it. */
export interface Hook { minute: number; at: number | null; free: string[] }

const crosses = (a: { start: number; end: number }, start: number, end: number) => a.start < end && start < a.end

export const holds = (b: Booking, now: number) =>
  b.status === 'booked' || b.status === 'came' || b.status === 'missed' || b.status === 'blocked' || (b.status === 'held' && b.holdUntil! > now)

/** Can this person start this service now? The database asks the same question again. */
export function fits(shop: Shop, person: Person, service: Service, start: number, busy: Busy[], now: number) {
  if (start <= now || !person.services.includes(service.id)) return false
  const day = dayOf(start, shop.timezone)
  if (day > addDays(dayOf(now, shop.timezone), shop.daysAhead)) return false
  const from = minuteOf(start, shop.timezone)
  const open = person.hours[weekday(day)].some(([a, b]) => from >= a && from + service.minutes <= b && (from - a) % shop.step === 0)
  return open && !busy.some((b) => b.personId === person.id && crosses(b, start, start + service.minutes * MIN))
}

/** Every hook of a day, from the first opening to the last closing. No hooks means closed. */
export function hooks(shop: Shop, people: Person[], service: Service, day: string, busy: Busy[], now: number): Hook[] {
  const open = people.flatMap((p) => p.hours[weekday(day)])
  if (!open.length) return []
  const list: Hook[] = []
  const [first, last] = [Math.min(...open.map((o) => o[0])), Math.max(...open.map((o) => o[1]))]
  for (let minute = first; minute < last; minute += shop.step) {
    const at = instant(day, minute, shop.timezone)
    list.push({ minute, at, free: at === null ? [] : people.filter((p) => fits(shop, p, service, at, busy, now)).map((p) => p.id) })
  }
  return list
}

/** Handing back this early returns the deposit. */
export const inTime = (b: Pick<Booking, 'start' | 'handBackHours'>, now: number) => b.start - now >= b.handBackHours * 60 * MIN
export const lastCall = (b: Pick<Booking, 'start' | 'handBackHours'>) => b.start - b.handBackHours * 60 * MIN
