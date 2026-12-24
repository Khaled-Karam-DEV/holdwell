// Runs the real migration on Postgres in memory.
// There is one connection here, so nothing truly happens at once: two people wanting one time are asked one after
// the other. race.mjs does it for real, with 40 connections.
import { test, before, beforeEach, after, describe } from 'node:test'
import assert from 'node:assert/strict'
import { randomUUID } from 'node:crypto'
import { readFileSync, readdirSync } from 'node:fs'
import { PGlite } from '@electric-sql/pglite'
import { btree_gist } from '@electric-sql/pglite/contrib/btree_gist'

const read = (p) => readFileSync(new URL(p, import.meta.url), 'utf8')
const migrations = readdirSync(new URL('../migrations', import.meta.url)).sort().map((f) => read(`../migrations/${f}`))
const fresh = async (between = '') => {
  const pg = await PGlite.create({ extensions: { btree_gist } })
  for (const sql of [read('auth_stub.sql'), between, ...migrations]) await pg.exec(sql)
  return pg
}

const [owner, rival, mona, tarek] = [1, 2, 3, 4].map((n) => `00000000-0000-0000-0000-00000000000${n}`)
let db

/** Runs one statement as a signed in user, or as a stranger. now() stands still in here, and `first` runs in the same
    instant as the database owner, so a booking can be put exactly on a deadline. */
const as = (uid, sql, params = [], first) =>
  db.transaction(async (tx) => {
    if (first) await tx.exec(first)
    await tx.query(`select set_config('request.jwt.claims', $1, true)`, [uid ? JSON.stringify({ sub: uid }) : ''])
    await tx.exec(`set local role ${uid ? 'authenticated' : 'anon'}`)
    return (await tx.query(sql, params)).rows
  })
const refused = (p, why) => assert.rejects(p, (e) => (assert.equal(e.message, why), true))
const denied = (p) => assert.rejects(p, /permission denied/)
const one = async (sql, params) => (await db.query(sql, params)).rows[0]
const row = (id) => one('select * from bookings where id = $1', [id])

let made = 0
/** A shop that never closes, in UTC unless told otherwise, with one service that costs a deposit and one that doesn't. */
async function open({ by = owner, tz = 'UTC', testing = true, hours = [0, 1440], ahead = 400 } = {}) {
  const slug = `shop-${++made}`
  const { id } = await one(
    `insert into shops (slug, owner_id, name_en, name_ar, timezone, days_ahead, test_payments) values ($1, $2, 'S', 'م', $3, $4, $5) returning id`,
    [slug, by, tz, ahead, testing])
  const service = async (minutes, price, deposit) => (await one(
    `insert into services (shop_id, name_en, name_ar, minutes, price, deposit) values ($1, 'x', 'س', $2, $3, $4) returning id`,
    [id, minutes, price, deposit])).id
  const cut = await service(60, 65000, 15000)
  const fringe = await service(30, 20000, 0)
  const hire = async (does = [cut, fringe]) => {
    const p = (await one(`insert into people (shop_id, name_en, name_ar) values ($1, 'P', 'ش') returning id`, [id])).id
    for (const s of does) await db.query('insert into person_services values ($1, $2, $3)', [id, p, s])
    await db.query('insert into hours (shop_id, person_id, weekday, from_min, to_min) select $1, $2, d, $3, $4 from generate_series(0, 6) d', [id, p, ...hours])
    return p
  }
  return { slug, id, cut, fringe, service, hire, person: await hire() }
}

let midnight // tomorrow's, so that at(1) is always at least a day away
const at = (day, hour = 0) => new Date(midnight + (day * 24 + hour) * 3_600_000)
const hold = async (s, start, { who = mona, service = s.cut, person = s.person, request = randomUUID(), slug = s.slug } = {}) =>
  (await as(who, `select * from hold_time($1, $2, $3, $4, 'en', $5)`, [slug, service, person, start, request]))[0]
const confirm = async (id, { who = mona, name = 'Mona', phone = '010 0555 0101' } = {}) =>
  (await as(who, 'select * from confirm_key($1, $2, $3)', [id, name, phone]))[0]
const booked = async (s, start, o) => confirm((await hold(s, start, o)).id, o)
const phone = async (s, start, { who = owner, service = s.cut, person = s.person, request = randomUUID(), name = 'Walk in' } = {}) =>
  (await as(who, `select * from book_by_phone($1, $2, $3, 'ar', $4, $5, '')`, [service, person, start, request, name]))[0]
const block = async (person, from, to, who = owner) => (await as(who, 'select * from block_time($1, $2, $3)', [person, from, to]))[0]
const pay = async (id, ref, amount = 15000, currency = 'EGP') =>
  (await db.transaction(async (tx) => {
    await tx.exec('set local role service_role')
    return tx.query('select * from apply_payment($1, $2, $3, $4)', [id, amount, currency, ref])
  })).rows[0]
const busy = (s, from, to, who = null) => as(who, 'select * from busy_times($1, $2, $3)', [s.slug, from, to])

