// What the phone app has to agree on with the web: which hooks are free, what is said, and how it looks.
import { readFileSync } from 'node:fs'
import { expect, test, vi } from 'vitest'
import { demoRepo } from '../src/data/demo'
import { daysOf, hooks, inTime, lastCall } from '../src/data/rules'
import { memoryShelf } from '../src/data/shelf'
import type { Busy, Person } from '../src/data/types'
import { MIN, dayOf, instant, minuteOf, stamp, weekday } from '../src/lib/time'
import { format, words, type T } from '../src/lib/words'
import { H, RING, TONES, W, shape } from '../src/parts/Fob'
import { same } from './same.mjs'

vi.stubGlobal('BroadcastChannel', class { postMessage() {} })

const CAIRO = 'Africa/Cairo', LONDON = 'Europe/London'
const all = (...hours: [number, number][]): Person['hours'] => Array.from({ length: 7 }, () => hours)

test('wall.json: which hooks are free', async () => {
  const naseem = await demoRepo(memoryShelf()).shop()
  const { shop, people } = naseem
  const night = (timezone: string) => ({ ...naseem, shop: { ...shop, timezone }, people: [{ ...people[0], hours: all([0, 240], [1320, 1440]) }] })
  const pages = {
    naseem,
    'today only': { ...naseem, shop: { ...shop, daysAhead: 0 } },
    'with a break': { ...naseem, shop: { ...shop, step: 20 }, people: [{ ...people[0], hours: all([540, 730], [790, 1075]) }, { ...people[1], hours: all([555, 1080]) }] },
    nobody: { ...naseem, people: [] },
    'night in Cairo': night(CAIRO),
    'night in London': night(LONDON),
  }
  type Page = keyof typeof pages
  const at = (day: string, minute: number, tz = CAIRO) => instant(day, minute, tz)!
  const taken = (day: string, personId: string, from: number, to: number): Busy => ({ personId, start: at(day, from), end: at(day, to) })
  const ask = (why: string, page: Page, serviceId: string, day: string, now: number, busy: Busy[] = []) => {
    const p = pages[page], service = p.services.find((s) => s.id === serviceId)!
    return { why, page, service: serviceId, day, now, busy, hooks: hooks(p.shop, p.people, service, day, busy, now).map((h) => [h.minute, h.at, h.free]) }
  }
  const tue = '2027-01-12', wed = '2027-01-13', morning = at(tue, 540)
  const cases = [
    ask('a normal day', 'naseem', 'cut', wed, morning),
    ask('a day off for everybody', 'naseem', 'cut', '2027-01-18', morning),
    ask('a day off for one of them', 'naseem', 'cut', '2027-01-17', morning),
    ask('a long service has to end before closing, and not everybody does it', 'naseem', 'keratin', wed, morning),
    ask('taken times, with free ones right before and after', 'naseem', 'cut', wed, morning, [taken(wed, 'nadia', 660, 720), taken(wed, 'omar', 675, 690), taken(wed, 'salma', 720, 1080)]),
    ask('today, in the afternoon', 'naseem', 'fringe', tue, at(tue, 790)),
    ask('a time that starts this very moment is gone', 'naseem', 'fringe', tue, at(tue, 840)),
    ask('a moment earlier it is not', 'naseem', 'fringe', tue, at(tue, 840) - 1),
    ask('yesterday', 'naseem', 'cut', '2027-01-09', at('2027-01-10', 540)),
    ask('the last day on offer', 'naseem', 'cut', '2027-01-26', morning),
    ask('one day too far', 'naseem', 'cut', '2027-01-27', morning),
    ask('a shop that sells only today', 'today only', 'cut', tue, morning),
    ask('and not tomorrow', 'today only', 'cut', wed, morning),
    ask('a break, a step of 20 and two people who start at different minutes', 'with a break', 'cut', wed, morning),
    ask('a shop with nobody in it', 'nobody', 'cut', wed, morning),
    ask('Cairo, midnight to one never happens', 'night in Cairo', 'fringe', '2027-04-30', at('2027-04-29', 720)),
    ask('Cairo, eleven to midnight happens twice', 'night in Cairo', 'fringe', '2027-10-28', at('2027-10-27', 720)),
    ask('London, one to two never happens', 'night in London', 'fringe', '2027-03-28', at('2027-03-27', 720, LONDON)),
    ask('London, one to two happens twice', 'night in London', 'fringe', '2027-10-31', at('2027-10-30', 720, LONDON)),
  ]
  const free = (c: (typeof cases)[number]) => c.hooks.filter((h) => (h[2] as string[]).length).length
  // So that a mistake up here can't quietly write a file full of empty days.
  expect(cases.map(free)).toEqual(cases.map((c) => (/everybody$|yesterday|too far|not tomorrow|nobody/.test(c.why) ? 0 : expect.any(Number))))
  expect(cases.filter((c) => free(c) > 0).length).toBe(14)
  const jumps = cases.slice(-4).map((c) => c.hooks.filter((h) => h[1] === null).length)
  expect(jumps).toEqual([2, 0, 2, 0])

  const moments: [number, string][] = [
    [morning, CAIRO], [at(tue, 0), CAIRO], [at(tue, 0) - 1000, CAIRO], [at('2027-04-30', 60), CAIRO], [at('2027-04-30', 60) - MIN, CAIRO],
    [at('2027-10-28', 1380), CAIRO], [at('2027-10-28', 1380) + 60 * MIN, CAIRO], [at('2027-10-29', 0), CAIRO], [at('2027-07-01', 720), CAIRO],
    [at('2027-03-28', 120, LONDON), LONDON], [at('2027-10-31', 90, LONDON), LONDON], [at('2027-10-31', 90, LONDON) + 60 * MIN, LONDON], [Date.UTC(2028, 1, 29, 23, 59), 'Asia/Tokyo'],
  ]
  const back = (start: number, handBackHours: number, now: number) => ({ start, handBackHours, now, inTime: inTime({ start, handBackHours }, now), lastCall: lastCall({ start, handBackHours }) })
  const visit = at(wed, 600)
  same('wall', {
    pages,
    hooks: cases,
    clock: moments.map(([when, tz]) => ({ at: when, tz, day: dayOf(when, tz), minute: Math.floor(minuteOf(when, tz)), weekday: weekday(dayOf(when, tz)) })),
    days: [['today only', '2027-01-12'], ['naseem', '2027-02-20'], ['naseem', '2027-12-25']].map(([page, today]) => ({ page, today, days: daysOf(pages[page as Page].shop, today) })),
    handBack: [back(visit, 24, morning), back(visit, 24, visit - 1440 * MIN), back(visit, 24, visit - 1440 * MIN + 1), back(visit, 0, visit), back(visit, 0, visit + 1)],
    stamps: [0, 5, 30, 540, 600, 719, 720, 750, 780, 1050, 1439].map((m) => [m, stamp(m)]),
  })
})

