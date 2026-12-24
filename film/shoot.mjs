// Films the app one frame at a time on a clock that only moves when told to,
// so the footage is a true 60 frames a second however long a frame takes.
//   npm run build && npm run preview &   node film/shoot.mjs http://localhost:4173/ [set]
import { spawn } from 'node:child_process'
import { mkdirSync } from 'node:fs'
import { chromium } from 'playwright-core'

const url = process.argv[2] ?? 'http://localhost:4173/'
const only = process.argv[3]?.split(',')
const out = process.env.FOOTAGE ?? 'footage'
mkdirSync(out, { recursive: true })
const browser = await chromium.launch({
  executablePath: process.env.CHROME ?? 'C:/Program Files/Google/Chrome/Application/chrome.exe',
  args: ['--use-angle=d3d11', '--font-render-hinting=none'],
})
const FRAME = 1000 / 60
const START = new Date('2027-01-12T09:19:00Z')

async function set(name, { width, height, dpr, touch }, play) {
  if (only && !only.includes(name)) return
  const context = await browser.newContext({ viewport: { width, height }, deviceScaleFactor: dpr, hasTouch: !!touch })
  await context.clock.install({ time: START })
  const page = await context.newPage()
  page.setDefaultTimeout(6000)
  page.on('pageerror', (e) => console.log(name, 'error', e.message))
  let ready = false
  const load = async (hash, lang) => {
    ready = false
    await page.goto('about:blank')
    await page.goto(url + hash)
    if (lang) { await page.evaluate((l) => localStorage.setItem('holdwell-lang-book', l), lang); await page.reload() }
    await page.evaluate((touch) => {
      const c = document.createElement('div')
      c.style.cssText = 'position:fixed;left:0;top:0;z-index:99;pointer-events:none;will-change:transform;direction:ltr'
      c.innerHTML = touch
        ? '<div style="width:48px;height:48px;margin:-24px;border-radius:50%;background:#2b1b3338;border:1.5px solid #2b1b3380"></div>'
        : '<svg width="30" height="36" viewBox="0 0 30 36"><path d="M5 5v26l7-6 5 11 5-2.4-5-10.6h9z" fill="#2b1b33" opacity=".18"/><path d="M3 2v26l7-6 5 11 5-2.4-5-10.6h9z" fill="#2b1b33" stroke="#fff" stroke-width="2.2" stroke-linejoin="round"/></svg>'
      document.body.append(c)
      const seen = new Map()
      const over = new WeakSet() // one that fills forwards is still listed once it has ended
      // CSS transitions run on the compositor's own clock. Hold each by hand.
      window.__step = (ms, x, y, on) => {
        for (const a of document.getAnimations()) {
          if (over.has(a)) continue
          if (!seen.has(a)) { a.pause(); seen.set(a, 0) }
          const t = seen.get(a) + ms
          seen.set(a, t)
          const end = a.effect.getComputedTiming().endTime
          if (t >= end) { a.finish(); seen.delete(a); over.add(a) } else a.currentTime = t
        }
        c.style.transform = `translate(${x}px,${y}px)`
        c.style.opacity = on ? 1 : 0
      }
    }, touch)
    ready = true
  }

  let ff = null
  let mouse = [width * 0.6, height * 0.62]
  let on = !touch
  let speed = 1, clip // slow motion, and a close-up
  const frame = async () => {
    await page.clock.runFor(FRAME * speed)
    if (ready) await page.evaluate(([ms, x, y, on]) => window.__step(ms, x, y, on), [FRAME * speed, ...mouse, on])
    if (!ff) return
    const jpg = await page.screenshot({ type: 'jpeg', quality: 96, clip })
    if (!ff.stdin.write(jpg)) await new Promise((r) => ff.stdin.once('drain', r))
  }
  const hold = async (s) => { for (let i = 0; i < Math.round(s * 60); i++) await frame() }
  const roll = async (shot, f) => {
    ff = spawn(process.env.FFMPEG ?? 'ffmpeg', ['-v', 'error', '-y', '-f', 'image2pipe', '-c:v', 'mjpeg', '-r', '60', '-i', '-', '-c:v', 'libx264', '-preset', 'veryfast', '-crf', '13', '-g', '15', '-pix_fmt', 'yuv420p', '-vf', 'scale=trunc(iw/2)*2:trunc(ih/2)*2', `${out}/${name}_${shot}.mp4`], { stdio: ['pipe', 'inherit', 'inherit'] })
    const done = new Promise((r) => ff.once('close', r))
    let n = 0
    const from = Date.now(), marks = []
    const mark = async (what) => { marks.push(`${what} at ${((await page.evaluate(() => performance.now()) - zero) / 1000).toFixed(2)}`) }
    const zero = await page.evaluate(() => performance.now())
    await f(mark)
    n = (await page.evaluate(() => performance.now()) - zero) / 1000
    ff.stdin.end()
    ff = null
    await done
    console.log(`${name}_${shot}: ${n.toFixed(2)} s, ${marks.join(', ')} (${((Date.now() - from) / 1000) | 0} s to film)`)
  }
  const ease = (t) => (t < 0.5 ? 4 * t ** 3 : 1 - (-2 * t + 2) ** 3 / 2)
  const glide = async (x, y, s) => {
    const [a, b] = mouse
    const n = Math.round(s * 60)
    for (let i = 1; i <= n; i++) {
      const k = ease(i / n)
      mouse = [a + (x - a) * k, b + (y - b) * k + Math.sin(k * Math.PI) * -18]
      await page.mouse.move(...mouse)
      await frame()
    }
  }
  const mid = async (l) => { const b = await l.boundingBox(); return [b.x + b.width / 2, b.y + b.height * 0.55] }
  const press = async (s = 0.08) => { await page.mouse.down(); await hold(s); await page.mouse.up() }
  /** Goes to something and clicks it, or touches it. */
  const click = async (l, s = 0.5) => {
    const p = await mid(l)
    if (touch) { mouse = p; on = true; await page.mouse.move(...p); await hold(0.08); await press(); on = false } else { await glide(...p, s); await press() }
    await page.evaluate(() => new Promise((r) => { const m = new MessageChannel(); m.port1.onmessage = r; m.port2.postMessage(0) }))
  }
  const type = async (l, text, each = 3) => {
    await l.focus()
    for (const c of text) { await page.keyboard.type(c); for (let i = 0; i < each; i++) await frame() }
  }
  const key = (t) => page.locator(`.seat[aria-label*=" ${t} "]`)
  const day = (n) => page.locator('.days button', { hasText: String(n) })
  try {
    await page.clock.pauseAt(new Date(START.getTime() + 5000))
    await play({ context, page, load, roll, hold, glide, mid, click, type, key, day, slow: (s, c) => { speed = s; clip = c }, away: () => { on = false }, at: (x, y) => { mouse = [x, y]; on = true } })
  } catch (e) { console.log(name, 'FAILED', e.message.slice(0, 500)); await page.screenshot({ path: `${out}/${name}_FAILED.png` }) }
  await context.close()
}

