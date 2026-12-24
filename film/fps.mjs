// Measures the moment the key is taken and paid for, on a production build.  node film/fps.mjs [url]
import { chromium } from 'playwright-core'
const url = process.argv[2] ?? 'http://localhost:4173/'
const browser = await chromium.launch({ headless: false, executablePath: process.env.CHROME ?? 'C:/Program Files/Google/Chrome/Application/chrome.exe', args: ['--window-size=1300,950'] })
for (const [name, viewport, slow] of [['desktop', { width: 1280, height: 860 }, 1], ['phone', { width: 390, height: 844 }, 1], ['phone, processor 4x slower', { width: 390, height: 844 }, 4]]) {
  const c = await browser.newContext({ viewport }), p = await c.newPage()
  if (slow > 1) await (await c.newCDPSession(p)).send('Emulation.setCPUThrottlingRate', { rate: slow })
  await p.goto(url + '#/book'); await p.waitForTimeout(1500)
  await p.evaluate(() => { window.gaps = []; let last; const f = (t) => { if (last) gaps.push(t - last); last = t; requestAnimationFrame(f) }; requestAnimationFrame(f) })
  const say = async (what) => { const g = (await p.evaluate(() => gaps.splice(0))).sort((a, b) => a - b); console.log(`${name}, ${what}: ${(1000 * g.length / g.reduce((a, b) => a + b)).toFixed(0)} fps, 95% of frames under ${g[(g.length * 0.95) | 0].toFixed(1)} ms, longest ${g.at(-1).toFixed(1)} ms`) }
  await p.evaluate(() => { gaps.length = 0 }); await p.locator('.seat:enabled').nth(1).click(); await p.waitForTimeout(1600); await say('taking')
  await p.locator('input').filter({ visible: true }).locator('xpath=self::*[@autocomplete="name"]').fill('Mariam'); await p.evaluate(() => { gaps.length = 0 }); await p.locator('.mine .go').click(); await p.waitForTimeout(1600); await say('paying')
  await c.close()
}
await browser.close()
