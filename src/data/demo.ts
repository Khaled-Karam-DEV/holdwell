import { MIN, addDays, dayOf, instant, weekday } from '../lib/time'
import { fits, holds, inTime } from './rules'
import type { Ask, Booking, Person, Repo, Service, Shop } from './types'
import { browserShelf, type Shelf } from './shelf'
import { Refused } from './types'

const KEY = 'holdwell'
const shop: Shop = {
  id: 'naseem', slug: 'naseem', name: { en: 'Naseem', ar: 'نسيم' }, about: { en: 'Hair studio, Zamalek', ar: 'صالون شعر، الزمالك' },
  timezone: 'Africa/Cairo', handBackHours: 24, step: 30, holdMinutes: 10, daysAhead: 14, version: 1,
}
const service = (id: string, en: string, ar: string, minutes: number, price: number, deposit: number): Service =>
  ({ id, name: { en, ar }, minutes, price: price * 100, deposit: deposit * 100, version: 1 })
const services = [
  service('fringe', 'Fringe trim', 'قص غرة', 30, 200, 0),
  service('cut', 'Cut and blow-dry', 'قص وسشوار', 60, 650, 150),
  service('colour', 'Full colour', 'صبغة كاملة', 120, 1900, 500),
  service('keratin', 'Keratin', 'كيراتين', 150, 2400, 600),
]
const week = (from: number, to: number, off: number[]): Person['hours'] =>
  Array.from({ length: 7 }, (_, d) => (off.includes(d) ? [] : [[from * 60, to * 60]]))
const people: Person[] = [
  { id: 'nadia', name: { en: 'Nadia', ar: 'نادية' }, tone: 0, services: ['fringe', 'cut', 'colour', 'keratin'], hours: week(10, 18, [1]) },
  { id: 'omar', name: { en: 'Omar', ar: 'عمر' }, tone: 1, services: ['fringe', 'cut', 'colour'], hours: week(10, 18, [0, 1]) },
  { id: 'salma', name: { en: 'Salma', ar: 'سلمى' }, tone: 2, services: ['fringe', 'cut', 'colour', 'keratin'], hours: week(12, 18, [1]) },
]

// [person, service, half past ten = 10.5, name]
type Row = [string, string, number, string]
const plans: Row[][] = [
  [['nadia', 'cut', 10, 'Laila Samir'], ['nadia', 'colour', 12, 'Reem Khalil'], ['nadia', 'fringe', 16.5, 'Mona Wagdy'], ['omar', 'fringe', 10.5, 'Karim Adly'], ['omar', 'cut', 11.5, 'Tarek Zaki'], ['omar', 'colour', 15.5, 'Youssef Amin'], ['salma', 'keratin', 12, 'Hana Mostafa'], ['salma', 'cut', 16, 'Farah Nabil']],
  [['nadia', 'fringe', 10.5, 'Dina Fathy'], ['nadia', 'keratin', 11.5, 'Nour Ashraf'], ['nadia', 'cut', 16.5, 'Yara Sameh'], ['omar', 'cut', 10, 'Hady Morsi'], ['omar', 'fringe', 13.5, 'Ali Shawky'], ['omar', 'cut', 16, 'Seif Lotfy'], ['salma', 'cut', 13, 'Jana Hatem'], ['salma', 'colour', 15, 'Malak Refaat']],
  [['nadia', 'colour', 10, 'Salwa Anis'], ['nadia', 'cut', 14, 'Amira Fouad'], ['omar', 'colour', 11, 'Ziad Kamel'], ['omar', 'cut', 14.5, 'Adam Ragab'], ['salma', 'fringe', 12.5, 'Rana Gaber'], ['salma', 'cut', 15.5, 'Hoda Selim']],
  [['nadia', 'cut', 11, 'Passant Aly'], ['nadia', 'fringe', 15, 'Lina Sherif'], ['omar', 'cut', 12, 'Marwan Said'], ['salma', 'colour', 13.5, 'Engy Tawfik']],
]

export interface Book { services: Service[]; shop: Shop; bookings: Booking[]; mine: string[]; asked: Record<string, string>; n: number }

