import { createClient, type RealtimeChannel, type SupabaseClient } from '@supabase/supabase-js'
import type { Ask, Booking, Busy, Deposit, Lang, Person, Problem, Repo, Service, Shop, Status } from './types'
import { Refused } from './types'

const POLL = 30_000
const PAGE = 1000

/** A booking as Postgres sends it. */
interface Row {
  id: string; service_id: string | null; person_id: string; starts_at: string; ends_at: string
  status: Status; deposit_state: Deposit; price: number; deposit_amount: number; hand_back_hours: number
  hold_until: string | null; name: string; phone: string; lang: Lang; made_at: string
}

const toBooking = (r: Row): Booking => ({
  id: r.id, serviceId: r.service_id, personId: r.person_id, start: Date.parse(r.starts_at), end: Date.parse(r.ends_at),
  status: r.status, deposit: r.deposit_state, price: r.price, depositAmount: r.deposit_amount, handBackHours: r.hand_back_hours,
  holdUntil: r.hold_until === null ? null : Date.parse(r.hold_until), name: r.name, phone: r.phone, lang: r.lang, madeAt: Date.parse(r.made_at),
})
const iso = (at: number) => new Date(at).toISOString()

// A Record, so the compiler complains when types.ts gains a code that isn't here.
const codes: Record<Problem, true> = {
  taken: true, too_soon: true, closed: true, hold_over: true, too_late: true, too_many: true,
  no_name: true, not_allowed: true, changed: true, bad_amount: true, offline: true,
}

/** The database refuses with a code. Anything else is a bug or a bad setup, and stays an ordinary error. */
function problem(error: { message: string; code?: string }, status = 0): Error {
  if (Object.hasOwn(codes, error.message)) return new Refused(error.message as Problem)
  if (status === 0 || status >= 500) return new Refused('offline')
  // No right to run the function, or a session that is no longer good.
  if (error.code === '42501' || status === 401 || status === 403) return new Refused('not_allowed')
  return new Error(error.message)
}