const runOut = (id) => db.query(`update bookings set hold_until = now() - interval '1 second' where id = $1`, [id])
/** SQL that moves a booking so it starts this long after the moment it runs in. */
const startsIn = (id, wait) =>
  `update bookings set starts_at = now() + interval '${wait}', ends_at = now() + interval '${wait}' + (ends_at - starts_at) where id = '${id}'`

before(async () => {
  db = await fresh()
  for (const u of [owner, rival, mona, tarek]) await db.query('insert into auth.users (id) values ($1)', [u])
  midnight = Date.parse(new Date(Date.now() + 86_400_000).toISOString().slice(0, 10))
})

after(() => db.close())

// Nobody starts a test with another test's holds, or three of them would be the limit.
beforeEach(() => db.query(`update bookings set status = 'expired', hold_until = null where status = 'held'`))

describe('one time, one customer', () => {
  test('two customers want the same time: the second is refused, also when it only overlaps', async () => {
    const s = await open()
    await hold(s, at(1, 10))
    await refused(hold(s, at(1, 10), { who: tarek }), 'taken')
    await refused(hold(s, at(1, 10.5), { who: tarek }), 'taken')
    await refused(hold(s, at(1, 9.5), { who: tarek }), 'taken')
    await refused(phone(s, at(1, 10)), 'taken')
  })
  test('right before, right after and somebody else are all free', async () => {
    const s = await open()
    await hold(s, at(1, 10))
    await hold(s, at(1, 11), { who: tarek })
    await hold(s, at(1, 9), { who: tarek })
    await hold(s, at(1, 10), { who: tarek, person: await s.hire() })
  })
  test('not even a direct insert by the database owner can book twice', async () => {
    const s = await open()
    const insert = (status, extra = '') => db.query(
      `insert into bookings (shop_id, service_id, person_id, starts_at, ends_at, status, hold_until)
       values ($1, $2, $3, $4, $5, $6, ${extra || 'null'})`,
      [s.id, status === 'blocked' ? null : s.cut, s.person, at(1, 10), at(1, 11), status])
    await insert('booked')
    for (const status of ['booked', 'came', 'missed', 'blocked']) await assert.rejects(insert(status), /bookings_no_overlap/)
    await assert.rejects(insert('held', 'now()'), /bookings_no_overlap/)
    for (const status of ['handed_back', 'cancelled', 'expired']) await insert(status)
  })
  test('what blocks in the constraint is what shows as busy, status by status', async () => {
    const { rows } = await db.query(`select unnest(enum_range(null::booking_status))::text as status`)
    const rule = (await one(`select pg_get_constraintdef(oid) as def from pg_constraint where conname = 'bookings_no_overlap'`)).def
    for (const { status } of rows) {
      const s = await open()
      await db.query(
        `insert into bookings (shop_id, service_id, person_id, starts_at, ends_at, status, hold_until) values ($1, $2, $3, $4, $5, $6, $7)`,
        [s.id, status === 'blocked' ? null : s.cut, s.person, at(1, 10), at(1, 11), status, status === 'held' ? at(1) : null])
      assert.equal((await busy(s, at(1), at(2))).length === 1, rule.includes(`'${status}'`), status)
    }
  })
  test('a hold that ran out is in nobody\'s way, tidied up or not', async () => {
    const s = await open()
    const dead = await hold(s, at(1, 10))
    await runOut(dead.id)
    assert.deepEqual(await busy(s, at(1), at(2)), [])
    await hold(s, at(1, 10), { who: tarek })
    assert.equal((await row(dead.id)).status, 'expired')

    await runOut((await hold(s, at(1, 12))).id)
    await phone(s, at(1, 12))
    await runOut((await hold(s, at(1, 14))).id)
    await block(s.person, at(1, 14), at(1, 15))
  })
})