const wide = { width: 1440, height: 900, dpr: 1.5 }
const close = { ...wide, dpr: 2 }
const phone = { width: 390, height: 844, dpr: 2.5, touch: true }
const go = '.mine .go'

await Promise.all([
  set('wall', wide, async ({ page, load, roll, hold, click, day, at }) => {
    await load('#/book'); at(700, 560); await hold(1)
    await roll('days', async (mark) => { await hold(0.3); await click(day(14), 0.6); await mark('thursday'); await hold(1.3); await click(day(16), 0.4); await mark('saturday'); await hold(1.5) })
  }),
  set('key', close, async ({ page, load, roll, hold, click, type, key, day, at }) => {
    await load('#/book'); await hold(0.4); await day(14).click(); await hold(1.6); at(1180, 640)
    await roll('take', async (mark) => { await hold(0.3); await click(key('3:00'), 0.7); await mark('lift'); await hold(2.6) })
    await type(page.locator('input[autocomplete=name]'), 'Mariam Hassan', 1); await hold(0.4)
    await roll('pay', async (mark) => { await hold(0.3); await click(page.locator(go), 0.6); await mark('cut'); await hold(4) })
    await click(page.locator(go), 0.3); await hold(0.8)
    await click(page.locator('.bar .text').nth(1), 0.3); await hold(0.8)
    await page.locator('.list li .text').click(); await hold(0.5)
    await roll('back', async (mark) => { await hold(0.6); await click(page.locator('.sure .go'), 0.6); await mark('off'); await hold(2.8) })
  }),
  set('close', { ...wide, dpr: 3 }, async ({ page, load, roll, hold, click, type, key, day, at, slow }) => {
    await load('#/book'); await hold(0.4); await day(14).click(); await hold(1.6); at(700, 640)
    await click(key('3:00'), 0.3); await hold(2)
    await type(page.locator('input[autocomplete=name]'), 'Mariam Hassan', 1); await hold(0.4)
    slow(0.5, { x: 0, y: 0, width: 640, height: 360 })
    await roll('pay', async (mark) => { await hold(1); await page.locator('.mine .go').dispatchEvent('click'); await mark('cut'); await hold(5) })
  }),
  set('desk', wide, async ({ context, page, load, roll, hold, click, away, at }) => {
    const them = await context.newPage()
    await them.goto(url + '#/book')
    await page.bringToFront()
    await load('#/desk'); away(); await hold(0.4)
    for (let i = 0; i < 2; i++) { await page.locator('.step button').nth(1).click(); await hold(0.5) }
    // Someone at home, whose page never gets filmed. Its clock is this one's too, so time passes between frames.
    const press = async (sel, ms) => { await them.locator(sel).first().dispatchEvent('click'); await them.clock.runFor(ms) }
    await them.clock.runFor(1500); await press('.days button:nth-child(3)', 500); await press('.people button:nth-child(2)', 500)
    await roll('lands', async () => {
      await hold(1)
      // Between two frames, so the desk sees one arrival.
      await press('.seat[aria-label*=" 3:00 "]', 400)
      await them.locator('input[autocomplete=name]').fill('Mariam Hassan'); await press(go, 30)
      await hold(2.4)
    })
    at(900, 700)
    await roll('open', async (mark) => { await click(page.locator('.slip.booked', { hasText: 'Mariam' }), 0.6); await mark('tray'); await hold(1.6) })
    await page.keyboard.press('Escape'); await hold(0.6)
    await roll('days', async () => { await hold(0.2); await click(page.locator('.step button').nth(1), 0.4); await hold(1); await page.mouse.down(); await page.mouse.up(); await hold(1.4) })
    await load('#/desk/deposits'); away(); await hold(0.6)
    await them.clock.runFor(1500); await press(go, 900); await press('.bar .text:nth-child(2)', 900); await press('.list li .text', 300)
    await roll('deposits', async () => { await hold(0.5); await press('.sure .go', 60); await hold(2.2) })
  }),
  set('phone', phone, async ({ page, load, roll, hold, click, type, key, day }) => {
    await load('#/book'); await hold(0.4); await day(14).click(); await hold(1.6)
    await roll('take', async (mark) => { await hold(0.4); await click(key('3:00')); await mark('lift'); await hold(2.4) })
    await type(page.locator('input[autocomplete=name]'), 'Mariam Hassan', 1); await hold(0.4)
    await roll('pay', async (mark) => { await hold(0.4); await click(page.locator(go)); await mark('cut'); await hold(3) })
    await click(page.locator(go)); await hold(0.8); await click(page.locator('.bar .text').nth(1)); await hold(1)
    await page.locator('.list li .text').click(); await hold(0.4)
    await roll('back', async (mark) => { await hold(0.5); await click(page.locator('.sure .go')); await mark('off'); await hold(2.6) })
  }),
  set('arabic', phone, async ({ load, roll, hold, click, key, day }) => {
    await load('#/book', 'ar'); await hold(0.4); await day(14).click(); await hold(1.6)
    await roll('take', async (mark) => { await hold(0.4); await click(key('4:00').or(key('4:30')).first()); await mark('lift'); await hold(2.4) })
  }),
  set('arabicdesk', wide, async ({ load, roll, hold, day, page, away, click, at }) => {
    await load('#/book', 'ar'); at(500, 600); await hold(1)
    await roll('days', async () => { await hold(0.2); await click(day(14), 0.5); await hold(1.8) })
  }),
])
await browser.close()