export function supabaseRepo(url: string, key: string, slug: string): Repo {
  // Two sessions side by side, so the owner can try booking as a customer without being signed out of the desk.
  const open = (who: string): SupabaseClient =>
    createClient(url, key, { auth: { storageKey: `holdwell-${slug}-${who}`, detectSessionInUrl: false } })
  const customer = open('customer')
  const desk = open('desk')

  async function call<T>(client: SupabaseClient, fn: string, args: object): Promise<T> {
    const { data, error, status } = await client.rpc(fn, args)
    if (error) throw problem(error, status)
    return data as T
  }

  async function session(client: SupabaseClient) {
    const { data, error } = await client.auth.getSession()
    if (error) throw problem(error, error.status)
    return data.session
  }

  /** One sign in even when two taps ask for it together, or the second would lose the first one's keys. */
  let signingIn: Promise<void> | null = null
  const beSomeone = () => (signingIn ??= (async () => {
    if (await session(customer)) return
    const { error } = await customer.auth.signInAnonymously()
    if (error) throw problem(error, error.status)
  })().finally(() => { signingIn = null }))

  const listeners = new Set<() => void>()
  let telling: ReturnType<typeof setTimeout> | undefined
  /** Several changes at once are told once. */
  const tell = () => { telling ??= setTimeout(() => { telling = undefined; listeners.forEach((f) => f()) }, 50) }

  /** Tells the screens either way: being refused also means the board isn't what they thought. */
  const change = <T>(client: SupabaseClient, fn: string, args: object) => call<T>(client, fn, args).finally(tell)

  const shop = async () => {
    const page = await call<{ shop: Shop; services: Service[]; people: Person[] } | null>(customer, 'shop_page', { p_slug: slug })
    if (!page) throw new Error(`There is no shop called "${slug}"`)
    return page
  }
  let shopId: string | undefined
  const theShop = async () => (shopId ??= (await shop()).shop.id)

  const signedIn = async () => {
    const now = await session(desk)
    return !!now && !now.user.is_anonymous && call<boolean>(desk, 'is_owner', { p_slug: slug })
  }

  /** A new name each time: one still closing would be handed back, and can't be listened to again. */
  let channels = 0
  /** Listens on whichever sessions exist. The policies decide what each one hears. */
  function listen(client: SupabaseClient) {
    let channel: RealtimeChannel | null = null
    let user: string | undefined
    const { data } = client.auth.onAuthStateChange((_, now) => {
      if (now?.user.id === user) return
      user = now?.user.id
      // Later, because the auth client is still holding its lock in here.
      setTimeout(() => {
        if (channel) void client.removeChannel(channel)
        channel = user && !stopped ? client.channel(`bookings-${++channels}`)
          .on('postgres_changes', { event: '*', schema: 'public', table: 'bookings' }, tell).subscribe() : null
      })
    })
    let stopped = false
    return () => {
      stopped = true
      data.subscription.unsubscribe()
      if (channel) void client.removeChannel(channel)
    }
  }

  /** Nobody is told about a stranger's booking, so the times on offer also need asking for now and then. */
  function start() {
    const look = () => { if (document.visibilityState === 'visible') tell() }
    const stops = [customer, desk].map(listen)
    const poll = setInterval(look, POLL)
    window.addEventListener('focus', look)
    document.addEventListener('visibilitychange', look)
    return () => {
      stops.forEach((stop) => stop())
      clearInterval(poll)
      window.removeEventListener('focus', look)
      document.removeEventListener('visibilitychange', look)
    }
  }
  let stop: (() => void) | null = null

  return {
    shop,

    async busy(from, to) {
      const rows = await call<Pick<Row, 'person_id' | 'starts_at' | 'ends_at'>[]>(customer, 'busy_times', { p_slug: slug, p_from: iso(from), p_to: iso(to) })
      return rows.map((r): Busy => ({ personId: r.person_id, start: Date.parse(r.starts_at), end: Date.parse(r.ends_at) }))
    },
    async hold(ask: Ask) {
      await beSomeone()
      return toBooking(await change<Row>(customer, 'hold_time', {
        p_slug: slug, p_service: ask.serviceId, p_person: ask.personId, p_start: iso(ask.start), p_lang: ask.lang, p_request_id: ask.requestId,
      }))
    },
    confirm: async (id, name, phone) => toBooking(await change<Row>(customer, 'confirm_key', { p_id: id, p_name: name, p_phone: phone })),
    letGo: (id) => change<void>(customer, 'let_go', { p_id: id }),
    handBack: async (id) => toBooking(await change<Row>(customer, 'hand_back', { p_id: id })),
    async mine() {
      // Someone without a session has no keys, and shouldn't become a user just by looking.
      if (!(await session(customer))) return []
      return (await call<Row[]>(customer, 'my_keys', { p_slug: slug })).map(toBooking)
    },

    signedIn,
    async signIn(email, password) {
      const { error } = await desk.auth.signInWithPassword({ email, password })
      if (error) throw error.code === 'invalid_credentials' ? new Refused('not_allowed') : problem(error, error.status)
      if (!(await signedIn())) {
        await desk.auth.signOut({ scope: 'local' })
        throw new Refused('not_allowed')
      }
      tell()
    },
    async bookings(from, to) {
      const id = await theShop()
      const rows: Row[] = []
      // Supabase sends at most a page at a time, and says nothing about the rest.
      for (let more = true; more;) {
        const { data, error, status } = await desk.from('bookings').select('*')
          .eq('shop_id', id).neq('status', 'expired').lt('starts_at', iso(to)).gt('ends_at', iso(from))
          .order('starts_at').order('id').range(rows.length, rows.length + PAGE - 1)
        if (error) throw problem(error, status)
        rows.push(...(data as Row[]))
        more = data.length === PAGE
      }
      const now = Date.now()
      return rows.map(toBooking).filter((b) => b.status !== 'held' || b.holdUntil! > now)
    },
    bookByPhone: async (ask, name, phone) => toBooking(await change<Row>(desk, 'book_by_phone', {
      p_service: ask.serviceId, p_person: ask.personId, p_start: iso(ask.start), p_lang: ask.lang, p_request_id: ask.requestId, p_name: name, p_phone: phone,
    })),
    block: async (personId, start, end) => { await change(desk, 'block_time', { p_person: personId, p_from: iso(start), p_to: iso(end) }) },
    unblock: (id) => change<void>(desk, 'unblock', { p_id: id }),
    mark: async (id, as) => { await change(desk, 'mark_booking', { p_id: id, p_as: as }) },
    cancel: async (id) => { await change(desk, 'cancel_booking', { p_id: id }) },
    saveService: (s) => change<void>(desk, 'save_service', { p_id: s.id, p_minutes: s.minutes, p_price: s.price, p_deposit: s.deposit, p_version: s.version }),
    saveRule: async (handBackHours, version) =>
      change<void>(desk, 'save_rule', { p_shop: await theShop(), p_hours: handBackHours, p_version: version }),

    watch(changed) {
      listeners.add(changed)
      stop ??= start()
      return () => {
        listeners.delete(changed)
        if (!listeners.size) { stop?.(); stop = null }
      }
    },
  }
}
