import { animate, motion, useMotionValue, useAnimationFrame } from 'motion/react'
import { useCallback, useLayoutEffect, useRef, useState } from 'react'
import { carry, still, swing } from '../lib/motion'
import { Fob, RING, W } from './Fob'

export interface Cargo { tone: number; label: string; name?: string }
type Spot = { x: number; y: number; s: number }

/** Where a seat's ring is on the screen, and how big a fob is there. */
const spot = (el: Element): Spot => {
  const r = el.getBoundingClientRect()
  return { x: r.left + r.width / 2, y: r.top + (r.width / W) * RING, s: r.width / W }
}

/** Carries one fob between two seats. Sending it somewhere else on the way turns it round where it is. */
export function useFlight() {
  const x = useMotionValue(0), y = useMotionValue(0), s = useMotionValue(1), r = useMotionValue(0)
  const [cargo, setCargo] = useState<Cargo | null>(null)
  const run = useRef<{ stop(): void } | null>(null)
  const flying = useRef(false)

  const fly = useCallback(async (what: Cargo, from: Element | null, to: () => Element | null) => {
    if (!flying.current && from) { const a = spot(from); x.jump(a.x); y.jump(a.y); s.jump(a.s); r.jump(0) }
    run.current?.stop()
    if (still() || (!from && !flying.current)) { setCargo(null); return true }
    flying.current = true
    setCargo(what)
    // The seat it's going to may only exist once the panel has been drawn.
    let seat = to()
    for (let i = 0; !seat && i < 20; i++) { await new Promise(requestAnimationFrame); seat = to() }
    if (!seat) { flying.current = false; setCargo(null); return true }
    const a = { x: x.get(), y: y.get(), s: s.get() }
    const arc = Math.min(90, 24 + Math.hypot(spot(seat).x - a.x, spot(seat).y - a.y) * 0.12)
    let last = a.x, lean = r.get()
    return new Promise<boolean>((done) => {
      const go = animate(0, 1, {
        ...carry, restDelta: 0.002, restSpeed: 0.02,
        onUpdate(k) {
          const b = seat!.isConnected ? spot(seat!) : a // the seat may still be sliding in
          const nx = a.x + (b.x - a.x) * k
          x.set(nx); y.set(a.y + (b.y - a.y) * k - Math.sin(Math.min(1, Math.max(0, k)) * Math.PI) * arc); s.set(a.s + (b.s - a.s) * k)
          // It trails behind the hand that carries it.
          lean += (Math.max(-34, Math.min(34, (nx - last) * 2.1)) - lean) * 0.18
          last = nx
          r.set(lean)
        },
        onComplete() { flying.current = false; setCargo(null); done(true) },
      })
      run.current = { stop() { go.stop(); done(false) } }
    })
  }, [x, y, s, r])

  /** Up off the hook straight away, while the answer is still on its way. */
  const lift = useCallback((what: Cargo, from: Element) => {
    if (still()) return
    const a = spot(from)
    run.current?.stop()
    x.jump(a.x); y.jump(a.y); s.jump(a.s); r.jump(0)
    flying.current = true
    setCargo(what)
    const up = animate(y, a.y - 14, { type: 'spring', stiffness: 500, damping: 26 }), tip = animate(r, -9, { type: 'spring', stiffness: 300, damping: 12 })
    run.current = { stop() { up.stop(); tip.stop() } }
  }, [x, y, s, r])
  const drop = useCallback(() => { run.current?.stop(); flying.current = false; setCargo(null) }, [])

  const layer = cargo && (
    <motion.div className="flight" style={{ x, y, scale: s, rotate: r }}><Fob {...cargo} keyed /></motion.div>
  )
  /** The ring of the fob in the air, for the cord. */
  const ring = useCallback(() => (flying.current ? { x: x.get(), y: y.get() } : null), [x, y])
  return { fly, lift, drop, layer, ring, busy: !!cargo }
}

/** Ties a held key to its hook. Cutting it lets it spring back to the wall. */
export function Cord({ hook, seat, ring, cut }: { hook: () => Element | null; seat: () => Element | null; ring: () => { x: number; y: number } | null; cut: boolean }) {
  const path = useRef<SVGPathElement>(null)
  const end = useRef(1)
  const sag = useRef({ v: 0, at: 120 })
  useLayoutEffect(() => {
    if (!cut) { end.current = 1; return }
    const a = animate(1, 0, { duration: still() ? 0 : 0.42, ease: [0.5, 0, 0.9, 0.4], onUpdate: (v) => { end.current = v } })
    return () => a.stop()
  }, [cut])
  useAnimationFrame((_, ms) => {
    const p = path.current, h = hook(), s = seat()
    if (!p) return
    const b = ring() ?? (s && spot(s))
    if (!h || !b || end.current <= 0.01) { p.setAttribute('d', ''); return }
    const a = spot(h), k = end.current
    const e = { x: a.x + (b.x - a.x) * k, y: a.y + (b.y - a.y) * k }
    const far = Math.hypot(e.x - a.x, e.y - a.y)
    // Slack hangs lower the closer the two ends are, and bobs when they move.
    const dt = Math.min(ms, 32) / 1000, c = sag.current
    c.v += ((Math.max(30, 190 - far * 0.2) - c.at) * 70 - c.v * 6) * dt
    c.at += c.v * dt
    const wave = cut ? Math.sin(k * 16) * 50 * k : 0
    p.setAttribute('d', `M${a.x} ${a.y}Q${(a.x + e.x) / 2 + wave} ${Math.max(a.y, e.y) + c.at * k} ${e.x} ${e.y}`)
  })
  return <svg className="cord" aria-hidden="true"><path ref={path} fill="none" stroke="#2b1b33" strokeWidth="2.500" strokeLinecap="round" /></svg>
}

/** A fob that hangs still until something pushes it. */
export function useSwing(rest = 0) {
  const r = useMotionValue(rest)
  const push = useCallback((v: number) => { swing(r, v, rest) }, [r, rest])
  return [r, push] as const
}