function seed(now: number): Book {
  const book: Book = { services, shop, bookings: [], mine: [], asked: {}, n: 1000 }
  const today = dayOf(now, shop.timezone)
  let open = 0
  for (let d = -5; d <= shop.daysAhead; d++) {
    const day = addDays(today, d)
    if (weekday(day) === 1) continue
    // Further out, fewer people have booked.
    const plan = plans[open++ % (d > 4 ? 2 : plans.length) + (d > 4 ? 2 : 0)].slice(0, d > 8 ? 3 : undefined)
    for (const [who, what, hour, name] of plan) {
      const person = people.find((p) => p.id === who)!
      const s = services.find((x) => x.id === what)!
      const start = instant(day, hour * 60, shop.timezone)
      if (start === null || !person.hours[weekday(day)].length) continue
      const end = start + s.minutes * MIN
      const missed = d < 0 && (d + hour * 2) % 9 === 0
      book.bookings.push({
        id: String(++book.n), serviceId: what, personId: who, start, end, name,
        phone: `010 0555 ${1000 + (book.n * 373) % 9000}`, lang: 'en', madeAt: Math.min(start, now) - (1 + (book.n % 5)) * 1440 * MIN,
        status: end < now ? (missed ? 'missed' : 'came') : 'booked',
        deposit: !s.deposit ? 'none' : missed ? 'kept' : 'paid',
        price: s.price, depositAmount: s.deposit, handBackHours: shop.handBackHours, holdUntil: null,
      })
    }
  }
  return book
}

