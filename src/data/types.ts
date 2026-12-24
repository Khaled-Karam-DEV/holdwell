export type Lang = 'en' | 'ar'
/** Anything a shop types can be in both languages. */
export type Words = Record<Lang, string>

export interface Shop {
  id: string
  slug: string
  name: Words
  about: Words
  timezone: string
  /** Hours before the start when a key can still go back with its deposit. */
  handBackHours: number
  /** Minutes between two hooks. */
  step: number
  /** How long a key is held while the deposit is paid. */
  holdMinutes: number
  daysAhead: number
  version: number
}

export interface Service {
  id: string
  name: Words
  minutes: number
  /** Money is whole piastres, never a fraction. */
  price: number
  deposit: number
  version: number
}

export interface Person {
  id: string
  name: Words
  /** Which of the fob colours is theirs. */
  tone: 0 | 1 | 2 | 3
  services: string[]
  /** Minutes from midnight, by weekday, Sunday first. Empty means a day off. */
  hours: [from: number, to: number][][]
}

export type Status = 'held' | 'booked' | 'came' | 'missed' | 'handed_back' | 'cancelled' | 'expired' | 'blocked'
export type Deposit = 'none' | 'due' | 'paid' | 'returned' | 'kept'

export interface Booking {
  id: string
  serviceId: string | null
  personId: string
  /** Instants, in milliseconds. */
  start: number
  end: number
  status: Status
  deposit: Deposit
  /** Copied when the key is taken, so a later price change can't rewrite it. */
  price: number
  depositAmount: number
  handBackHours: number
  holdUntil: number | null
  name: string
  phone: string
  lang: Lang
  madeAt: number
}

/** What a stranger may know about a taken time: only that it's taken. */
export interface Busy { personId: string; start: number; end: number }

export interface Ask {
  serviceId: string
  personId: string
  start: number
  lang: Lang
  /** Made once per attempt, so sending it twice makes one booking. */
  requestId: string
}

export type Problem =
  | 'taken' | 'too_soon' | 'closed' | 'hold_over' | 'too_late' | 'too_many'
  | 'no_name' | 'not_allowed' | 'changed' | 'bad_amount' | 'offline'

export class Refused extends Error {
  constructor(public why: Problem) { super(why) }
}

/** The one door to the data. No screen knows what is behind it. */
export interface Repo {
  shop(): Promise<{ shop: Shop; services: Service[]; people: Person[] }>

  // The customer's side
  busy(from: number, to: number): Promise<Busy[]>
  hold(ask: Ask): Promise<Booking>
  /** Pays the deposit when there is one, and makes the key theirs. */
  confirm(id: string, name: string, phone: string): Promise<Booking>
  letGo(id: string): Promise<void>
  handBack(id: string): Promise<Booking>
  mine(): Promise<Booking[]>

  // The desk's side
  signedIn(): Promise<boolean>
  signIn(email: string, password: string): Promise<void>
  bookings(from: number, to: number): Promise<Booking[]>
  bookByPhone(ask: Ask, name: string, phone: string): Promise<Booking>
  block(personId: string, start: number, end: number): Promise<void>
  unblock(id: string): Promise<void>
  mark(id: string, as: 'came' | 'missed'): Promise<void>
  cancel(id: string): Promise<void>
  saveService(s: Pick<Service, 'id' | 'minutes' | 'price' | 'deposit' | 'version'>): Promise<void>
  saveRule(handBackHours: number, version: number): Promise<void>

  /** Calls back whenever anything on the board may have changed. */
  watch(changed: () => void): () => void
}