/** The sentences the phone says too. The rest belong to the desk, or speak about a browser. */
const shared = [
  'other', 'pickWhat', 'anyone', 'withWhom', 'whichDay', 'how', 'howFree', 'howPaid', 'howBack', 'noDeposit', 'deposit', 'takeKey', 'noKey', 'noServices', 'closedDay',
  'allGone', 'nextFree', 'myKeys', 'noMine', 'back', 'heldFor', 'tied', 'tiedFree', 'yourName', 'phone', 'optional', 'payThere', 'payNow', 'leave', 'keep', 'putBack',
  'pretend', 'yours', 'seeYou', 'untilWhen', 'untilPast', 'untilNone', 'takeAnother', 'hangBack', 'sure', 'sureLate', 'sureNone', 'keepIt', 'handedBack', 'depositBack',
  'depositKept', 'past', 'byShop', 'paid', 'keysLeft', 'loading', 'oops', 'again', 'language',
] as const satisfies (keyof T)[]

/** One kind of space. Which one Intl picks changes with its version. */
const plain = (s: string) => s.replace(/\s/g, ' ')

test('words.json: what is said', () => {
  const at = (day: string, minute = 720) => instant(day, minute, CAIRO)!
  const say = (lang: 'en' | 'ar') => {
    const t = words[lang], f = format(lang, CAIRO)
    const sentence = (v: unknown) => (typeof v === 'function' ? v('{0}', '{1}') : v) as string
    return {
      sentences: Object.fromEntries(shared.map((k) => [k, sentence(t[k])])),
      oneKeyLeft: t.keysLeft(1),
      problems: t.problem,
      money: [0, 50, 15000, 65000, 100050, 123456, 190000, 12345600].map((m) => [m, f.money(m)]),
      lengths: [5, 30, 45, 60, 90, 120, 150, 165, 180, 270].map((m) => [m, f.length(m)]),
      hours: [2, 12, 24, 48].map((h) => [h, f.hours(h)]),
      weekdays: Array.from({ length: 7 }, (_, i) => at(`2027-01-${10 + i}`)).map((d) => [f.weekday(d), f.longWeekday(d)]),
      days: Array.from({ length: 12 }, (_, i) => `2027-${String(i + 1).padStart(2, '0')}-0${(i % 9) + 1}`).map((d) => [d, plain(f.day(at(d)))]),
      // A weekday alone, until it could be two different days.
      until: [[1, 600], [5, 719], [5, 721], [13, 810]].map(([days, m]) => [days, m, plain(f.until(at(`2027-01-${12 + days}`, m), at('2027-01-12')))]),
      times: [0, 5, 545, 719, 720, 810, 1439].map((m) => [m, plain(f.time(at('2027-01-12', m))), plain(f.when(at('2027-01-12', m)))]),
    }
  }
  const [en, ar] = [say('en'), say('ar')]
  expect(JSON.stringify([en, ar])).not.toMatch(/undefined|[٠-٩]/)
  same('words', { en, ar })
})

test('look.json: how it looks', () => {
  const css = readFileSync(new URL('../src/styles.css', import.meta.url), 'utf8')
  const colors = Object.fromEntries([...css.match(/:root \{(.*?)\}/)![1].matchAll(/--(\w+): (#[0-9a-f]{6});/g)].map((m) => [m[1], m[2]]))
  expect(Object.keys(colors)).toHaveLength(7)
  same('look', { colors, tones: TONES, key: { width: W, height: H, ring: RING, outline: shape } })
})
