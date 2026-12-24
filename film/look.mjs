// Quick stills while building. node film/look.mjs <url> [set]
import { mkdirSync } from 'node:fs'
import { chromium } from 'playwright-core'
const [url, only] = process.argv.slice(2)
mkdirSync('shots', { recursive: true })
const b = await chromium.launch({ executablePath: process.env.CHROME ?? 'C:/Program Files/Google/Chrome/Application/chrome.exe' })
const run = async (name, viewport, to, f, lang) => {
  if (only && !only.split(',').includes(name)) return
  const c = await b.newContext({ viewport, deviceScaleFactor: 1 })
  await c.clock.install({ time: new Date('2027-01-12T09:19:00Z') })
  if (lang) await c.addInitScript((l) => { localStorage.setItem('holdwell-lang-book', l); localStorage.setItem('holdwell-lang-desk', l) }, lang)
  const p = await c.newPage()
  p.setDefaultTimeout(4000)
  p.on('console', (m) => m.type() === 'error' && console.log(name, 'console:', m.text()))
  p.on('pageerror', (e) => console.log(name, 'error:', e.message))
  await p.goto(url + to)
  await p.waitForTimeout(1500)
  try { await f(p, (s, o) => p.screenshot({ path: `shots/${name}_${s}.png`, ...o })) } catch (e) { console.log(name, e.message.slice(0, 600)); await p.screenshot({ path: `shots/${name}_FAIL.png` }) }
  await c.close()
}
const wide = { width: 1440, height: 900 }, phone = { width: 390, height: 844 }
const key = (p, t) => p.getByRole('button', { name: new RegExp(`(Take the|خد مفتاح) ${t}`) })
const book = async (p, s) => {
  await s('wall')
  await key(p, '3:00').click()
  for (const ms of [90, 110, 160]) { await p.waitForTimeout(ms); await s('fly' + ms) }
  await p.waitForTimeout(1300); await s('held')
  await p.locator('input[autocomplete=name]').fill('Mariam Hassan'); await p.locator('.mine .go').click()
  await p.waitForTimeout(180); await s('cut'); await p.waitForTimeout(420); await s('turn'); await p.waitForTimeout(1800); await s('yours')
  await p.locator('.mine .go').click(); await p.waitForTimeout(900); await s('after')
  await p.locator('.bar .text').nth(1).click(); await p.waitForTimeout(700); await s('mine')
  await p.locator('.list li .text').click(); await p.waitForTimeout(200); await s('sure')
  await p.locator('.sure .go').click(); await p.waitForTimeout(350); await s('back1'); await p.waitForTimeout(1500); await s('back2')
}
await Promise.all([
  run('w', wide, '#/book', book),
  run('p', phone, '#/book', book),
  run('ar', phone, '#/book', book, 'ar'),
  run('war', wide, '#/book', async (p, s) => { await s('wall'); await key(p, '3:00').click(); await p.waitForTimeout(1500); await s('held') }, 'ar'),
  run('d', wide, '#/desk', async (p, s) => {
    await s('board')
    await p.locator('.slip.booked').last().click(); await p.waitForTimeout(500); await s('one'); await p.keyboard.press('Escape')
    await p.locator('.spare').nth(3).click(); await p.waitForTimeout(500); await s('spare')
    await p.goto(url + '#/desk/deposits'); await p.waitForTimeout(500); await s('deposits')
    await p.goto(url + '#/desk/rules'); await p.waitForTimeout(500); await s('rules')
  }),
  run('dp', phone, '#/desk', async (p, s) => { await s('board', { fullPage: true }); await p.goto(url + '#/desk/rules'); await p.waitForTimeout(400); await s('rules'); await p.goto(url + '#/desk/deposits'); await p.waitForTimeout(400); await s('deposits') }),
  run('b', wide, '', async (p, s) => { await p.waitForTimeout(1200); await s('both', { fullPage: true }) }),
])
await b.close()
