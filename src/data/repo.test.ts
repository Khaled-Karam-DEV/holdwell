import { afterEach, expect, test, vi } from 'vitest'

vi.stubGlobal('BroadcastChannel', class { postMessage() {} })
vi.stubGlobal('localStorage', { getItem: () => null, setItem() {}, removeItem() {} })
afterEach(() => { vi.unstubAllEnvs(); vi.resetModules() })

const build = (url: string, key: string) => {
  vi.stubEnv('VITE_SUPABASE_URL', url)
  vi.stubEnv('VITE_SUPABASE_PUBLISHABLE_KEY', key)
  return import('./repo')
}

test('only a build with neither an address nor a key is the demo', async () => {
  expect((await build('', '')).demo).not.toBeNull()
})

test.each([['https://abc.supabase.co', ''], ['', 'made-up']])('half a setup stops at the start: "%s" "%s"', async (url, key) => {
  await expect(build(url, key)).rejects.toThrow(/required/)
})