describe('taking a time', () => {
  test('a hold copies the deal, and lasts as long as the shop says', async () => {
    const s = await open()
    const b = await hold(s, at(1, 10))
    assert.deepEqual(
      [b.status, b.deposit_state, b.price, b.deposit_amount, b.hand_back_hours, b.ends_at.getTime() - b.starts_at.getTime()],
      ['held', 'due', 65000, 15000, 24, 3_600_000])
    assert.equal(b.hold_until - b.made_at, 600_000)
    assert.equal((await hold(s, at(1, 12), { service: s.fringe })).deposit_state, 'none')
  })
  test('sending it twice makes one booking', async () => {
    const s = await open()
    const request = randomUUID()
    assert.equal((await hold(s, at(1, 10), { request })).id, (await hold(s, at(1, 10), { request })).id)
    assert.notEqual((await hold(s, at(1, 12), { who: tarek, request })).customer_id, mona)
    const byPhone = { request }
    assert.equal((await phone(s, at(2, 10), byPhone)).id, (await phone(s, at(2, 10), byPhone)).id)
  })
  test('not in the past, and not too far ahead', async () => {
    const s = await open({ ahead: 3 })
    await refused(hold(s, at(-3)), 'too_soon')
    // midnight is tomorrow's, so at(2) is the third day from today and at(3) the fourth.
    await hold(s, at(2, 23))
    await refused(hold(s, at(3)), 'closed')
  })
  test('inside the hours, to the minute, and on the steps', async () => {
    const s = await open({ hours: [615, 1080] }) // 10:15 to 18:00, every 30 minutes from 10:15
    await hold(s, at(1, 10.25))
    await hold(s, at(1, 16.75))
    await refused(hold(s, at(1, 9.75)), 'closed')
    await refused(hold(s, at(1, 17.25)), 'closed') // would end at 18:15
    await refused(hold(s, at(1, 12)), 'closed') // on the hour, but the steps are at a quarter past and to
    await refused(hold(s, new Date(at(1, 12.25).getTime() + 1000)), 'closed')
    await hold(s, at(2, 17.25), { service: s.fringe })
  })
  test('a break in the day is not worked through, and a day off is off', async () => {
    const s = await open({ hours: [600, 720] })
    await db.query('insert into hours (shop_id, person_id, weekday, from_min, to_min) select $1, $2, d, 780, 1080 from generate_series(0, 6) d', [s.id, s.person])
    await refused(hold(s, at(1, 11.5)), 'closed')
    await hold(s, at(1, 13))
    await db.query('delete from hours where person_id = $1 and weekday = $2', [s.person, at(2).getUTCDay()])
    await refused(hold(s, at(2, 10)), 'closed')
  })
  test('only what that person does, and only in that shop', async () => {
    const [s, other] = [await open(), await open({ by: rival })]
    await refused(hold(s, at(1, 10), { person: await s.hire([s.fringe]) }), 'closed')
    await refused(hold(s, at(1, 10), { person: other.person }), 'closed')
    await refused(hold(s, at(1, 10), { service: other.cut }), 'closed')
    await refused(hold(s, at(1, 10), { slug: 'no-such-shop' }), 'closed')
  })
  test('three holds at once is the most, and letting one go makes room', async () => {
    const s = await open()
    const customer = randomUUID()
    await db.query('insert into auth.users (id) values ($1)', [customer])
    const who = { who: customer }
    const [a, b] = [await hold(s, at(1, 10), who), await hold(s, at(1, 12), who), await hold(s, at(1, 14), who)]
    await refused(hold(s, at(1, 16), who), 'too_many')
    await as(customer, 'select let_go($1)', [a.id])
    await hold(s, at(1, 16), who)
    await refused(hold(s, at(1, 18), who), 'too_many')
    await runOut(b.id)
    await hold(s, at(1, 18), who)
  })
  test('five to come in one shop is the most, and handing one back makes room', async () => {
    const s = await open(), other = await open(), customer = randomUUID(), who = { who: customer }, mine = []
    await db.query('insert into auth.users (id) values ($1)', [customer])
    for (const h of [8, 10, 12, 14, 16]) mine.push(await booked(s, at(2, h), who))
    await refused(hold(s, at(2, 18), who), 'too_many')
    await hold(s, at(2, 18), { who: tarek }) // somebody else still can
    await hold(other, at(2, 18), who)
    await as(customer, 'select hand_back($1)', [mine[0].id])
    await hold(s, at(2, 20), who)
    await refused(hold(s, at(2, 22), who), 'too_many')
  })
  test('a hold never outlasts the start', async () => {
    const s = await open()
    // Hours that begin on this very minute, so the next step is five minutes from now.
    await db.query('update shops set step_min = 5 where id = $1', [s.id])
    const [b] = await as(tarek, `
      select h.* from (select to_timestamp(ceil(extract(epoch from now()) / 300 + 0.01) * 300) as t) x,
      lateral hold_time($1, $2, $3, x.t, 'en', $4) h`, [s.slug, s.fringe, s.person, randomUUID()]).catch((e) => {
      // In the last half hour before midnight UTC the service would run past closing.
      assert.equal(e.message, 'closed')
      return [null]
    })
    if (b) assert.ok(b.hold_until <= b.starts_at)
  })
})

describe('making it theirs', () => {
  test('a name is needed, and asking twice is harmless', async () => {
    const s = await open()
    const { id } = await hold(s, at(1, 10))
    await refused(confirm(id, { name: ' \n ' }), 'no_name')
    await refused(confirm(id, { name: null }), 'no_name')
    const b = await confirm(id, { name: '  Mona ' })
    assert.deepEqual([b.status, b.deposit_state, b.name, b.hold_until], ['booked', 'paid', 'Mona', null])
    assert.equal((await confirm(id, { name: 'Somebody' })).name, 'Mona')
  })
  test('too late once the hold is over', async () => {
    const s = await open()
    const { id } = await hold(s, at(1, 10))
    await runOut(id)
    await refused(confirm(id), 'hold_over')
    await db.query('select expire_holds()')
    await refused(confirm(id), 'hold_over')
  })
  test('without test payments, a customer can\'t say they paid', async () => {
    const s = await open({ testing: false })
    const { id } = await hold(s, at(1, 10))
    await refused(confirm(id), 'not_allowed')
    assert.equal((await row(id)).status, 'held')
    assert.equal((await booked(s, at(1, 12), { service: s.fringe })).deposit_state, 'none')
    await assert.rejects(db.query(`update bookings set status = 'booked', hold_until = null where id = $1`, [id]), /bookings_paid_for|check/)
  })
  test('letting go frees the time, but never touches a booking', async () => {
    const s = await open()
    const a = await hold(s, at(1, 10))
    await as(mona, 'select let_go($1)', [a.id])
    await hold(s, at(1, 10), { who: tarek })
    const b = await booked(s, at(1, 12))
    await as(mona, 'select let_go($1)', [b.id])
    assert.equal((await row(b.id)).status, 'booked')
  })
})

