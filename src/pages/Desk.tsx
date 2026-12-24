import { AnimatePresence, motion } from 'motion/react'
import { useEffect, useRef, useState } from 'react'
import { holds } from '../data/rules'
import { repo } from '../data/repo'
import type { Booking, Person, Problem, Service, Shop } from '../data/types'
import { useLive, useNarrow, useNow, why } from '../lib/hooks'
import { slide, still } from '../lib/motion'
import { MIN, addDays, dayOf, instant, minuteOf, stamp, weekday } from '../lib/time'
import { useSay } from '../lib/words'
import { Fob, Hook, Lozenge } from '../parts/Fob'
import { Deposits, Rules } from './DeskPages'

type Data = { shop: Shop; services: Service[]; people: Person[] }
type Open = { b: Booking } | { person: Person; at: number } | null

export function Desk({ page, ...data }: Data & { page: string }) {
  const { t, lang, setLang } = useSay()
  const me = useLive(() => repo.signedIn(), [])
  if (me.value === undefined) return <main className="wait" aria-busy="true"><p>{t.loading}</p></main>
  if (!me.value) return <SignIn onIn={() => void me.again()} />
  const pages = [['', t.board], ['deposits', t.deposits], ['rules', t.rules]]
  return (
    <div className="desk">
      <header>
        <strong className="brand">{data.shop.name[lang]}</strong>
        <nav>{pages.map(([to, name]) => <a key={to} href={`#/desk${to && `/${to}`}`} aria-current={page === to ? 'page' : undefined}>{name}</a>)}</nav>
        <button className="text" onClick={() => setLang(lang === 'en' ? 'ar' : 'en')} lang={lang === 'en' ? 'ar' : 'en'}>{t.other}</button>
      </header>
      {page === 'deposits' ? <Deposits {...data} /> : page === 'rules' ? <Rules {...data} /> : <Board {...data} />}
    </div>
  )
}

function SignIn({ onIn }: { onIn(): void }) {
  const { t } = useSay()
  const [bad, setBad] = useState<Problem | null>(null)
  return (
    <main className="wait">
      <form onSubmit={async (e) => {
        e.preventDefault()
        const d = new FormData(e.currentTarget)
        try { await repo.signIn(String(d.get('email')), String(d.get('password'))); onIn() } catch (x) { setBad(why(x)) }
      }}>
        <h1>{t.signIn}</h1>
        <label className="field"><span>{t.email}</span><input name="email" type="email" autoComplete="username" required dir="ltr" /></label>
        <label className="field"><span>{t.password}</span><input name="password" type="password" autoComplete="current-password" required dir="ltr" /></label>
        {bad && <p className="bad" role="alert">{bad === 'offline' ? t.problem.offline : t.wrong}</p>}
        <button className="go">{t.signIn}</button>
      </form>
    </main>
  )
}

