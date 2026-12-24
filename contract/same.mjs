import { readFileSync, writeFileSync } from 'node:fs'

/** JSON a person can read in a diff: whatever fits on a line stays on one. */
const lay = (v, pad = '') => {
  const flat = JSON.stringify(v)
  if (v === null || typeof v !== 'object' || pad.length + flat.length <= 150) return flat
  const list = Array.isArray(v), deep = pad + '  '
  const rows = list ? v.map((x) => deep + lay(x, deep)) : Object.entries(v).map(([k, x]) => `${deep}${JSON.stringify(k)}: ${lay(x, deep)}`)
  return `${list ? '[' : '{'}\n${rows.join(',\n')}\n${pad}${list ? ']' : '}'}`
}

/** Compares a file in this folder with what the code says today. `npm run contract` writes it instead. */
export function same(name, value) {
  const file = new URL(`./${name}.json`, import.meta.url), now = lay(value) + '\n'
  if (process.env.CONTRACT === 'write') return writeFileSync(file, now)
  let kept = ''
  try { kept = readFileSync(file, 'utf8').replaceAll('\r\n', '\n') } catch { /* not written yet */ }
  if (kept === now) return
  const [a, b] = [kept.split('\n'), now.split('\n')], at = b.findIndex((line, i) => line !== a[i])
  throw new Error(`contract/${name}.json is old, from line ${at + 1}.
  in the file: ${a[at]?.trim()}
  the code:    ${b[at]?.trim()}
The phone app reads this file. If you meant the change: npm run contract, then flutter test in app/, and commit both.`)
}