describe('real payments', () => {
  test('booked once, however often the provider says so', async () => {
    const s = await open({ testing: false })
    const { id } = await hold(s, at(1, 10))
    assert.deepEqual([(await pay(id, 'p1')).status, (await row(id)).deposit_state], ['booked', 'paid'])
    assert.deepEqual(await pay(id, 'p1'), await row(id))
    await refused(pay(id, 'p2'), 'not_allowed')
    await refused(pay((await hold(s, at(1, 12))).id, 'p1'), 'not_allowed')
    await refused(pay(id, ''), 'not_allowed')
    await refused(pay(randomUUID(), 'p3'), 'not_allowed')
  })
  test('the wrong amount or currency changes nothing', async () => {
    const s = await open({ testing: false })
    const { id } = await hold(s, at(1, 10))
    const was = await row(id)
    await refused(pay(id, 'q1', 14999), 'bad_amount')
    await refused(pay(id, 'q1', null), 'bad_amount')
    await refused(pay(id, 'q1', 15000, 'USD'), 'bad_amount')
    await refused(pay((await hold(s, at(1, 12), { service: s.fringe })).id, 'q1', 0), 'bad_amount')
    assert.deepEqual(await row(id), was)
  })
  test('late, but the time is still free: booked', async () => {
    const s = await open({ testing: false })
    for (const [hour, tidy] of [[10, false], [12, true]]) {
      const { id } = await hold(s, at(1, hour))
      await runOut(id)
      if (tidy) await db.query('select expire_holds()')
      assert.equal((await pay(id, `late-${hour}`)).status, 'booked')
    }
  })
  test('late, and the time is gone or has passed: the money goes back', async () => {
    const s = await open({ testing: false })
    const a = await hold(s, at(1, 10))
    await runOut(a.id)
    const winner = await hold(s, at(1, 10), { who: tarek })
    const lost = await pay(a.id, 'gone')
    assert.deepEqual([lost.status, lost.deposit_state, lost.payment_ref], ['expired', 'returned', 'gone'])
    assert.deepEqual(await pay(a.id, 'gone'), lost)
    assert.equal((await row(winner.id)).status, 'held')

    const b = await hold(s, at(1, 14))
    await runOut(b.id)
    await db.exec(startsIn(b.id, '-1 minute'))
    assert.deepEqual((({ status, deposit_state }) => [status, deposit_state])(await pay(b.id, 'passed')), ['expired', 'returned'])
  })
  test('paid after letting go or being cancelled: the money goes back, even if the time is free', async () => {
    const s = await open({ testing: false })
    const a = await hold(s, at(1, 10))
    await as(mona, 'select let_go($1)', [a.id])
    const b = await hold(s, at(1, 12))
    await as(owner, 'select cancel_booking($1)', [b.id])
    assert.deepEqual([(await pay(a.id, 'r1')).status, (await row(a.id)).deposit_state], ['expired', 'returned'])
    assert.deepEqual([(await pay(b.id, 'r2')).status, (await row(b.id)).deposit_state], ['cancelled', 'returned'])
  })
})

describe('handing it back', () => {
  const back = (id, first, who = mona) => as(who, 'select * from hand_back($1)', [id], first).then((r) => r[0])
  test('a day ahead exactly returns the deposit, a moment later keeps it', async () => {
    const s = await open()
    const early = await booked(s, at(3, 10))
    const late = await booked(s, at(5, 10))
    assert.equal((await back(early.id, startsIn(early.id, '24 hours'))).deposit_state, 'returned')
    assert.equal((await back(late.id, startsIn(late.id, '23 hours 59 minutes 59.999 seconds'))).deposit_state, 'kept')
    assert.equal((await back(late.id)).deposit_state, 'kept') // twice is harmless
  })
  test('the time is free again', async () => {
    const s = await open()
    await back((await booked(s, at(3, 10))).id)
    await hold(s, at(3, 10), { who: tarek })
  })
  test('nothing paid, nothing returned; and not once it has started', async () => {
    const s = await open()
    assert.equal((await back((await booked(s, at(3, 10), { service: s.fringe })).id)).deposit_state, 'none')
    const b = await booked(s, at(4, 10))
    await refused(back(b.id, startsIn(b.id, '0 seconds')), 'too_late')
    await refused(back((await hold(s, at(4, 12))).id), 'too_late')
  })
  test('the rule is the one they agreed to', async () => {
    const s = await open()
    const b = await booked(s, at(3, 10))
    await as(owner, 'select save_rule($1, 720, 1)', [s.id])
    assert.equal((await back(b.id)).deposit_state, 'returned')
  })
})

