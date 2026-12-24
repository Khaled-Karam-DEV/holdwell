import { useCallback, useEffect, useRef, useState, useSyncExternalStore } from 'react'
import { repo } from '../data/repo'
import { Refused, type Problem } from '../data/types'

/** The time, for countdowns and the line that says now. */
export function useNow(every = 1000) {
  const [now, set] = useState(Date.now)
  useEffect(() => { const t = setInterval(() => set(Date.now()), every); return () => clearInterval(t) }, [every])
  return now
}

/** Loads something, and loads it again when the board changes. An older answer never lands on a newer one. */
export function useLive<V>(load: () => Promise<V>, on: unknown[]) {
  const [state, set] = useState<{ value?: V; failed?: Problem }>({})
  const turn = useRef(0)
  const again = useCallback(async () => {
    const mine = ++turn.current
    try { const value = await load(); if (mine === turn.current) set({ value }) }
    catch (e) { if (mine === turn.current) set((s) => ({ ...s, failed: why(e) })) }
  // eslint-disable-next-line react-hooks/exhaustive-deps
  }, on)
  useEffect(() => { void again(); return repo.watch(() => void again()) }, [again])
  return { ...state, again }
}

export const why = (e: unknown): Problem => (e instanceof Refused ? e.why : 'offline')

const media = (q: string) => {
  const m = matchMedia(q)
  return [(f: () => void) => { m.addEventListener('change', f); return () => m.removeEventListener('change', f) }, () => m.matches] as const
}
const narrow = media('(max-width: 899px)')
export const useNarrow = () => useSyncExternalStore(...narrow)

const net = (f: () => void) => { addEventListener('online', f); addEventListener('offline', f); return () => { removeEventListener('online', f); removeEventListener('offline', f) } }
export const useOnline = () => useSyncExternalStore(net, () => navigator.onLine)

const hash = (f: () => void) => { addEventListener('hashchange', f); return () => removeEventListener('hashchange', f) }
export const useRoute = () => useSyncExternalStore(hash, () => location.hash.replace(/^#\/?/, ''))
