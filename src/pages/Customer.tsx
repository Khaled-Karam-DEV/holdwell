import { AnimatePresence, motion } from 'motion/react'
import { useEffect, useMemo, useRef, useState } from 'react'
import { daysOf, hooks, inTime, lastCall } from '../data/rules'
import { repo } from '../data/repo'
import type { Booking, Person, Problem, Service, Shop } from '../data/types'
import { useLive, useNarrow, useNow, why } from '../lib/hooks'
import { slide, still } from '../lib/motion'
import { MIN, dayOf, instant, minuteOf, stamp } from '../lib/time'
import { useSay } from '../lib/words'
import { Cord, useFlight, useSwing } from '../parts/Flight'
import { Fob, Lozenge } from '../parts/Fob'
import { Wall, rattle } from '../parts/Wall'

type Side = { k: 'pick' } | { k: 'held' | 'yours'; b: Booking } | { k: 'mine' }
const seatOf = (sel: string) => () => document.querySelector(sel)

type Data = { shop: Shop; services: Service[]; people: Person[] }

export function Customer(data: Data) {
  const { t, lang } = useSay()
  return data.services.length ? <Choosing {...data} /> : <main className="wait"><h1>{data.shop.name[lang]}</h1><p>{t.noServices}</p></main>
}

function Choosing({ shop, services, people }: Data) {
  const { t, f, lang, setLang } = useSay()
  const narrow = useNarrow()
  const now = useNow(1000)
  const today = dayOf(now, shop.timezone)
  const [what, setWhat] = useState((services[1] ?? services[0]!).id)
  const [who, setWho] = useState<string | null>(null)
  const [picked, setDay] = useState<string | null>(null)
  const [side, setSide] = useState<Side>({ k: 'pick' })
  const [away, setAway] = useState<{ at: number; who: string } | null>(null)
  const [cord, setCord] = useState<'none' | 'tied' | 'cut'>('none')
  const [note, setNote] = useState<Problem | null>(null)
  const working = useRef(false)
  const flight = useFlight()

  const service = services.find((s) => s.id === what) ?? services[0]!
  const staff = people.filter((p) => p.services.includes(what) && (!who || p.id === who))
  const busy = useLive(() => repo.busy(Date.now() - 1440 * MIN, Date.now() + (shop.daysAhead + 2) * 1440 * MIN), [shop.daysAhead])
  const mine = useLive(() => repo.mine(), [])
  const minute = Math.floor(now / MIN)
  const week = useMemo(() => daysOf(shop, today).map((day) => {
    const every = hooks(shop, staff, service, day, busy.value ?? [], minute * MIN)
    // Rails that are wholly in the past only push the free keys down.
    const ahead = every.findIndex((h) => h.at !== null && h.at > minute * MIN)
    const all = every.slice(ahead < 0 ? 0 : ahead - (ahead % 4))
    return { day, hooks: all, left: all.filter((h) => h.free.length).length }
  // eslint-disable-next-line react-hooks/exhaustive-deps
  }), [today, minute, busy.value, what, who, shop, people, services])
  const open = week.find((d) => d.left > 3) ?? week[0]
  const day = week.find((d) => d.day === picked) ?? open
  const noon = (d: string) => instant(d, 720, shop.timezone)!

  // A hold that runs out, here or on the desk, sends the key home by itself.
  useEffect(() => {
    if (side.k === 'held' && side.b.holdUntil! <= now && !working.current) void home(side.b, 'hold_over')
  // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [now, side])

  // Someone who reloads or comes back halfway still has the key in their hand.
  const met = useRef(false)
  useEffect(() => {
    if (met.current || !mine.value) return
    met.current = true
    const b = mine.value.find((x) => x.status === 'held' && x.holdUntil! > Date.now())
    if (!b || side.k !== 'pick' || working.current) return
    setWhat(b.serviceId!); setPicked(b); setAway({ at: b.start, who: b.personId }); setCord('tied'); setSide({ k: 'held', b })
  // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [mine.value])

  const cargo = (b: Booking) => {
    const p = people.find((x) => x.id === b.personId)!
    return { tone: p.tone, label: stamp(minuteOf(b.start, shop.timezone)) }
  }
  const one = async (work: () => Promise<void>) => {
    if (working.current) return
    working.current = true
    setNote(null)
    try { await work() } catch (e) { setNote(why(e)); void busy.again() } finally { working.current = false }
  }

  const take = (at: number, person: Person, i: number, seat: Element) => one(async () => {
    flight.lift({ tone: person.tone, label: stamp(minuteOf(at, shop.timezone)) }, seat)
    setAway({ at, who: person.id }); setCord('none')
    rattle(i)
    let b: Booking
    const before = side.k === 'held' ? side.b : null
    try { b = await repo.hold({ serviceId: what, personId: person.id, start: at, lang, requestId: crypto.randomUUID() }) }
    catch (e) { flight.drop(); setAway(before && { at: before.start, who: before.personId }); setCord(before ? 'tied' : 'none'); throw e }
    // One in the hand at a time. If this fails the hold runs out by itself.
    if (before) void repo.letGo(before.id).catch(() => {})
    setPicked(b)
    setCord('tied'); setSide({ k: 'held', b })
    void flight.fly(cargo(b), seat, seatOf('[data-slot]'))
  })
  const setPicked = (b: Booking) => setDay(dayOf(b.start, shop.timezone))

  /** Takes a key back to its hook, from wherever it is now. */
  const home = async (b: Booking, say: Problem | null = null) => {
    const from = document.querySelector(`[data-slot="${b.id}"]`)
    const going = flight.fly(cargo(b), from, seatOf(`[data-hook="${b.start}"] .seat`))
    if (from instanceof HTMLElement) from.style.visibility = 'hidden' // the panel leaves without it
    setPicked(b); setAway({ at: b.start, who: b.personId }); setSide({ k: 'pick' }); setNote(say)
    if (!(await going)) return
    setCord('none'); setAway(null)
    rattle(week.find((d) => d.day === dayOf(b.start, shop.timezone))?.hooks.findIndex((h) => h.at === b.start) ?? 0, 0.6)
    document.querySelector<HTMLElement>(`[data-hook="${b.start}"] .seat`)?.focus({ preventScroll: true })
  }
  const putBack = (b: Booking) => one(async () => { await repo.letGo(b.id); void home(b) })
  const confirm = (b: Booking, name: string, phone: string) => one(async () => {
    const done = await repo.confirm(b.id, name, phone)
    setCord('cut'); setSide({ k: 'yours', b: done })
    setTimeout(() => { setCord('none'); setAway(null) }, 500)
  })
  const handBack = (b: Booking) => one(async () => {
    if (what !== b.serviceId) setWhat(b.serviceId!)
    if (who && who !== b.personId) setWho(null)
    await repo.handBack(b.id)
    void home(b)
  })
  const leave = () => setSide({ k: 'pick' })

  const keysNow = (mine.value ?? []).filter((b) => b.status === 'booked' && b.start > now).length
  const bar = (
    <nav className="bar">
      <button className="text" onClick={() => setLang(lang === 'en' ? 'ar' : 'en')} lang={lang === 'en' ? 'ar' : 'en'}>{t.other}</button>
      <button className="text" onClick={() => setSide({ k: 'mine' })}>{t.myKeys}{keysNow > 0 && <b className="num"> {keysNow}</b>}</button>
    </nav>
  )
  const pick = (
    <>
      <header className="who"><h1>{shop.name[lang]}</h1><p>{shop.about[lang]}</p></header>
      {narrow ? (
        <label className="chosen"><span className="sr">{t.pickWhat}</span>
          <select value={what} onChange={(e) => setWhat(e.target.value)}>{services.map((s) => <option key={s.id} value={s.id}>{s.name[lang]}, {f.length(s.minutes)}, {f.money(s.price)}</option>)}</select>
        </label>
      ) : (
        <fieldset className="services"><legend>{t.pickWhat}</legend>
          {services.map((s) => (
            <label key={s.id}><input type="radio" name="what" checked={s.id === what} onChange={() => setWhat(s.id)} />
              <span>{s.name[lang]}<small>{f.length(s.minutes)}</small></span><span className="num">{f.money(s.price)}<small>{s.deposit ? t.deposit(f.money(s.deposit)) : t.noDeposit}</small></span>
            </label>
          ))}
        </fieldset>
      )}
      <div className="how"><strong>{t.how}</strong><p>{service.deposit ? `${t.howPaid(f.money(service.deposit))} ${t.howBack(f.hours(shop.handBackHours))}` : t.howFree}</p></div>
    </>
  )
  const panel = side.k === 'held' ? <Held key={side.b.id} b={side.b} now={now} away={flight.busy} note={note} {...{ shop, services, people }} onPay={confirm} onBack={putBack} cargo={cargo(side.b)} />
    : side.k === 'yours' ? <Yours b={side.b} {...{ shop, people }} cargo={cargo(side.b)} onDone={leave} />
    : side.k === 'mine' ? <Mine list={mine.value} now={now} {...{ shop, services, people }} onBack={leave} onHand={handBack} note={note} /> : null

  return (
    <div className="customer">
      <aside inert={narrow && !!panel}>
        {bar}
        {narrow ? pick : (
          <AnimatePresence mode="wait" initial={false}>
            <motion.div key={side.k === 'yours' ? 'held' : side.k} className="side" initial={still() ? false : { x: t.dir === 'rtl' ? 24 : -24, opacity: 0 }} animate={{ x: 0, opacity: 1 }} exit={{ opacity: 0, transition: { duration: 0.08 } }} transition={slide}>
              {panel ?? pick}
            </motion.div>
          </AnimatePresence>
        )}
      </aside>
      <main inert={narrow && !!panel}>
        <div className="days" role="group" aria-label={t.whichDay}>
          {week.map((d) => (
            <button key={d.day} aria-pressed={d === day} className={d.left ? '' : 'none'} onClick={() => setDay(d.day)} aria-label={`${f.day(noon(d.day))}, ${d.hooks.length ? t.keysLeft(d.left) : t.closedDay}`}>
              {d === day && <motion.i layoutId="day" transition={{ type: 'spring', stiffness: 520, damping: 38 }} />}
              <span>{f.weekday(noon(d.day))}</span><b>{f.date(noon(d.day))}</b>
            </button>
          ))}
        </div>
        <div className="people" role="group" aria-label={t.withWhom}>
          <button aria-pressed={!who} onClick={() => setWho(null)}>{t.anyone}</button>
          {people.filter((p) => p.services.includes(what)).map((p) => <button key={p.id} aria-pressed={who === p.id} onClick={() => setWho(p.id)}><Lozenge tone={p.tone} />{p.name[lang]}</button>)}
        </div>
        <p className="note" role="status">{side.k === 'pick' && note && <span>{t.problem[note]}</span>}</p>
        {busy.value ? (
          <>
            <Wall hooks={day.hooks} people={staff} dayKey={day.day} away={away} onTake={take} />
            {!day.left && <div className="empty"><strong>{day.hooks.length ? t.allGone : t.closedDay}</strong>{open.left > 0 && <button className="text" onClick={() => setDay(open.day)}>{t.nextFree(f.day(noon(open.day)))}</button>}</div>}
          </>
        ) : busy.failed ? <div className="empty"><strong>{t.oops}</strong><button className="text" onClick={() => void busy.again()}>{t.again}</button></div> : <p className="sr" role="status">{t.loading}</p>}
      </main>
      {narrow && (
        <AnimatePresence>
          {panel && (
            <motion.div className="sheet" role="dialog" aria-modal="true" aria-label={side.k === 'mine' ? t.myKeys : t.heldFor} key="sheet" initial={still() ? { opacity: 0 } : { y: '105%' }} animate={{ y: 0, opacity: 1 }} exit={still() ? { opacity: 0 } : { y: '105%' }} transition={slide}
              onKeyDown={(e) => { if (e.key === 'Escape' && side.k !== 'held') leave() }}>{panel}</motion.div>
          )}
        </AnimatePresence>
      )}
      {cord !== 'none' && away !== null && <Cord cut={cord === 'cut'} hook={seatOf(`[data-hook="${away.at}"] .seat`)} seat={seatOf('[data-slot]')} ring={flight.ring} />}
      {flight.layer}
    </div>
  )
}

type Around = { shop: Shop; people: Person[] }
/** Takes the focus when its panel arrives, so a screen reader starts there. */
const Title = ({ children }: { children: React.ReactNode }) => {
  const h = useRef<HTMLHeadingElement>(null)
  useEffect(() => h.current?.focus({ preventScroll: true }), [])
  return <h2 ref={h} tabIndex={-1}>{children}</h2>
}

function Held({ b, now, away, note, shop, services, people, onPay, onBack, cargo }: Around & { b: Booking; now: number; away: boolean; note: Problem | null; services: Service[]; cargo: { tone: number; label: string }; onPay(b: Booking, name: string, phone: string): void; onBack(b: Booking): void }) {
  const say = useSay()
  const { t, f, lang } = say
  const [name, setName] = useState('')
  const [phone, setPhone] = useState('')
  const left = Math.max(0, Math.ceil((b.holdUntil! - Math.max(now, b.madeAt)) / 1000))
  const [r, push] = useSwing()
  useEffect(() => { if (!away) push(-90) }, [away, push])
  return (
    <form className="mine held" onSubmit={(e) => { e.preventDefault(); onPay(b, name, phone) }}>
      <div className="slot" data-slot={b.id}><motion.div className="hang" style={{ rotate: r, visibility: away ? 'hidden' : undefined }}><Fob {...cargo} keyed /></motion.div></div>
      <Title>{t.heldFor} <span className="num count" role="timer">{Math.floor(left / 60)}:{String(left % 60).padStart(2, '0')}</span></Title>
      <p className="soft tie">{b.depositAmount ? t.tied : t.tiedFree}</p>
      <p className="fact"><strong>{f.day(b.start)}, {f.time(b.start)}</strong>{services.find((s) => s.id === b.serviceId)!.name[lang]}, {f.length((b.end - b.start) / MIN)}. {people.find((p) => p.id === b.personId)!.name[lang]}, {shop.name[lang]}</p>
      <label className="field"><span>{t.yourName}</span><input value={name} onChange={(e) => setName(e.target.value)} autoComplete="name" maxLength={80} aria-invalid={note === 'no_name'} /></label>
      <label className="field"><span>{t.phone} <small>{t.optional}</small></span><input value={phone} onChange={(e) => setPhone(e.target.value)} type="tel" autoComplete="tel" maxLength={24} dir="ltr" /></label>
      {b.depositAmount > 0 && <dl className="sums"><div><dt>{t.payNow}</dt><dd>{f.money(b.depositAmount)}</dd></div><div><dt>{t.payThere}</dt><dd>{f.money(b.price - b.depositAmount)}</dd></div></dl>}
      <p className="soft">{ruleFor(b, now, say)}</p>
      {note && <p className="bad" role="alert">{t.problem[note]}</p>}
      <button className="go">{b.depositAmount ? t.leave(f.money(b.depositAmount)) : t.keep}</button>
      <button type="button" className="text" onClick={() => onBack(b)}>{t.putBack}</button>
      {b.depositAmount > 0 && <p className="fine">{t.pretend}</p>}
    </form>
  )
}

const ruleFor = (b: Booking, now: number, { t, f }: ReturnType<typeof useSay>) => (!b.depositAmount ? t.untilNone : inTime(b, now) ? t.untilWhen(f.until(lastCall(b), now)) : t.untilPast)

function Yours({ b, shop, people, cargo, onDone }: Around & { b: Booking; cargo: { tone: number; label: string }; onDone(): void }) {
  const say = useSay()
  const { t, f, lang } = say
  const [r, push] = useSwing()
  useEffect(() => push(150), [push])
  return (
    <div className="mine yours">
      <div className="slot" data-slot={b.id}>
        <motion.div className="hang" style={{ rotate: r }}>
          <motion.div className="turn" initial={still() ? false : { rotateY: 0 }} animate={{ rotateY: 180 }} transition={{ type: 'spring', stiffness: 70, damping: 13, delay: 0.32 }}>
            <Fob {...cargo} keyed />
            <div className="reverse"><Fob tone={cargo.tone} keyed back /><p><b>{shop.name[lang]}</b><span>{b.name}</span><span>{f.weekday(b.start)} {f.date(b.start)}, {cargo.label}</span></p></div>
          </motion.div>
        </motion.div>
      </div>
      <Title>{t.yours(cargo.label)}</Title>
      <p className="fact"><strong>{t.seeYou(f.day(b.start), people.find((p) => p.id === b.personId)!.name[lang])}</strong>{b.depositAmount > 0 && t.paid(f.money(b.depositAmount))}</p>
      <p className="soft">{ruleFor(b, Date.now(), say)}</p>
      <button className="go" onClick={onDone}>{t.takeAnother}</button>
    </div>
  )
}

function Mine({ list, now, shop, services, people, onBack, onHand, note }: Around & { list?: Booking[]; now: number; services: Service[]; note: Problem | null; onBack(): void; onHand(b: Booking): void }) {
  const say = useSay()
  const { t, f, lang } = say
  const [sure, setSure] = useState<string | null>(null)
  const state = (b: Booking) => (b.status === 'handed_back' ? `${t.handedBack}${b.deposit === 'returned' ? `, ${t.depositBack(f.money(b.depositAmount))}` : b.deposit === 'kept' ? `, ${t.depositKept(f.money(b.depositAmount))}` : ''}`
    : b.status === 'cancelled' ? `${t.byShop}${b.deposit === 'returned' ? `, ${t.depositBack(f.money(b.depositAmount))}` : ''}` : t.past)
  const live = (b: Booking) => b.status === 'booked' && b.start > now
  const sorted = [...(list ?? [])].filter((b) => b.status !== 'held').sort((a, b) => +live(b) - +live(a) || a.start - b.start)
  return (
    <div className="mine list">
      <button className="text back" onClick={onBack}>{t.back}</button>
      <Title>{t.myKeys}</Title>
      {note && <p className="bad" role="alert">{t.problem[note]}</p>}
      {!sorted.length && list && <div className="empty"><strong>{t.noMine}</strong><p>{t.noMineWhy}</p></div>}
      <ul>
        {sorted.map((b) => {
          const p = people.find((x) => x.id === b.personId)!
          return (
            <li key={b.id} className={live(b) ? '' : 'over'}>
              <div className="slot" data-slot={b.id}>{live(b) ? <Fob tone={p.tone} label={stamp(minuteOf(b.start, shop.timezone))} /> : <Lozenge tone={p.tone} hollow />}</div>
              <div>
                <strong>{f.day(b.start)}, {f.time(b.start)}</strong>
                <p>{services.find((s) => s.id === b.serviceId)?.name[lang]}, {p.name[lang]}</p>
                {!live(b) ? <p className="soft">{state(b)}</p> : sure === b.id ? (
                  <div className="sure"><p>{!b.depositAmount ? t.sureNone : inTime(b, now) ? t.sure(f.money(b.depositAmount)) : t.sureLate(f.money(b.depositAmount))}</p><button className="go small" autoFocus onClick={() => onHand(b)}>{t.hangBack}</button><button className="text" onClick={() => setSure(null)}>{t.keepIt}</button></div>
                ) : <><p className="soft">{ruleFor(b, now, say)}</p><button className="text" onClick={() => setSure(b.id)}>{t.hangBack}</button></>}
              </div>
            </li>
          )
        })}
      </ul>
    </div>
  )
}