describe('the desk', () => {
  test('a phone booking needs no deposit, but follows the same rules', async () => {
    const s = await open({ hours: [600, 1080], ahead: 3 })
    const b = await phone(s, at(1, 10))
    assert.deepEqual([b.status, b.deposit_state, b.deposit_amount, b.price, b.customer_id, b.lang], ['booked', 'none', 0, 65000, null, 'ar'])
    await refused(phone(s, at(1, 12), { name: ' ' }), 'no_name')
    await refused(phone(s, at(1, 9)), 'closed')
    await refused(phone(s, at(1, 12.25)), 'closed')
    await refused(phone(s, at(9, 12)), 'closed')
    await refused(phone(s, at(-3, 12)), 'too_soon')
  })
  test('customers who delete their accounts don\'t get in each other\'s way, or the desk\'s', async () => {
    const s = await open(), request = randomUUID(), gone = [randomUUID(), randomUUID()]
    for (const [i, u] of gone.entries()) { await db.query('insert into auth.users (id) values ($1)', [u]); await booked(s, at(1, 8 + i * 2), { who: u, request }) }
    for (const u of gone) await db.query('delete from auth.users where id = $1', [u])
    const b = await phone(s, at(1, 14), { request })
    assert.deepEqual([b.name, b.by_desk], ['Walk in', true])
    assert.equal((await phone(s, at(1, 14), { request })).id, b.id)
  })
  test('blocked time can\'t be booked until it is opened again', async () => {
    const s = await open()
    const b = await block(s.person, at(1, 10), at(1, 13))
    await refused(hold(s, at(1, 12)), 'taken')
    await refused(block(s.person, at(1, 9), at(1, 10.5)), 'taken')
    await refused(block(s.person, at(1, 9), at(1, 9)), 'closed')
    await as(owner, 'select unblock($1)', [b.id])
    await as(owner, 'select unblock($1)', [b.id])
    const taken = await hold(s, at(1, 12))
    await refused(block(s.person, at(1, 10), at(1, 13)), 'taken')
    await refused(as(owner, 'select unblock($1)', [taken.id]), 'not_allowed')
  })
  test('came or missed, only once it has started; missing it keeps the deposit', async () => {
    const s = await open()
    const { id } = await booked(s, at(1, 10))
    const mark = (what, first) => as(owner, 'select * from mark_booking($1, $2)', [id, what], first).then((r) => [r[0].status, r[0].deposit_state])
    await refused(mark('missed'), 'too_soon')
    assert.deepEqual(await mark('missed', startsIn(id, '0 seconds')), ['missed', 'kept'])
    assert.deepEqual(await mark('came'), ['came', 'paid'])
    await refused(mark('expired'), 'not_allowed')
    await refused(mark(null), 'not_allowed')
    const free = await phone(s, at(2, 10), { person: await s.hire() })
    const [b] = await as(owner, `select * from mark_booking($1, 'missed')`, [free.id], startsIn(free.id, '-5 minutes'))
    assert.equal(b.deposit_state, 'none')
  })
  test('cancelling returns the deposit however late, but not after the start', async () => {
    const s = await open()
    const cancel = (id, first) => as(owner, 'select * from cancel_booking($1)', [id], first).then((r) => [r[0].status, r[0].deposit_state])
    const a = await booked(s, at(1, 10))
    assert.deepEqual(await cancel(a.id, startsIn(a.id, '1 minute')), ['cancelled', 'returned'])
    assert.deepEqual(await cancel(a.id), ['cancelled', 'returned'])
    await hold(s, at(1, 10))
    const b = await booked(s, at(2, 10))
    await refused(cancel(b.id, startsIn(b.id, '0 seconds')), 'too_late')
    await as(mona, 'select hand_back($1)', [b.id])
    await refused(cancel(b.id), 'not_allowed')
  })
  test('two people saving at once can\'t lose either one\'s change', async () => {
    const s = await open()
    const save = (...v) => as(owner, 'select save_service($1, $2, $3, $4, $5)', [s.cut, ...v])
    await save(45, 70000, 20000, 1)
    await refused(save(60, 60000, 0, 1), 'changed')
    for (const bad of [[60, 100, 200, 2], [60, 100, -1, 2], [0, 100, 0, 2], [null, 100, 0, 2]]) await refused(save(...bad), 'bad_amount')
    const { minutes, price, deposit, version } = await one('select * from services where id = $1', [s.cut])
    assert.deepEqual([minutes, price, deposit, version], [45, 70000, 20000, 2])

    const rule = (hours, version) => as(owner, 'select save_rule($1, $2, $3)', [s.id, hours, version])
    await rule(48, 1)
    await refused(rule(12, 1), 'changed')
    await refused(rule(-1, 2), 'bad_amount')
  })
  test('a new price doesn\'t touch what is already booked', async () => {
    const s = await open()
    const { id } = await booked(s, at(1, 10))
    await as(owner, 'select save_service($1, 90, 90000, 30000, 1)', [s.cut])
    const b = await row(id)
    assert.deepEqual([b.price, b.deposit_amount, b.ends_at], [65000, 15000, at(1, 11)])
  })
})

