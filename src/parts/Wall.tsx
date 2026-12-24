import { AnimatePresence, motion, useMotionValue } from 'motion/react'
import { useEffect } from 'react'
import type { Hook as HookData } from '../data/rules'
import type { Person } from '../data/types'
import { still, swing } from '../lib/motion'
import { stamp } from '../lib/time'
import { useSay } from '../lib/words'
import { Fob, Hook } from './Fob'

/** Lifting one key off a rail shakes the ones around it. */
const rail = new EventTarget()
export const rattle = (i: number, hard = 1) => rail.dispatchEvent(new CustomEvent('rattle', { detail: { i, hard } }))

const lean = [-2.5, 1.8, -1, 2.6, 1, -1.8, 2, -0.8]

/** `deep` is how many keys hang in front of this one on the same hook. */
function Hanging({ i, tone, label, name, hidden, deep }: { i: number; tone: number; label: string; name?: string; hidden: boolean; deep: number }) {
  const rest = lean[(i * 5) % 8] + (deep && (deep === 1 ? 15 : -15))
  const r = useMotionValue(rest)
  useEffect(() => {
    if (!hidden) swing(r, i % 2 ? 60 : -60, rest)
    const f = (e: Event) => {
      const { i: from, hard } = (e as CustomEvent).detail
      const d = Math.abs((from % 4) - (i % 4)) + Math.abs(((from / 4) | 0) - ((i / 4) | 0)) * 2.2
      if (d < 4 && d > 0) setTimeout(() => swing(r, ((from % 4 < i % 4 ? -1 : 1) * 230 * hard) / d, rest), d * 28)
    }
    rail.addEventListener('rattle', f)
    return () => rail.removeEventListener('rattle', f)
  }, [r, i, rest, hidden])
  return (
    <motion.div className="hang" style={{ rotate: r, visibility: hidden ? 'hidden' : undefined, zIndex: 3 - deep }} onHoverStart={() => swing(r, 70, rest)}
      initial={still() ? false : { y: -16, opacity: 0 }} animate={{ y: 0, opacity: 1 }} exit={still() ? { opacity: 0 } : { y: -26, opacity: 0, transition: { duration: 0.16 } }}
      transition={{ type: 'spring', stiffness: 480, damping: 26, delay: still() ? 0 : i * 0.012, opacity: { duration: 0.08, delay: i * 0.012 } }}>
      <Fob tone={tone} label={label} name={name} keyed={!deep} />
    </motion.div>
  )
}

export function Wall({ hooks, people, dayKey, away, onTake }: {
  hooks: HookData[]; people: Person[]; dayKey: string
  /** The hook whose key is in someone's hand, or on its way back. */
  away: { at: number; who: string } | null
  onTake(at: number, person: Person, i: number, seat: Element): void
}) {
  const { t, lang } = useSay()
  return (
    <ul className="wall" key={dayKey}>
      {hooks.map((h, i) => {
        // Everyone who is free has a key on the hook. They take turns in front, so nobody's hide everybody else's.
        const keys = people.map((_, n) => people[(n + i) % people.length]).filter((p) => h.free.includes(p.id) || (h.at === away?.at && p.id === away?.who))
        const person = keys.find((p) => p.id !== (h.at === away?.at ? away?.who : ''))
        const label = stamp(h.minute)
        return (
          <li key={h.minute} data-hook={h.at ?? ''}>
            <Hook />
            {!person && <span className="gone">{label}<span className="sr">. {t.noKey(label)}</span></span>}
            <button className="seat" disabled={!person} hidden={!keys.length} aria-label={person && t.takeKey(label, person.name[lang])}
              onClick={(e) => person && onTake(h.at!, person, i, e.currentTarget)}>
              <AnimatePresence>
                {keys.map((p, deep) => <Hanging key={p.id} i={i} deep={deep} tone={p.tone} label={label} name={people.length > 1 ? p.name[lang] : undefined} hidden={h.at === away?.at && p.id === away?.who} />)}
              </AnimatePresence>
            </button>
          </li>
        )
      })}
    </ul>
  )
}
