import type { Repo } from './types'
import { demoRepo } from './demo'

const { VITE_SUPABASE_URL: url, VITE_SUPABASE_PUBLISHABLE_KEY: key, VITE_SHOP: slug = 'naseem' } = import.meta.env

export const demo = url || key ? null : demoRepo()
/** Demo data until there's an address and a key. With only one of them it stops, and shows no invented times. The Supabase client is only downloaded when it's needed. */
export const repo: Repo = demo ?? (await import('./supabase')).supabaseRepo(url, key, slug)