/** The whole shop in this browser. Every tab shares it, so two windows really do compete for one key. */
export function demoRepo(shelf: Shelf<Book> = browserShelf(KEY)): Repo & { someoneElse(now?: number): Promise<Booking | null>; reset(): Promise<void> } {
  const wire = new BroadcastChannel(KEY)
  const listeners = new Set<() => void>()
  wire.onmessage = () => listeners.forEach((f) => f())

  // A demo left open for days would be all in the past, so it starts again.
  const current = (was: Book | undefined) => (was && was.bookings.some((x) => x.start > Date.now() + 5 * 1440 * MIN) ? was : seed(Date.now()))
  const read = () => shelf.swap((was) => { const b = current(was); return [b, b] })
  const tell = () => { wire.postMessage(0); listeners.forEach((l) => l()) }
  const change = async <T,>(f: (b: Book, now: number) => T): Promise<T> => {
    const out = await shelf.swap((was) => {
      const book = structuredClone(current(was))
      const now = Date.now()
      for (const b of book.bookings) if (b.status === 'held' && b.holdUntil! <= now) { b.status = 'expired'; b.holdUntil = null }
      const result = f(book, now)
      return [book, structuredClone(result)]
    })
    tell()
    return out
  }
  const find = (b: Book, id: string) => b.bookings.find((x) => x.id === id) ?? refuse('not_allowed')
  const refuse = (why: ConstructorParameters<typeof Refused>[0]): never => { throw new Refused(why) }

  const take = (b: Book, now: number, ask: Ask, as: Partial<Booking>): Booking => {
    const s = b.services.find((x) => x.id === ask.serviceId)!
    const p = people.find((x) => x.id === ask.personId)!
    const busy = b.bookings.filter((x) => holds(x, now))
    if (!fits(b.shop, p, s, ask.start, busy, now)) refuse(ask.start <= now ? 'too_soon' : fits(b.shop, p, s, ask.start, [], now) ? 'taken' : 'closed')
    const made: Booking = {
      id: String(++b.n), serviceId: s.id, personId: p.id, start: ask.start, end: ask.start + s.minutes * MIN, lang: ask.lang,
      status: 'held', deposit: s.deposit ? 'due' : 'none', price: s.price, depositAmount: s.deposit, handBackHours: b.shop.handBackHours,
      holdUntil: now + b.shop.holdMinutes * MIN, name: '', phone: '', madeAt: now, ...as,
    }
    b.bookings.push(made)
    return made
  }

  const repo: Repo = {
    async shop() { const b = await read(); return { shop: b.shop, services: b.services, people } },
    async busy(from, to) {
      return (await read()).bookings.filter((b) => holds(b, Date.now()) && b.start < to && from < b.end).map(({ personId, start, end }) => ({ personId, start, end }))
    },
    hold: (ask) => change((b, now) => {
      const before = b.asked[ask.requestId]
      if (before) return find(b, before)
      if (b.bookings.filter((x) => x.status === 'held' && b.mine.includes(x.id)).length >= 3) refuse('too_many')
      if (b.bookings.filter((x) => (x.status === 'held' || x.status === 'booked') && x.start > now && b.mine.includes(x.id)).length >= 5) refuse('too_many')
      const made = take(b, now, ask, {})
      b.mine.push(made.id)
      b.asked[ask.requestId] = made.id
      return made
    }),
    confirm: (id, name, phone) => change((b) => {
      const x = find(b, id)
      if (x.status === 'booked') return x
      if (x.status !== 'held') refuse('hold_over')
      if (!name.trim()) refuse('no_name')
      return Object.assign(x, { name: name.trim(), phone: phone.trim(), status: 'booked', holdUntil: null, deposit: x.depositAmount ? 'paid' : 'none' })
    }),
    letGo: (id) => change((b) => { const x = find(b, id); if (x.status === 'held') Object.assign(x, { status: 'expired', holdUntil: null }) }),
    handBack: (id) => change((b, now) => {
      const x = find(b, id)
      if (x.status === 'handed_back') return x
      if (x.status !== 'booked' || x.start <= now) refuse('too_late')
      return Object.assign(x, { status: 'handed_back', deposit: x.deposit === 'paid' ? (inTime(x, now) ? 'returned' : 'kept') : x.deposit })
    }),
    async mine() { const b = await read(); return b.bookings.filter((x) => b.mine.includes(x.id) && x.status !== 'expired').sort((x, y) => x.start - y.start) },

    signedIn: async () => true,
    signIn: async () => {},
    async bookings(from, to) {
      const now = Date.now()
      return (await read()).bookings.filter((b) => b.start < to && from < b.end && b.status !== 'expired' && (b.status !== 'held' || holds(b, now))).sort((x, y) => x.start - y.start)
    },
    bookByPhone: (ask, name, phone) => change((b, now) => {
      if (!name.trim()) refuse('no_name')
      return take(b, now, ask, { name: name.trim(), phone: phone.trim(), status: 'booked', deposit: 'none', depositAmount: 0, holdUntil: null })
    }),
    block: (personId, start, end) => change((b, now) => {
      if (b.bookings.some((x) => holds(x, now) && x.personId === personId && x.start < end && start < x.end)) refuse('taken')
      b.bookings.push({ id: String(++b.n), serviceId: null, personId, start, end, status: 'blocked', deposit: 'none', price: 0, depositAmount: 0, handBackHours: 0, holdUntil: null, name: '', phone: '', lang: 'en', madeAt: now })
    }),
    unblock: (id) => change((b) => { b.bookings = b.bookings.filter((x) => !(x.id === id && x.status === 'blocked')) }),
    mark: (id, as) => change((b, now) => {
      const x = find(b, id)
      if (x.start > now) refuse('too_soon')
      if (!['booked', 'came', 'missed'].includes(x.status)) refuse('not_allowed')
      Object.assign(x, { status: as, deposit: x.deposit === 'none' ? 'none' : as === 'missed' ? 'kept' : 'paid' })
    }),
    cancel: (id) => change((b, now) => {
      const x = find(b, id)
      if (x.start <= now) refuse('too_late')
      Object.assign(x, { status: 'cancelled', holdUntil: null, deposit: x.deposit === 'paid' ? 'returned' : x.deposit === 'due' ? 'none' : x.deposit })
    }),
    saveService: ({ id, minutes, price, deposit, version }) => change((b) => {
      if (deposit < 0 || deposit > price || minutes <= 0) refuse('bad_amount')
      b.services = b.services.map((s) => (s.id !== id ? s : s.version !== version ? refuse('changed') : { ...s, minutes, price, deposit, version: version + 1 }))
    }),
    saveRule: (handBackHours, version) => change((b) => {
      if (b.shop.version !== version) refuse('changed')
      b.shop = { ...b.shop, handBackHours, version: version + 1 }
    }),
    watch(f) { listeners.add(f); return () => listeners.delete(f) },
  }

  const strangers = ['Mariam Hassan', 'Tamer Nagy', 'Habiba Emad', 'Sherif Badr', 'Nadine Fikry', 'Omnia Galal']
  return {
    ...repo,
    /** For the demo: another customer takes a key, and pays a moment later. */
    async someoneElse() {
      return change((b, now) => {
        const s = b.services[1]
        const busy = b.bookings.filter((x) => holds(x, now))
        const from = dayOf(now, shop.timezone)
        for (let d = 0; d < 4; d++) {
          const open = people.flatMap((p) => Array.from({ length: 16 }, (_, i) => ({ p, at: instant(addDays(from, d), 600 + i * 30, shop.timezone) })))
            .filter(({ p, at }) => at !== null && fits(b.shop, p, s, at, busy, now))
          if (open.length < 4) continue
          const { p, at } = open[(b.n * 7) % open.length]
          return take(b, now, { serviceId: s.id, personId: p.id, start: at!, lang: 'en', requestId: '' }, { name: strangers[b.n % strangers.length], phone: '010 0555 0142', status: 'booked', deposit: 'paid', holdUntil: null })
        }
        return null
      })
    },
    async reset() { await shelf.swap(() => [seed(Date.now()), null]); tell() },
  }
}