function Board({ shop, services, people }: Data) {
  const { t, f, lang } = useSay()
  const narrow = useNarrow()
  const now = useNow(1000)
  const today = dayOf(now, shop.timezone)
  const closes = (d: string) => Math.max(0, ...people.flatMap((p) => p.hours[weekday(d)].map((h) => h[1])))
  // Open on a day that still has something to do.
  const [day, setDay] = useState(() => { let d = today; while (closes(d) <= (d === today ? minuteOf(now, shop.timezone) + 180 : 0)) d = addDays(d, 1); return d })
  const [open, setOpen] = useState<Open>(null)
  const start = instant(day, 0, shop.timezone) ?? instant(day, 60, shop.timezone)!
  const live = useLive(() => repo.bookings(start, start + 1440 * MIN), [start])
  const all = (live.value ?? []).filter((b) => holds(b, now))
  const seen = useRef<{ day: string; ids: Set<string> } | null>(null)
  const fresh = seen.current?.day === day ? all.filter((b) => !seen.current!.ids.has(b.id)).map((b) => b.id) : []
  useEffect(() => { if (live.value) seen.current = { day, ids: new Set(all.map((b) => b.id)) } })
  const back = useRef<HTMLElement | null>(null)
  const show = (o: Open, el?: HTMLElement) => { if (o) back.current = el ?? null; setOpen(o); if (!o) requestAnimationFrame(() => back.current?.focus()) }

  const hours = people.flatMap((p) => p.hours[weekday(day)])
  const first = Math.min(...hours.map((h) => h[0])), last = Math.max(...hours.map((h) => h[1]))
  const at = (m: number) => ((m - first) / (last - first)) * 100
  const marks = hours.length ? Array.from({ length: (last - first) / shop.step }, (_, i) => first + i * shop.step) : []
  const free = (p: Person) => marks.filter((m) => {
    const s = instant(day, m, shop.timezone)
    return s !== null && s > now && p.hours[weekday(day)].some((h) => m >= h[0] && m < h[1]) && !all.some((b) => b.personId === p.id && b.start < s + shop.step * MIN && s < b.end)
  })
  const nowAt = day === today && hours.length ? at(minuteOf(now, shop.timezone)) : -1
  const noon = instant(day, 720, shop.timezone)!
  const current = open && 'b' in open ? all.find((b) => b.id === open.b.id) ?? null : null

  const slip = (b: Booking) => {
    const p = people.find((x) => x.id === b.personId)!
    const held = b.status === 'held'
    const state = held ? t.held : b.status === 'blocked' ? '' : b.status === 'came' ? t.came : b.status === 'missed' ? t.missed : b.deposit === 'paid' && b.end - b.start > shop.step * MIN ? t.paid(f.money(b.depositAmount)) : ''
    return (
      <>
        <span className="slip-top"><b className="num">{stamp(minuteOf(b.start, shop.timezone))}</b>{b.status !== 'blocked' && <Lozenge tone={p.tone} hollow={b.deposit === 'none' || b.deposit === 'due'} />}</span>
        <strong>{b.status === 'blocked' ? t.blocked : b.name || t.held}</strong>
        {b.serviceId && <span>{services.find((s) => s.id === b.serviceId)?.name[lang]}</span>}
        {state && b.name && <em>{state}</em>}
      </>
    )
  }
  const press = (b: Booking) => (e: React.MouseEvent<HTMLElement>) => show({ b }, e.currentTarget)

  return (
    <main className="board">
      <div className="top">
        <div className="step">
          <button aria-label={t.earlier} onClick={() => setDay(addDays(day, -1))}><Arrow back /></button>
          <button aria-label={t.later} onClick={() => setDay(addDays(day, 1))}><Arrow /></button>
        </div>
        <h1>{f.day(noon)}</h1>
        {day !== today && <button className="text" onClick={() => setDay(today)}>{t.today}</button>}
        <p className="soft">{live.value && hours.length > 0 && `${t.booked(all.filter((b) => b.serviceId).length)}, ${t.keysLeft(people.reduce((n, p) => n + free(p).length, 0))}`}</p>
      </div>
      {live.failed && !live.value ? <div className="empty"><strong>{t.oops}</strong><button className="text" onClick={() => void live.again()}>{t.again}</button></div>
        : !hours.length ? <div className="empty"><strong>{t.closedDay}</strong></div>
        : narrow ? (
          <ul className="agenda">
            {[...all.map((b) => ({ s: b.start, b })), ...people.flatMap((p) => free(p).map((m) => ({ s: instant(day, m, shop.timezone)!, p })))].sort((a, b) => a.s - b.s).map((x) => ('b' in x
              ? <li key={x.b.id}><button className={`slip ${x.b.status}`} onClick={press(x.b)}>{slip(x.b)}<span className="with">{people.find((p) => p.id === x.b.personId)!.name[lang]}</span></button></li>
              : <li key={`${x.p.id}${x.s}`} className="spare"><button onClick={(e) => show({ person: x.p, at: x.s }, e.currentTarget)} aria-label={`${t.byPhone}, ${x.p.name[lang]}, ${f.time(x.s)}`}><Fob tone={x.p.tone} label={stamp(minuteOf(x.s, shop.timezone))} /></button></li>))}
          </ul>
        ) : (
          <div className="rails">
            <div className="scale" aria-hidden="true">{marks.filter((m) => m % 60 === 0).map((m) => <span key={m} style={{ insetInlineStart: `${at(m)}%` }}>{stamp(m)}</span>)}</div>
            {nowAt >= 0 && nowAt <= 100 && <div className="now"><i style={{ insetInlineStart: `${nowAt}%` }}><b>{t.now}</b></i></div>}
            {people.map((p) => (
              <section key={p.id} aria-label={p.name[lang]}>
                <h2><Lozenge tone={p.tone} />{p.name[lang]}<small>{p.hours[weekday(day)].length ? t.keysLeft(free(p).length) : t.dayOff}</small></h2>
                <div className="rail">
                  {marks.filter((m) => p.hours[weekday(day)].some((h) => m >= h[0] && m < h[1])).map((m) => <span key={m} className="peg" style={{ insetInlineStart: `${at(m + shop.step / 2)}%` }}><Hook /></span>)}
                  <AnimatePresence initial={false}>
                    {free(p).map((m) => (
                      <motion.button key={`${day}${m}`} className="spare" style={{ insetInlineStart: `${at(m + shop.step / 2)}%` }} aria-label={`${t.byPhone}, ${p.name[lang]}, ${f.time(instant(day, m, shop.timezone)!)}`} onClick={(e) => show({ person: p, at: instant(day, m, shop.timezone)! }, e.currentTarget)}
                        initial={{ y: -14, opacity: 0 }} animate={{ y: 0, opacity: 1, rotate: 0 }} exit={still() ? { opacity: 0 } : { y: 130, rotate: 38, opacity: [1, 1, 0], transition: { duration: 0.42, ease: [0.5, 0, 0.9, 0.5] } }} transition={{ type: 'spring', stiffness: 400, damping: 22 }}>
                        <Fob tone={p.tone} label={stamp(m)} />
                      </motion.button>
                    ))}
                  </AnimatePresence>
                  <AnimatePresence initial={false}>
                    {all.filter((b) => b.personId === p.id).map((b) => {
                      const m = minuteOf(b.start, shop.timezone), isNew = fresh.includes(b.id)
                      return (
                        <motion.button key={`${day}${b.id}`} className={`slip ${b.status} ${b.end - b.start <= shop.step * MIN ? 'short' : ''} ${b.end < now ? 'over' : ''}`} aria-pressed={current?.id === b.id} onClick={press(b)}
                          style={{ insetInlineStart: `${at(m)}%`, width: `${at(m + (b.end - b.start) / MIN) - at(m)}%`, transformOrigin: '50% 0' }}
                          initial={still() || !isNew ? false : { rotateX: -96, opacity: 0 }} animate={{ rotateX: 0, opacity: 1 }} exit={{ y: 40, opacity: 0, transition: { duration: 0.18 } }} transition={{ type: 'spring', stiffness: 90, damping: 8, delay: 0.2, opacity: { duration: 0.05, delay: 0.2 } }}>
                          {slip(b)}
                        </motion.button>
                      )
                    })}
                  </AnimatePresence>
                </div>
              </section>
            ))}
          </div>
        )}
      <AnimatePresence>
        {(current || (open && 'at' in open)) && (
          <motion.aside key="tray" className="tray" role="dialog" aria-label={current ? current.name || t.blocked : t.byPhone} initial={still() ? { opacity: 0 } : { y: '110%' }} animate={{ y: 0, opacity: 1 }} exit={still() ? { opacity: 0 } : { y: '110%' }} transition={slide} onKeyDown={(e) => { if (e.key === 'Escape') show(null) }}>
            {current ? <One key={current.id} b={current} now={now} {...{ services, people }} onShut={() => show(null)} /> : open && 'at' in open && <Spare key={open.at + open.person.id} {...open} {...{ shop, services }} all={all} onShut={() => show(null)} />}
          </motion.aside>
        )}
      </AnimatePresence>
    </main>
  )
}