describe('who may do what', () => {
  test('the owner of one shop can do nothing in another', async () => {
    const s = await open()
    const b = await booked(s, at(1, 10))
    const blocked = await block(s.person, at(1, 12), at(1, 13))
    for (const who of [rival, mona]) {
      await refused(phone(s, at(1, 14), { who }), 'not_allowed')
      await refused(block(s.person, at(1, 14), at(1, 15), who), 'not_allowed')
      await refused(as(who, 'select unblock($1)', [blocked.id]), 'not_allowed')
      await refused(as(who, `select mark_booking($1, 'came')`, [b.id]), 'not_allowed')
      await refused(as(who, 'select cancel_booking($1)', [b.id]), 'not_allowed')
      await refused(as(who, 'select save_service($1, 60, 1, 0, 1)', [s.cut]), 'not_allowed')
      await refused(as(who, 'select save_rule($1, 0, 1)', [s.id]), 'not_allowed')
      assert.equal((await as(who, 'select is_owner($1) as yes', [s.slug]))[0].yes, false)
    }
    assert.equal((await as(owner, 'select is_owner($1) as yes', [s.slug]))[0].yes, true)
    // Their own service with somebody else's person.
    const theirs = await open({ by: rival })
    await refused(phone(theirs, at(1, 14), { who: rival, person: s.person }), 'closed')
  })
  test('a shop nobody has claimed belongs to nobody', async () => {
    const s = await open({ by: null })
    await refused(phone(s, at(1, 10)), 'not_allowed')
  })
  test('another customer can\'t touch or see a booking', async () => {
    const s = await open()
    const held = await hold(s, at(1, 10))
    await refused(confirm(held.id, { who: tarek }), 'not_allowed')
    await refused(as(tarek, 'select let_go($1)', [held.id]), 'not_allowed')
    await refused(as(tarek, 'select hand_back($1)', [held.id]), 'not_allowed')
    const see = (who) => as(who, 'select id from bookings where shop_id = $1', [s.id]).then((r) => r.length)
    assert.deepEqual([await see(mona), await see(tarek), await see(owner), await see(rival)], [1, 0, 1, 0])
    await denied(as(null, 'select id from bookings'))
  })
  test('my keys are mine, in this shop, without the ones that ran out', async () => {
    const [s, other] = [await open(), await open()]
    const later = await booked(s, at(2, 10))
    const sooner = await booked(s, at(1, 10))
    await booked(other, at(1, 10))
    await hold(s, at(1, 14), { who: tarek })
    await runOut((await hold(s, at(1, 12))).id)
    const keys = await as(mona, 'select * from my_keys($1)', [s.slug])
    assert.deepEqual(keys.map((k) => k.id), [sooner.id, later.id])
  })
  test('only owners read the shop\'s own tables', async () => {
    const s = await open()
    for (const [table, key] of [['shops', 'id'], ['services', 'shop_id'], ['people', 'shop_id'], ['person_services', 'shop_id'], ['hours', 'shop_id']]) {
      const see = (who) => as(who, `select 1 from ${table} where ${key} = $1`, [s.id]).then((r) => r.length)
      assert.ok(await see(owner), table)
      assert.deepEqual([await see(mona), await see(rival)], [0, 0], table)
      await denied(see(null))
    }
  })
  test('nobody writes to a table directly, and every table has its policies on', async () => {
    const { rows } = await db.query(`
      select c.relname, c.relrowsecurity as rls, (select count(*)::int from pg_policy where polrelid = c.oid) as policies,
        (select string_agg(r || ' ' || p, ', ') from unnest(array['anon', 'authenticated']) r,
          unnest(array['insert', 'update', 'delete', 'truncate', 'references', 'trigger']) p where has_table_privilege(r, c.oid, p)) as writes,
        has_table_privilege('anon', c.oid, 'select') as anon_reads
      from pg_class c where c.relnamespace = 'public'::regnamespace and c.relkind in ('r', 'p', 'v', 'm')`)
    assert.equal(rows.length, 6)
    for (const { relname, ...is } of rows) assert.deepEqual(is, { rls: true, policies: 1, writes: null, anon_reads: false }, relname)
    await denied(as(owner, `update bookings set price = 0`))
    await denied(as(owner, `delete from bookings`))
    await denied(as(mona, `insert into shops (slug, name_en, name_ar, timezone) values ('mine', 'a', 'b', 'UTC')`))
  })
  test('every function, and who may run it', async () => {
    const list = {
      shop_page: 'anon authenticated',
      busy_times: 'anon authenticated',
      hold_time: 'authenticated',
      confirm_key: 'authenticated',
      let_go: 'authenticated',
      hand_back: 'authenticated',
      my_keys: 'authenticated',
      is_owner: 'authenticated',
      book_by_phone: 'authenticated',
      block_time: 'authenticated',
      unblock: 'authenticated',
      mark_booking: 'authenticated',
      cancel_booking: 'authenticated',
      save_service: 'authenticated',
      save_rule: 'authenticated',
      apply_payment: 'service_role',
      expire_holds: 'service_role',
      'private.lock_customer': '',
      'private.lock_person': '',
      'private.must_own': '',
      'private.instant': '',
      'private.end_of': '',
      'private.expire_person': '',
      'private.desk_booking': '',
      'private.clean': '',
    }
    const { rows } = await db.query(`
      select case n.nspname when 'public' then '' else n.nspname || '.' end || p.proname as name, p.prosecdef as definer,
        p.proconfig::text as config, n.nspname,
        (select coalesce(string_agg(r, ' ' order by r), '') from unnest(array['anon', 'authenticated', 'service_role']) r
          where has_function_privilege(r, p.oid, 'execute')) as who
      from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname in ('public', 'private')`)
    assert.deepEqual(Object.fromEntries(rows.map((f) => [f.name, f.who]).sort()), Object.fromEntries(Object.entries(list).sort()))
    assert.equal(rows.length, Object.keys(list).length) // no second version with other arguments
    for (const f of rows) {
      assert.equal(f.config, '{"search_path=\\"\\""}', f.name)
      assert.equal(f.definer, f.nspname === 'public', f.name)
    }
    await refused(as(null, 'select 1 / 0'), 'division by zero') // `as` does run as a stranger
    await denied(as(null, `select * from my_keys('x')`))
    await denied(as(owner, `select apply_payment($1, 1, 'EGP', 'x')`, [randomUUID()]))
  })
  test('signed in with no user is nobody', async () => {
    const s = await open()
    const nobody = (sql, params) => db.transaction(async (tx) => { await tx.exec('set local role authenticated'); return tx.query(sql, params) })
    await refused(nobody(`select hold_time($1, $2, $3, $4, 'en', 'r')`, [s.slug, s.cut, s.person, at(1, 10)]), 'not_allowed')
    await refused(nobody('select cancel_booking($1)', [randomUUID()]), 'not_allowed')
  })
  test('the page and the busy times say no more than they should', async () => {
    const s = await open({ hours: [600, 1080] })
    await booked(s, at(1, 10))
    const { page } = (await as(null, 'select shop_page($1) as page', [s.slug]))[0]
    assert.ok(!JSON.stringify(page).includes(owner))
    assert.deepEqual(Object.keys(page.shop).sort(), ['about', 'daysAhead', 'handBackHours', 'holdMinutes', 'id', 'name', 'slug', 'step', 'timezone', 'version'])
    assert.deepEqual(page.people[0].hours, Array(7).fill([[600, 1080]]))
    assert.deepEqual(page.people[0].services.sort(), [s.cut, s.fringe].sort())
    assert.equal((await as(null, `select shop_page('nope') as page`))[0].page, null)
    assert.deepEqual(await busy(s, at(1), at(2)), [{ person_id: s.person, starts_at: at(1, 10), ends_at: at(1, 11) }])
    assert.deepEqual(await busy(s, at(1, 11), at(2)), []) // the end is free
  })
})

