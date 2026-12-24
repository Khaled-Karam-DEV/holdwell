// Tries to break the interface in a real browser.  node film/check.mjs [url]
import assert from 'node:assert/strict'
import { chromium } from 'playwright-core'
const url = process.argv[2] ?? 'http://localhost:4173/'
const browser = await chromium.launch({ executablePath: process.env.CHROME ?? 'C:/Program Files/Google/Chrome/Application/chrome.exe' })
const NOON = new Date('2027-01-12T09:19:00Z')
let bad = 0
const test = (name, o, f) => [name, async () => {
  const c = await browser.newContext({ viewport: { width: 1280, height: 860 }, ...o })
  // Only the date moves. A whole fake clock runs ahead of the browser's own animations in every page after the first.
  await c.addInitScript((noon) => {
    const Real = Date
    let ahead = noon - Real.now()
    window.skip = (ms) => { ahead += ms }
    window.Date = class extends Real { constructor(...a) { super(...(a.length ? a : [Real.now() + ahead])) } static now() { return Real.now() + ahead } }
  }, NOON.getTime())
  const errors = []
  const open = async (to) => { const p = await c.newPage(); p.setDefaultTimeout(5000); p.on('load', () => { if (p.seen) console.log('     reloaded during:', name); p.seen = true }); p.on('pageerror', (e) => errors.push(e.message)); p.on('console', (m) => m.type() === 'error' && errors.push(m.text())); await p.goto(url + to); await p.waitForTimeout(700); return p }
  try { await f(open, c); assert.deepEqual(errors, []); console.log('ok  ', name) } catch (e) { bad++; console.log('FAIL', name, '\n    ', e.message.slice(0, 700)) }
  await c.close()
}]
const key = (p, t) => p.getByRole('button', { name: new RegExp(`^Take the ${t} key`) })
const held = (p) => p.locator('.mine.held')
const book = async (p, t, name = 'Mariam Hassan') => { await key(p, t).click(); await p.getByLabel('Your name').fill(name); await p.waitForTimeout(700); await p.locator('.mine .go').click(); await p.getByText(`${t} is yours`).waitFor() }
const saved = (p) => p.evaluate(() => new Promise((done) => { indexedDB.open('holdwell').onsuccess = (e) => { e.target.result.transaction('it').objectStore('it').get(0).onsuccess = (g) => done(g.target.result.bookings.filter((b) => b.madeAt > Date.now() - 6e5)) } }))
const phone = { viewport: { width: 390, height: 844 }, hasTouch: true }

/** Anything wider than the page, or text cut off inside its own box. */
const spill = (p) => p.evaluate(() => {
  const out = []
  const w = document.documentElement.clientWidth
  if (document.documentElement.scrollWidth > w) out.push(`page ${document.documentElement.scrollWidth} > ${w}`)
  for (const el of document.querySelectorAll('h1,h2,p,a,button,strong,small,label,b,dt,dd,legend')) {
    const r = el.getBoundingClientRect()
    if (!r.width || el.closest('.days,.sr,svg,.spare,[hidden]') || el.classList.contains('sr') || getComputedStyle(el).visibility === 'hidden') continue
    if (r.right > w + 1 || r.left < -1) out.push(`off the side: ${el.textContent.slice(0, 30)}`)
    if (el.scrollWidth > el.clientWidth + 2 && getComputedStyle(el).overflowX !== 'visible') out.push(`cut off: ${el.className} ${el.textContent.slice(0, 30)}`)
  }
  return [...new Set(out)]
})

const widths = (list, lang) => test(`${lang}: nothing spills at ${list.join(', ')}`, {}, async (open, c) => {
  await c.addInitScript((l) => { for (const s of ['book', 'desk', 'both']) localStorage.setItem(`holdwell-lang-${s}`, l) }, lang)
  for (const width of list) {
    for (const to of ['', '#/book', '#/desk', '#/desk/deposits', '#/desk/rules']) {
      const p = await open(to)
      await p.setViewportSize({ width, height: 800 }); await p.waitForTimeout(250)
      const found = await spill(p)
      if (to === '#/book') {
        await p.locator('.seat:enabled').first().click(); await p.waitForTimeout(700); found.push(...await spill(p))
        if (!await p.locator('.mine .go').waitFor({ timeout: 4000 }).then(() => 1, () => 0)) found.push('no pay button')
        await p.locator('.mine > .text').click(); await p.waitForTimeout(500)
      }
      if (to === '#/desk') { await p.locator('.slip.booked').first().click(); await p.waitForTimeout(500); found.push(...await spill(p)); await p.keyboard.press('Escape'); await p.waitForTimeout(400); await p.locator('.spare').first().click(); await p.locator('.spare button').first().click({ timeout: 300 }).catch(() => {}); await p.waitForTimeout(500); found.push(...await spill(p)) }
      assert.deepEqual(found, [], `${width} ${to || 'both'}`)
      await p.close()
    }
  }
})