const Arrow = ({ back }: { back?: boolean }) => <svg viewBox="0 0 20 20" width="20" height="20" className={back ? 'arrow back' : 'arrow'} aria-hidden="true"><path d="m8 4 6 6-6 6" fill="none" stroke="currentColor" strokeWidth="2.500" strokeLinecap="round" strokeLinejoin="round" /></svg>

/** Runs one change at a time, and says why when it's refused. */
function useAct(done?: () => void) {
  const [bad, setBad] = useState<Problem | null>(null)
  const busy = useRef(false)
  const act = async (work: () => Promise<unknown>) => {
    if (busy.current) return
    busy.current = true; setBad(null)
    try { await work(); done?.() } catch (e) { setBad(why(e)) } finally { busy.current = false }
  }
  return [act, bad] as const
}

function One({ b, now, services, people, onShut }: { b: Booking; now: number; services: Service[]; people: Person[]; onShut(): void }) {
  const { t, f, lang } = useSay()
  const [act, bad] = useAct()
  const [sure, setSure] = useState(false)
  const m = f.money(b.depositAmount), started = b.start <= now
  const p = people.find((x) => x.id === b.personId)!
  return (
    <>
      <div className="tray-text">
        <h2 tabIndex={-1} ref={(el) => el?.focus({ preventScroll: true })}>{b.status === 'blocked' ? t.blocked : b.name || t.held}</h2>
        <p>{f.time(b.start)}, {p.name[lang]}{b.serviceId && `, ${services.find((s) => s.id === b.serviceId)?.name[lang]}`}{b.phone && <> <a href={`tel:${b.phone.replace(/\s/g, '')}`} dir="ltr">{b.phone}</a></>}</p>
        {b.status !== 'blocked' && <p className="soft">{b.status === 'held' ? t.held : b.deposit === 'paid' ? t.paid(m) : b.deposit === 'kept' ? t.keepsIt(m) : t.noDep}</p>}
        {b.status === 'blocked' && <p className="soft">{t.takeDownWhy}</p>}
        {bad && <p className="bad" role="alert">{t.problem[bad]}</p>}
      </div>
      <div className="tray-do">
        {b.status === 'blocked' && <button className="go" onClick={() => void act(() => repo.unblock(b.id)).then(onShut)}>{t.hangUp}</button>}
        {b.serviceId && b.status !== 'held' && started && <>
          <button className="go" aria-pressed={b.status === 'came'} onClick={() => void act(() => repo.mark(b.id, 'came'))}>{t.didCome}</button>
          <button className="go pale" aria-pressed={b.status === 'missed'} onClick={() => void act(() => repo.mark(b.id, 'missed'))}>{t.didNot}{b.deposit !== 'none' && b.status !== 'missed' && <small>{t.keepsIt(m)}</small>}</button>
        </>}
        {b.status === 'booked' && !started && <button className={sure ? 'go' : 'go pale'} onClick={() => (sure ? void act(() => repo.cancel(b.id)).then(onShut) : setSure(true))}>{sure ? t.cancelSure(b.name) : b.deposit === 'paid' ? t.cancelIt : t.cancelPlain}</button>}
        <button className="text" onClick={onShut}>{t.shut}</button>
      </div>
    </>
  )
}