describe('the clocks change', () => {
  /** The next moment the clocks go forward (2) or back (0), found in the time zone data rather than written down. */
  const change = (tz, hours) => one(`
    select t, extract(epoch from (t at time zone $1) - date_trunc('day', t at time zone $1))::int / 60 as minute
    from generate_series(date_trunc('hour', now()) + interval '3 days', now() + interval '395 days', interval '1 hour') t
    where (t at time zone $1) - ((t - interval '1 hour') at time zone $1) = make_interval(hours => $2) order by t limit 1`, [tz, hours])
  const plus = (t, minutes) => new Date(t.getTime() + minutes * 60_000)

  for (const [tz, forward, again] of [['Africa/Cairo', '00:30', '23:30'], ['Europe/London', '01:30', '01:30']]) {
    test(`${tz}: an hour that never happens`, async () => {
      const { t, minute } = await change(tz, 2)
      assert.equal(minute % 60, 0)
      const local = await one(`select (private.instant(x, $2) at time zone $2) = x as real
        from (select ($1::timestamptz at time zone $2)::date + $3::time as x) y`, [t, tz, forward])
      assert.equal(local.real, false)

      // Open from midnight to four that day, which is only three hours long.
      const s = await open({ tz, hours: [0, 240] })
      const long = await s.service(180, 100, 0)
      await db.query('insert into person_services values ($1, $2, $3)', [s.id, s.person, long])
      const first = tz === 'Africa/Cairo' ? t : plus(t, -60)
      await refused(hold(s, plus(first, 30), { service: long }), 'closed')
      const b = await hold(s, first, { service: long })
      assert.equal(b.ends_at - b.starts_at, 180 * 60_000)
    })
    test(`${tz}: an hour that happens twice can be booked the first time only`, async () => {
      const { t } = await change(tz, 0)
      const s = await open({ tz })
      // 30 minutes before the change and 30 after show the same time on the wall.
      const wall = await one(`select ($1::timestamptz at time zone $3)::time::text a, ($2::timestamptz at time zone $3)::time::text b`, [plus(t, -30), plus(t, 30), tz])
      assert.deepEqual(wall, { a: `${again}:00`, b: `${again}:00` })
      await refused(hold(s, plus(t, 30), { service: s.fringe }), 'closed')
      await hold(s, plus(t, -30), { service: s.fringe })
    })
  }
})