const jobs = [
  widths([320, 375], 'en'), widths([600, 768], 'en'), widths([820, 1024], 'en'), widths([1280, 1440], 'en'), widths([320, 390, 1024], 'ar'),
  test('a double click takes one key', {}, async (open) => {
    const p = await open('#/book'); await key(p, '2:30').dblclick(); await p.waitForTimeout(900)
    assert.equal((await saved(p)).length, 1)
  }),
  test('five fast taps on five keys take one', phone, async (open) => {
    const p = await open('#/book')
    await p.evaluate(() => [...document.querySelectorAll('.seat:enabled')].slice(0, 5).forEach((b) => b.click()))
    await p.waitForTimeout(1200)
    assert.equal((await saved(p)).filter((b) => b.status === 'held').length, 1)
    assert.equal(await held(p).count(), 1)
  }),
  test('pressing pay twice pays once', {}, async (open) => {
    const p = await open('#/book'); await key(p, '2:30').click(); await p.getByLabel('Your name').fill('Mariam'); await p.locator('.mine .go').dblclick(); await p.waitForTimeout(600)
    assert.deepEqual((await saved(p)).map((b) => b.deposit), ['paid'])
  }),
  test('two windows race for one key and one is told why', {}, async (open) => {
    const [a, b] = [await open('#/book'), await open('#/book')]
    await Promise.all([a, b].map((p) => p.getByRole('button', { name: 'Nadia', exact: true }).click()))
    await Promise.all([a, b].map((p) => p.locator('[aria-label="Take the 3:00 key, with Nadia"]').waitFor()))
    await Promise.all([a, b].map((p) => p.evaluate(() => document.querySelector('[aria-label^="Take the 3:00"]')?.click())))
    const state = async (p) => {
      const h = await held(p).count()
      const note = (await p.locator('.note').innerText().catch(() => '')).trim()
      const bad = (await p.locator('.bad').allInnerTexts().catch(() => [])).map((s) => s.trim()).filter(Boolean).join('; ')
      const heading = (await p.locator('aside h1, aside h2').first().innerText().catch(() => '')).trim()
      const taken = note.includes('Someone took that key first')
      const text = `held=${h} h="${heading}" note="${note}"${bad ? ` alert="${bad}"` : ''}`
      return { held: h, taken, text }
    }
    const deadline = Date.now() + 5000
    while (Date.now() < deadline) {
      const [sa, sb] = await Promise.all([state(a), state(b)])
      if ((sa.held === 1 && sb.held === 0 && sb.taken) || (sb.held === 1 && sa.held === 0 && sa.taken)) break
      await a.waitForTimeout(100)
    }
    const [sa, sb] = await Promise.all([state(a), state(b)])
    const savedCount = (await saved(a)).length
    const heldCount = sa.held + sb.held
    const detail = `saved=${savedCount} held=${heldCount} | a: ${sa.text} | b: ${sb.text}`
    assert.ok((sa.held === 1 && sb.taken) || (sb.held === 1 && sa.taken), `expected one held key and one taken message (${detail})`)
    assert.equal(savedCount, 1, detail)
    assert.equal(heldCount, 1, detail)
  }),
  test('the desk sees it land, and the cancel comes back', {}, async (open) => {
    const [desk, p] = [await open('#/desk'), await open('#/book')]
    await book(p, '3:00'); await desk.getByText('Mariam Hassan').first().click()
    await desk.getByRole('button', { name: 'Cancel and return' }).click(); await desk.getByRole('button', { name: 'Cancel for Mariam Hassan?' }).click()
    await p.getByRole('button', { name: /My keys/ }).click()
    await p.getByText('Cancelled by the shop, EGP 150 returned').waitFor()
  }),
  test('putting it back mid-flight leaves nothing behind', {}, async (open) => {
    const p = await open('#/book'); await key(p, '3:00').click(); await p.waitForTimeout(160)
    await p.getByRole('button', { name: 'Put it back' }).evaluate((b) => b.click()); await p.waitForTimeout(2200)
    assert.equal(await p.locator('.flight').count(), 0); assert.equal(await p.locator('.cord').count(), 0)
    await key(p, '3:00').waitFor()
    assert.equal((await saved(p)).filter((b) => b.status === 'held').length, 0)
  }),
  test('the browser\'s Back, halfway through, loses nothing', {}, async (open) => {
    const p = await open('#/desk'); await p.goto(url + '#/book'); await p.waitForTimeout(500); await key(p, '3:00').click(); await p.waitForTimeout(500)
    await p.goBack(); await p.waitForTimeout(500); assert.equal(await p.locator('.slip.held').count(), 1)
    await p.goForward(); await p.getByText('Held for you').waitFor()
  }),
  test('taking another key puts the first one back', {}, async (open) => {
    const p = await open('#/book'); await key(p, '3:00').click(); await held(p).waitFor(); await p.waitForTimeout(900); await key(p, '5:00').click(); await p.waitForTimeout(1200)
    assert.deepEqual((await saved(p)).map((b) => b.status).sort(), ['expired', 'held'])
    await p.getByText('5:00 PM').waitFor()
  }),
  test('a reload halfway keeps the key in hand', {}, async (open) => {
    const p = await open('#/book'); await key(p, '3:00').click(); await held(p).waitFor(); p.seen = false; await p.reload(); await held(p).waitFor()
    await p.getByRole('button', { name: 'Put it back' }).click(); await key(p, '3:00').waitFor()
  }),
  test('a hold that runs out sends the key home and says so', {}, async (open) => {
    const p = await open('#/book'); await key(p, '3:00').click(); await p.waitForTimeout(900); await p.evaluate(() => window.skip(10 * 60_000))
    await p.getByText('The hold ran out').waitFor(); await p.waitForTimeout(1500); await key(p, '3:00').waitFor()
  }),
  test('hanging it back the day before returns the deposit', {}, async (open) => {
    const p = await open('#/book'); await p.getByRole('button', { name: /Thursday,? 14/ }).click(); await p.waitForTimeout(300)
    await p.locator('.seat:enabled').last().click(); await p.getByText(/deposit comes back/).last().waitFor()
    await p.getByLabel('Your name').fill('Mariam'); await p.locator('.mine .go').click(); await p.getByText('is yours').waitFor()
    await p.getByRole('button', { name: /My keys/ }).click(); await p.getByRole('button', { name: 'Hang it back' }).click(); await p.getByText('EGP 150 comes back to you').waitFor()
    await p.locator('.sure .go').click(); await p.waitForTimeout(1800); await p.getByRole('button', { name: /My keys/ }).click(); await p.getByText('EGP 150 returned').waitFor()
  }),
  test('keyboard alone, and focus goes where you are', {}, async (open) => {
    const p = await open('#/book'); await key(p, '3:00').focus(); await p.keyboard.press('Enter'); await p.waitForTimeout(900)
    assert.match(await p.evaluate(() => document.activeElement.textContent), /Held for you/)
    await p.keyboard.press('Tab'); await p.keyboard.type('Mariam'); await p.keyboard.press('Tab'); await p.keyboard.press('Tab'); await p.keyboard.press('Tab'); await p.keyboard.press('Enter')
    await p.waitForTimeout(1800); assert.match(await p.evaluate(() => document.activeElement.getAttribute('aria-label') ?? ''), /3:00/)
    const d = await open('#/desk'); await d.locator('.slip.booked').first().focus(); await d.keyboard.press('Enter'); await d.waitForTimeout(400); await d.keyboard.press('Escape'); await d.waitForTimeout(300)
    assert.ok(await d.evaluate(() => document.activeElement.classList.contains('slip')))
  }),
  test('reduced motion says the same without the travel', { reducedMotion: 'reduce' }, async (open) => {
    const p = await open('#/book'); await key(p, '3:00').click(); await p.waitForTimeout(120); assert.equal(await p.locator('.flight').count(), 0)
    await p.getByLabel('Your name').fill('Mariam'); await p.locator('.mine .go').click(); await p.getByText('3:00 is yours').waitFor(); await p.waitForTimeout(100)
    await p.getByRole('button', { name: 'Back to the wall' }).click()
  }),
  test('a name eighty letters long', phone, async (open) => {
    const p = await open('#/book'); await book(p, '3:00', 'Mariam Abdelrahman Mohamed Elsayed Hassan Mostafa Abdelaziz Ibrahim Wolfeschlegel'); await p.waitForTimeout(1200); assert.deepEqual(await spill(p), [])
    const d = await open('#/desk'); assert.deepEqual(await spill(d), [])
  }),
  test('booking by phone, taking a key down, changing a price', {}, async (open) => {
    const d = await open('#/desk'); await d.locator('.spare').nth(2).click(); await d.getByLabel('Name', { exact: true }).fill('Hoda'); await d.getByRole('button', { name: 'Hand them the key' }).click(); await d.locator('.slip', { hasText: 'Hoda' }).waitFor()
    await d.locator('.spare').nth(5).click(); await d.getByRole('button', { name: 'Take this key down' }).click(); await d.locator('.slip.blocked').click(); await d.getByRole('button', { name: 'Hang the key up again' }).click(); await d.locator('.slip.blocked').waitFor({ state: 'detached' })
    await d.getByRole('link', { name: 'Rules' }).click(); const row = d.locator('.row', { hasText: 'Cut and blow-dry' }); await row.getByLabel('Deposit').fill('900'); await row.getByRole('button').click(); await d.getByText('can\'t be more than').waitFor(); await row.getByLabel('Deposit').fill('200'); await row.getByRole('button').click(); await row.getByText('Saved').waitFor()
  }),
  test('a cancel that comes too late says so, and stays open', {}, async (open) => {
    const d = await open('#/desk'); await d.locator('.slip.booked').last().click(); await d.locator('.tray-do button').first().click()
    await d.evaluate(() => { window.skip(9 * 36e5); document.querySelector('.tray-do button').click() })
    await d.getByRole('alert').waitFor(); assert.match(await d.getByRole('alert').innerText(), /too late/)
  }),
  test('a shop that opens today only, and one with nothing to book', {}, async (open) => {
    const change = async (p, how) => { await p.evaluate((how) => new Promise((done) => { indexedDB.open('holdwell').onsuccess = (e) => { const tx = e.target.result.transaction('it', 'readwrite'), it = tx.objectStore('it'); it.get(0).onsuccess = (g) => { const b = g.target.result; if (how === 'today') b.shop = { ...b.shop, daysAhead: 0 }; else b.services = []; it.put(b, 0) }; tx.oncomplete = () => done() } }), how); await p.close() }
    await change(await open('#/book'), 'today'); const q = await open('#/book'); assert.equal(await q.locator('.days button').count(), 1); assert.ok(await q.locator('.seat:enabled').count())
    await change(q, 'empty')
    await (await open('#/book')).getByText('nothing to book here yet').waitFor()
  }),
  test('offline is said out loud', {}, async (open, c) => { const p = await open('#/book'); await c.setOffline(true); await p.getByText('You\'re offline').waitFor(); await c.setOffline(false); await p.getByText('You\'re offline').waitFor({ state: 'detached' }) }),
  test('text has enough contrast, targets are big enough', phone, async (open) => {
    for (const to of ['#/book', '#/desk', '#/desk/deposits', '#/desk/rules']) {
      const p = await open(to)
      const out = await p.evaluate(() => {
        const rgb = (c) => c.match(/[\d.]+/g).map(Number), lum = ([r, g, b]) => [r, g, b].map((v) => (v /= 255) <= 0.03928 ? v / 12.92 : ((v + 0.055) / 1.055) ** 2.4).reduce((n, v, i) => n + v * [0.2126, 0.7152, 0.0722][i], 0)
        const under = (el) => { for (let e = el; e; e = e.parentElement) { const c = rgb(getComputedStyle(e).backgroundColor); if (c.length < 4 || c[3] > 0.9) return c } return [255, 255, 255] }
        const bad = []
        for (const el of document.querySelectorAll('p,h1,h2,strong,small,span,b,a,button,label,em')) {
          if (el.closest('svg,.sr,[hidden],:disabled,.days') || ![...el.childNodes].some((n) => n.nodeType === 3 && n.textContent.trim())) continue
          const [a, b] = [lum(rgb(getComputedStyle(el).color)), lum(under(el))], k = (Math.max(a, b) + 0.05) / (Math.min(a, b) + 0.05)
          if (k < 4.5) bad.push(`${k.toFixed(2)} ${el.textContent.slice(0, 24)}`)
        }
        for (const el of document.querySelectorAll('button:enabled,a,select,input:not([type=radio])')) { const r = el.getBoundingClientRect(); if (r.width && !el.closest('[hidden]') && getComputedStyle(el).visibility !== 'hidden' && (r.height < 43.5 || r.width < 40)) bad.push(`small ${r.width | 0}x${r.height | 0} ${el.textContent.slice(0, 20)}`) }
        return [...new Set(bad)]
      })
      assert.deepEqual(out, [], to)
    }
  }),
]
// Five at a time: more, and the pages starve each other of animation frames.
const chosen = jobs.filter(([name]) => name.includes(process.argv[3] ?? '')).map(([, run]) => run)
const queue = [...chosen]
await Promise.all(Array.from({ length: 5 }, async () => { while (queue.length) await queue.shift()() }))
await browser.close()
console.log(bad ? `${bad} failed` : `all ${chosen.length} passed`)
process.exit(bad ? 1 : 0)