function Spare({ person, at, shop, services, all, onShut }: { person: Person; at: number; shop: Shop; services: Service[]; all: Booking[]; onShut(): void }) {
  const { t, f, lang } = useSay()
  const [act, bad] = useAct(onShut)
  const m = minuteOf(at, shop.timezone)
  const shift = person.hours[weekday(dayOf(at, shop.timezone))].find((h) => m >= h[0] && m < h[1])!
  const next = Math.min(at + (shift[1] - m) * MIN, ...all.filter((b) => b.personId === person.id && b.start > at).map((b) => b.start))
  const fit = services.filter((s) => person.services.includes(s.id) && at + s.minutes * MIN <= next)
  const [name, setName] = useState('')
  const [phone, setPhone] = useState('')
  const [what, setWhat] = useState(fit[0]?.id)
  const once = useRef(crypto.randomUUID())
  return (
    <form onSubmit={(e) => { e.preventDefault(); void act(() => repo.bookByPhone({ serviceId: what, personId: person.id, start: at, lang, requestId: once.current }, name, phone)) }}>
      <div className="tray-text"><h2>{t.byPhone}</h2><p>{f.time(at)}, {person.name[lang]}</p>{bad && <p className="bad" role="alert">{t.problem[bad]}</p>}</div>
      <div className="tray-form">
        <label className="field"><span>{t.forWhom}</span><input autoFocus value={name} onChange={(e) => setName(e.target.value)} maxLength={80} /></label>
        <label className="field"><span>{t.phone}</span><input type="tel" dir="ltr" value={phone} onChange={(e) => setPhone(e.target.value)} maxLength={24} /></label>
        <label className="field"><span>{t.service}</span><select value={what} onChange={(e) => setWhat(e.target.value)}>{fit.map((s) => <option key={s.id} value={s.id}>{s.name[lang]}, {f.length(s.minutes)}</option>)}</select></label>
      </div>
      <div className="tray-do">
        <button className="go" disabled={!what}>{t.bookIt}</button>
        <button type="button" className="go pale" onClick={() => void act(() => repo.block(person.id, at, at + shop.step * MIN))}>{t.takeDown}</button>
        <button type="button" className="text" onClick={onShut}>{t.shut}</button>
      </div>
    </form>
  )
}
