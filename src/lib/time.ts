const DAY = 86_400_000
export const MIN = 60_000

const parts = new Map<string, Intl.DateTimeFormat>()
const clock = (tz: string) => {
  let f = parts.get(tz)
  if (!f) parts.set(tz, (f = new Intl.DateTimeFormat('en-GB', { timeZone: tz, hourCycle: 'h23', year: 'numeric', month: '2-digit', day: '2-digit', hour: '2-digit', minute: '2-digit', second: '2-digit' })))
  return f
}

/** The wall clock in a place, written as if it were UTC, so it can be added to. */
const wall = (at: number, tz: string) => {
  const p: Record<string, number> = {}
  for (const x of clock(tz).formatToParts(at)) p[x.type] = +x.value
  return Date.UTC(p.year, p.month - 1, p.day, p.hour, p.minute, p.second)
}

/** A day in the shop, as '2027-01-12'. Never the browser's day. */
export const dayOf = (at: number, tz: string) => new Date(wall(at, tz)).toISOString().slice(0, 10)
export const minuteOf = (at: number, tz: string) => (wall(at, tz) % DAY) / MIN
export const addDays = (day: string, n: number) => new Date(Date.parse(day) + n * DAY).toISOString().slice(0, 10)
export const weekday = (day: string) => new Date(day).getUTCDay()

/** The instant a wall clock shows this. Null when the clocks jump over it; the first one when they repeat it. */
export function instant(day: string, minute: number, tz: string): number | null {
  const want = Date.parse(day) + minute * MIN
  for (const near of [want - DAY / 2, want + DAY / 2]) {
    const at = want - (wall(near, tz) - near)
    if (wall(at, tz) === want) return at
  }
  return null
}

/** 3:00, as it is stamped on a fob. */
export const stamp = (minute: number) => `${((minute / 60 + 11) | 0) % 12 + 1}:${String(minute % 60).padStart(2, '0')}`