describe('the rest', () => {
  test('tidying up ends dead holds and nothing else', async () => {
    const s = await open()
    const [dead, live] = [await hold(s, at(1, 10)), await hold(s, at(1, 12), { who: tarek })]
    await db.query('select expire_holds()')
    await runOut(dead.id)
    assert.equal((await one('select expire_holds() as n')).n, 1)
    assert.deepEqual([(await row(dead.id)).status, (await row(live.id)).status], ['expired', 'held'])
  })
  test('a row can\'t point into another shop, and hours can\'t overlap', async () => {
    const [s, other] = [await open(), await open()]
    await assert.rejects(db.query('insert into person_services values ($1, $2, $3)', [s.id, s.person, other.cut]), /foreign key/)
    await assert.rejects(db.query(`insert into bookings (shop_id, service_id, person_id, starts_at, ends_at, status) values ($1, $2, $3, $4, $5, 'booked')`,
      [s.id, s.cut, other.person, at(1, 10), at(1, 11)]), /foreign key/)
    await assert.rejects(db.query('insert into hours (shop_id, person_id, weekday, from_min, to_min) values ($1, $2, 0, 600, 700)', [s.id, s.person]), /hours_no_overlap/)
    await assert.rejects(db.query(`update shops set timezone = 'Mars/Base' where id = $1`, [s.id]), /time zone/)
  })
  test('every code the database raises is one the app knows', () => {
    const known = read('../../src/data/types.ts').match(/type Problem =([\s\S]*?)\n\n/)[1].match(/\w+/g)
    const raised = [...migrations.join('').matchAll(/raise exception '([^']*)'/g)].map((m) => m[1])
    assert.ok(raised.length > 20)
    assert.deepEqual(raised.filter((c) => !known.includes(c)), [])
  })
  test('every foreign key has an index to look it up by', async () => {
    const { rows } = await db.query(`
      select conrelid::regclass::text || ' ' || conname as key from pg_constraint c
      where contype = 'f' and connamespace = 'public'::regnamespace and not exists (
        select 1 from pg_index i where i.indrelid = c.conrelid and i.indkey[0] = any (c.conkey)
          and (i.indpred is null or cardinality(c.conkey) = 1))`)
    assert.deepEqual(rows, [])
  })
  test('realtime carries bookings only, and is not required', async () => {
    assert.deepEqual((await db.query('select tablename from pg_publication_tables')).rows, [{ tablename: 'bookings' }])
    await (await fresh('drop publication supabase_realtime;')).close()
  })
  test('the seed loads twice, makes one shop, and can be booked', async () => {
    await db.exec(read('../seed.sql'))
    await db.exec(read('../seed.sql'))
    const { page } = (await as(null, `select shop_page('naseem') as page`))[0]
    assert.deepEqual([page.shop.name.en, page.shop.name.ar, page.shop.timezone], ['Naseem', 'نسيم', 'Africa/Cairo'])
    assert.deepEqual(page.services.map((s) => [s.name.en, s.minutes, s.price, s.deposit]), [
      ['Fringe trim', 30, 20000, 0], ['Cut and blow-dry', 60, 65000, 15000], ['Full colour', 120, 190000, 50000], ['Keratin', 150, 240000, 60000]])
    const day = [[600, 1080]]
    assert.deepEqual(page.people.map((p) => [p.name.en, p.tone, p.services.length, p.hours]), [
      ['Nadia Farouk', 0, 4, [day, [], day, day, day, day, day]],
      ['Omar Helmy', 1, 3, [[], [], day, day, day, day, day]],
      ['Salma Adel', 2, 4, [[[720, 1080]], [], ...Array(5).fill([[720, 1080]])]]])
    // The Wednesday after next noon in Cairo, whatever today is.
    const { t } = await one(`select ((now() at time zone 'Africa/Cairo')::date + 1 + (3 - extract(dow from (now() at time zone 'Africa/Cairo')::date + 1)::int + 7) % 7 + time '12:00') at time zone 'Africa/Cairo' as t`)
    const customer = randomUUID()
    await db.query('insert into auth.users (id) values ($1)', [customer])
    const b = await hold({ slug: 'naseem' }, t, { who: customer, service: page.services[1].id, person: page.people[1].id })
    assert.equal((await confirm(b.id, { who: customer })).deposit_state, 'paid')
  })
})
