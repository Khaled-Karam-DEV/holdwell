import { AnimatePresence, motion } from 'motion/react'
import { useEffect, useState } from 'react'
import { repo } from '../data/repo'
import type { Booking, Person, Problem, Service, Shop } from '../data/types'
import { useLive, why } from '../lib/hooks'
import { slide, still } from '../lib/motion'
import { MIN } from '../lib/time'
import { useSay } from '../lib/words'
import { Lozenge } from '../parts/Fob'

type Data = { shop: Shop; services: Service[]; people: Person[] }

/** Where every deposit is: still held, kept, or sent back. */
export function Deposits({ people, services }: Data) {
  const { t, f, lang } = useSay()
  const live = useLive(() => repo.bookings(Date.now() - 30 * 1440 * MIN, Date.now() + 60 * 1440 * MIN), [])
  const all = (live.value ?? []).filter((b) => b.depositAmount > 0)
  const piles: [string, Booking[]][] = [
    [t.ledgerIn, all.filter((b) => b.deposit === 'paid' && b.status === 'booked')],
    [t.ledgerKept, all.filter((b) => b.deposit === 'kept').reverse()],
    [t.ledgerBack, all.filter((b) => b.deposit === 'returned').reverse()],
  ]
  return (
    <main className="page">
      <h1>{t.deposits}</h1>
      {live.failed && !live.value && <p className="bad">{t.problem[live.failed]} <button className="text" onClick={() => void live.again()}>{t.again}</button></p>}
      <div className="piles">
        {piles.map(([title, list]) => (
          <section key={title}>
            <h2>{title}<b className="num">{f.money(list.reduce((n, b) => n + b.depositAmount, 0))}</b></h2>
            {!list.length && <p className="soft">{t.none}</p>}
            <ul>{live.value && <AnimatePresence initial={false}>{list.map((b) => (
              <motion.li key={b.id} layout={still() ? false : 'position'} initial={still() ? false : { rotateX: -90, opacity: 0 }} animate={{ rotateX: 0, opacity: 1 }} transition={slide}><Lozenge tone={people.find((p) => p.id === b.personId)!.tone} /><span><strong>{b.name}</strong><small>{f.day(b.start)}, {services.find((s) => s.id === b.serviceId)?.name[lang]}</small></span><b className="num">{f.money(b.depositAmount)}</b></motion.li>
            ))}</AnimatePresence>}</ul>
          </section>
        ))}
      </div>
    </main>
  )
}

export function Rules({ shop, services }: Data) {
  const { t } = useSay()
  const [note, setNote] = useState<Problem | 'saved' | null>(null)
  const rule = async (h: number) => { try { await repo.saveRule(h, shop.version); setNote('saved') } catch (e) { setNote(why(e)) } }
  return (
    <main className="page rules">
      <h1>{t.rules}</h1>
      <section>
        <h2>{t.rulePrices}</h2>
        <div className="table" role="table">
          <div role="row" className="row head"><span role="columnheader">{t.service}</span><span role="columnheader">{t.minutes}</span><span role="columnheader">{t.price}</span><span role="columnheader">{t.depositWord}</span><span role="columnheader" className="sr">{t.save}</span></div>
          {services.map((s) => <Price key={s.id} s={s} step={shop.step} />)}
        </div>
      </section>
      <section>
        <h2>{t.ruleBack}</h2>
        <p className="soft">{t.ruleBackWhy}</p>
        <div className="choice" role="radiogroup" aria-label={t.ruleBack}>{[2, 12, 24, 48].map((h) => <label key={h}><input type="radio" name="back" checked={shop.handBackHours === h} onChange={() => void rule(h)} />{t.hoursBefore(h)}</label>)}</div>
        <p role="status" className={note && note !== 'saved' ? 'bad' : 'soft'}>{note === 'saved' ? t.saved : note && t.problem[note]}</p>
      </section>
    </main>
  )
}

function Price({ s, step }: { s: Service; step: number }) {
  const { t, lang } = useSay()
  const was = { minutes: String(s.minutes), price: String(s.price / 100), deposit: String(s.deposit / 100) }
  const [v, set] = useState(was)
  const [note, setNote] = useState<Problem | 'saved' | null>(null)
  // eslint-disable-next-line react-hooks/exhaustive-deps
  useEffect(() => set(was), [s.version])
  const dirty = v.minutes !== was.minutes || v.price !== was.price || v.deposit !== was.deposit
  const box = (k: keyof typeof v, label: string, more = {}) => <span role="cell"><small aria-hidden="true">{label}</small><input type="number" inputMode="numeric" min={0} required aria-label={`${label}, ${s.name[lang]}`} value={v[k]} onChange={(e) => { set({ ...v, [k]: e.target.value }); setNote(null) }} {...more} /></span>
  return (
    <form role="row" className="row" onSubmit={async (e) => {
      e.preventDefault()
      const [price, deposit] = [Math.round(+v.price * 100), Math.round(+v.deposit * 100)]
      if (deposit > price) return setNote('bad_amount')
      try { await repo.saveService({ id: s.id, minutes: +v.minutes, price, deposit, version: s.version }); setNote('saved') } catch (x) { setNote(why(x)) }
    }}>
      <strong role="cell">{s.name[lang]}</strong>
      {box('minutes', t.minutes, { min: step, step, max: 480 })}{box('price', t.price)}{box('deposit', t.depositWord)}
      <span role="cell"><button className="go small" disabled={!dirty}>{t.save}</button></span>
      <span role="status" className={`said ${note && note !== 'saved' ? 'bad' : 'soft'}`}>{note === 'saved' && !dirty ? t.saved : note && note !== 'saved' ? t.problem[note] : ''}</span>
    </form>
  )
}
