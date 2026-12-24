// contract/answers.json: what the database really answers the phone app, taken from the real migration.
// Every answer is turned into JSON by Postgres itself, the way Supabase does it.
import { test } from 'node:test'
import assert from 'node:assert/strict'
import { same } from '../../contract/same.mjs'
import { fresh, read } from './fresh.mjs'

const [mona, tarek, laila, hoda] = [1, 2, 3, 4].map((n) => `00000000-0000-4000-8000-00000000000${n}`)
const [nadia, omar, salma] = [1, 2, 3].map((n) => `9e000000-0000-4000-8000-00000000000${n}`)
const [fringe, cut] = [1, 2].map((n) => `5e000000-0000-4000-8000-00000000000${n}`)
const calls = ['shop_page', 'busy_times', 'hold_time', 'confirm_key', 'let_go', 'hand_back', 'my_keys']

test('answers.json: what the database answers', async () => {
  const db = await fresh()
  await db.exec(read('../seed.sql') + `set timezone = 'UTC'`)
  for (const u of [mona, tarek, laila, hoda]) await db.query('insert into auth.users (id) values ($1)', [u])
  const one = async (sql, args) => (await db.query(sql, args)).rows[0]

  const sets = new Set((await db.query(`select proname from pg_proc where pronamespace = 'public'::regnamespace and proretset`)).rows.map((r) => r.proname))
  /** Calls a function by its argument names, as the API does. */
  const call = (who, fn, args) => db.transaction(async (tx) => {
    await tx.query(`select set_config('request.jwt.claims', $1, true)`, [who ? JSON.stringify({ sub: who }) : ''])
    await tx.exec(`set local role ${who ? 'authenticated' : 'anon'}`)
    const names = Object.keys(args), list = names.map((n, i) => `${n} => $${i + 1}`).join(', ')
    const sql = sets.has(fn) ? `select coalesce(json_agg(x), '[]')::text as j from public.${fn}(${list}) x` : `select to_json(public.${fn}(${list}))::text as j`
    const { j } = (await tx.query(sql, Object.values(args))).rows[0]
    return j === '""' ? null : JSON.parse(j ?? 'null') // nothing at all, for a function that gives nothing back
  })
  const refused = []
  const no = async (when, who, fn, args) => {
    const e = await call(who, fn, args).then(() => assert.fail(`${fn} should have refused: ${when}`), (x) => x)
    refused.push({ call: fn, when, message: e.message, code: e.code })
  }

  // A Wednesday far enough away to be in time for handing back, in the shop's own time.
  const at = async (hour, week = 0) => (await one(
    `select private.instant(d + make_interval(mins => $1), 'Africa/Cairo') as at
     from (select current_date + 2 + (3 - extract(dow from current_date + 2)::int + 7) % 7 + 7 * $2::int as d) x`, [hour * 60, week])).at.toISOString()
  let n = 0
  const ask = async (hour, o = {}) => ({ p_slug: 'naseem', p_service: cut, p_person: nadia, p_start: await at(hour), p_lang: 'en', p_request_id: `ask-${++n}`, ...o })
  const hold = async (who, hour, o) => call(who, 'hold_time', await ask(hour, o))
  const confirm = (who, b, name = 'Mona Adel', phone = '010 0555 0101') => call(who, 'confirm_key', { p_id: b.id, p_name: name, p_phone: phone })
  const back = (who, b) => call(who, 'hand_back', { p_id: b.id })

  // The answers.
  const said = {}
  said.shop_page = await call(null, 'shop_page', { p_slug: 'naseem' })
  said['shop_page, no such shop'] = await call(null, 'shop_page', { p_slug: 'nowhere' })
  const held = said.hold_time = await hold(mona, 10)
  said['hold_time, no deposit'] = await hold(mona, 12, { p_service: fringe, p_lang: 'ar' })
  said.busy_times = await call(null, 'busy_times', { p_slug: 'naseem', p_from: await at(0), p_to: await at(24) })
  said.confirm_key = await confirm(mona, held)
  said['confirm_key, no deposit'] = await confirm(mona, said['hold_time, no deposit'], '  منى  ', '')
  const lost = await ask(14)
  said.let_go = await call(mona, 'let_go', { p_id: (await call(mona, 'hold_time', lost)).id })
  said['hold_time, the same request after it was let go'] = await call(mona, 'hold_time', lost)
  said.my_keys = await call(mona, 'my_keys', { p_slug: 'naseem' })
  said['my_keys, none'] = await call(tarek, 'my_keys', { p_slug: 'naseem' })
  said['hand_back, in time'] = await back(mona, held)
  const late = await confirm(mona, await hold(mona, 15))
  await db.query('update bookings set hand_back_hours = 720 where id = $1', [late.id])
  said['hand_back, too late for the deposit'] = await back(mona, late)
  said['hand_back, no deposit'] = await back(mona, said['confirm_key, no deposit'])

  // The refusals.
  const theirs = await hold(tarek, 10)
  await no('nobody is signed in', '', 'hold_time', await ask(11))
  await no('somebody has it', mona, 'hold_time', await ask(10))
  await no('the shop is closed', mona, 'hold_time', await ask(3))
  await no('that person doesn\'t do it', mona, 'hold_time', await ask(11, { p_person: omar, p_service: '5e000000-0000-4000-8000-000000000004' }))
  await no('it has started', mona, 'hold_time', await ask(11, { p_start: '2020-01-01T10:00:00Z' }))
  await no('it isn\'t theirs', mona, 'confirm_key', { p_id: theirs.id, p_name: 'Mona', p_phone: '' })
  await no('no name', tarek, 'confirm_key', { p_id: theirs.id, p_name: '  ', p_phone: '' })
  await no('it isn\'t theirs', mona, 'let_go', { p_id: theirs.id })
  await no('it isn\'t theirs', mona, 'hand_back', { p_id: theirs.id })
  await no('it was never paid for', tarek, 'hand_back', { p_id: theirs.id })
  await db.query(`update shops set test_payments = false`)
  await no('a real shop, and nobody paid', tarek, 'confirm_key', { p_id: theirs.id, p_name: 'Tarek', p_phone: '' })
  await db.query(`update shops set test_payments = true`)
  await db.query(`update bookings set hold_until = now() - interval '1 second' where id = $1`, [theirs.id])
  await no('the hold ran out', tarek, 'confirm_key', { p_id: theirs.id, p_name: 'Tarek', p_phone: '' })

  // The limits, found by going on until the database says no.
  await db.query('update shops set days_ahead = 30') // the week after can be 15 days away
  const until = async (who, person, then) => {
    for (let i = 0; i < 12; i++) {
      const start = await ask(12 + (i % 5), { p_person: person, p_service: fringe, p_start: await at(12 + i / 2, 1) })
      try { const b = await call(who, 'hold_time', start); await then?.(b) } catch (e) {
        if (e.message !== 'too_many') throw e
        return i
      }
    }
    assert.fail('no limit')
  }
  const long = await confirm(hoda, await hold(hoda, 17), 'x'.repeat(200), '1'.repeat(200))
  const limits = { heldAtOnce: await until(laila, salma), toCome: await until(tarek, nadia, (b) => confirm(tarek, b)), name: long.name.length, phone: long.phone.length }
  refused.push({ call: 'hold_time', when: 'one more than the limit', message: 'too_many', code: 'P0001' })

  // IDs and times are new on every run. They are checked, then swapped for ones that stay.
  const uuid = /^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$/, time = /^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d(\.\d{1,6})?\+00:00$/
  const ids = new Map(), first = Date.parse(held.starts_at)
  const id = (v) => { assert.match(v, uuid); return ids.get(v) ?? ids.set(v, `b0000000-0000-4000-8000-${String(ids.size + 1).padStart(12, '0')}`).get(v) }
  const moved = (v) => { assert.match(v, time); return new Date(Date.parse(v) - first + Date.UTC(2027, 0, 13, 8)).toISOString().replace('.000Z', '+00:00') }
  const still = (r) => {
    if (!r?.starts_at) return r
    const s = { ...r, starts_at: moved(r.starts_at), ends_at: moved(r.ends_at) }
    if (r.id) s.id = id(r.id)
    if (r.made_at) { assert.match(r.made_at, time); s.made_at = '2027-01-10T09:00:00.123456+00:00' }
    if (r.hold_until) {
      assert.equal(Date.parse(r.hold_until) - Date.parse(r.made_at), 600_000)
      s.hold_until = '2027-01-10T09:10:00.123456+00:00'
    }
    return s
  }

  const functions = Object.fromEntries((await db.query(
    `select proname, pg_get_function_arguments(oid) as takes, pg_get_function_result(oid) as gives, has_function_privilege('anon', oid, 'execute') as anyone
     from pg_proc where pronamespace = 'public'::regnamespace and proname = any($1) order by array_position($1, proname::text)`, [calls])).rows
    .map((f) => [f.proname, { takes: f.takes, gives: f.gives, signedOut: f.anyone }]))
  assert.deepEqual(Object.keys(functions), calls)
  const list = async (type) => (await db.query(`select enumlabel as v from pg_enum where enumtypid = $1::regtype order by enumsortorder`, [type])).rows.map((r) => r.v)
  same('answers', {
    functions,
    statuses: await list('public.booking_status'),
    deposits: await list('public.deposit_state'),
    limits,
    refused,
    answers: Object.fromEntries(Object.entries(said).map(([k, v]) => [k, Array.isArray(v) ? v.map(still) : still(v)])),
  })
  await db.close()
})
