import { animate, type MotionValue } from 'motion/react'

export const still = () => matchMedia('(prefers-reduced-motion: reduce)').matches

/** Something heavy carried by hand. */
export const carry = { type: 'spring', stiffness: 95, damping: 18, mass: 1 } as const
/** Everyday moves: there before you wait for it. */
export const quick = { type: 'spring', stiffness: 520, damping: 40 } as const
/** Paper sliding in under a hand. */
export const slide = { type: 'spring', stiffness: 300, damping: 34 } as const

/** Pushes something that hangs, and lets it settle. */
export const swing = (r: MotionValue<number>, push: number, rest = 0) =>
  still() ? undefined : animate(r, rest, { type: 'spring', stiffness: 62, damping: 3.4, velocity: push, restDelta: 0.05, restSpeed: 0.5 })
