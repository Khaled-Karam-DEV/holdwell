// Many people wanting the same thing at the same instant, on a real Postgres in Docker.
//   node supabase/tests/race.mjs
// Starts its own container with no open ports, and removes it at the end. Exits 2 if Docker isn't running.
import { spawnSync, spawn } from 'node:child_process'
import { readFileSync, readdirSync } from 'node:fs'

const NAME = 'holdwell-db-check'
const IMAGE = 'postgres:17-alpine'
const CROWD = 40
const read = (p) => readFileSync(new URL(p, import.meta.url), 'utf8')

const docker = (args, input) => {
  const r = spawnSync('docker', args, { input, encoding: 'utf8' })
  if (r.status !== 0) throw new Error(`docker ${args[0]}: ${r.stderr || r.error}`)
  return r.stdout.trim()
}
const psql = ['psql', '-h', '127.0.0.1', '-U', 'postgres', '-v', 'ON_ERROR_STOP=1', '-qAtX']
const sql = (text) => docker(['exec', '-i', NAME, ...psql], text)

/** Everyone connects, waits for the same moment, then runs their own statement. Gives back what each one was told. */
async function together(statements, role = 'authenticated') {
  const go = sql(`select clock_timestamp() + interval '6 seconds'`)
  return Promise.all(statements.map(({ uid, run }) => new Promise((done, fail) => {
    const p = spawn('docker', ['exec', '-i', NAME, ...psql])
    let out = ''
    p.stdout.on('data', (d) => { out += d })
    p.stderr.on('data', (d) => { out += d })
    p.on('error', fail)
    p.on('close', () => done(out.match(/ERROR:\s+(.*)/)?.[1] ?? out.trim()))
    p.stdin.end(`
      select set_config('request.jwt.claims', '{"sub":"${uid}"}', false) \\g /dev/null
      set role ${role};
      do $$ begin if clock_timestamp() > '${go}' then raise exception 'came too late to race'; end if; end $$;
      select pg_sleep_until('${go}') \\g /dev/null
      ${run}`)
  })))
}

let failed = 0
const check = (what, got, want) => {
  const ok = JSON.stringify(got) === JSON.stringify(want)
  if (!ok) failed++
  console.log(`${ok ? 'ok  ' : 'FAIL'} ${what}: ${JSON.stringify(got)}${ok ? '' : `, expected ${JSON.stringify(want)}`}`)
}
const tally = (list) => Object.fromEntries(Object.entries(Object.groupBy(list, (x) => x)).map(([k, v]) => [k, v.length]).sort())

if (spawnSync('docker', ['info'], { stdio: 'ignore' }).status !== 0) {
  console.error('Docker is not running, so nothing was checked.')
  process.exit(2)
}

const id = (kind, n) => `${kind}0000000-0000-4000-8000-${String(n).padStart(12, '0')}`
const user = (n) => id('a', n)
const [shop, service, person] = [id('b', 1), id('c', 1), id('d', 1)]
const at = (day, hour) => `(date_trunc('day', now() at time zone 'UTC') + interval '${day} days ${hour} hours') at time zone 'UTC'`
const hold = (start, request) => `select 'held ' || id from hold_time('race', '${service}', '${person}', ${start}, 'en', '${request}');`
const word = (s) => s.split(' ')[0]

// Fails if the name is in use, before anything here could remove somebody else's container.
docker(['run', '-d', '--name', NAME, '-e', 'POSTGRES_HOST_AUTH_METHOD=trust', IMAGE])
try {
  // Asked over TCP, because the image first runs a temporary server that only listens on its socket.
  for (let i = 0; spawnSync('docker', ['exec', NAME, 'pg_isready', '-h', '127.0.0.1', '-U', 'postgres']).status !== 0; i++) {
    if (i > 60) throw new Error('Postgres did not start')
    await new Promise((r) => setTimeout(r, 500))
  }
  sql(read('auth_stub.sql'))
  for (const f of readdirSync(new URL('../migrations', import.meta.url)).sort()) sql(read(`../migrations/${f}`))
  sql(`
    insert into auth.users (id) select ('a0000000-0000-4000-8000-' || lpad(n::text, 12, '0'))::uuid from generate_series(1, ${CROWD}) n;
    insert into shops (id, slug, name_en, name_ar, timezone, days_ahead) values ('${shop}', 'race', 'R', 'R', 'UTC', 60);
    insert into services (id, shop_id, name_en, name_ar, minutes, price, deposit) values ('${service}', '${shop}', 'x', 'x', 60, 100, 50);
    insert into people (id, shop_id, name_en, name_ar) values ('${person}', '${shop}', 'P', 'P');
    insert into person_services values ('${shop}', '${person}', '${service}');
    insert into hours (shop_id, person_id, weekday, from_min, to_min) select '${shop}', '${person}', d, 0, 1440 from generate_series(0, 6) d;`)

  const crowd = Array.from({ length: CROWD }, (_, i) => i + 1)

  const one = await together(crowd.map((n) => ({ uid: user(n), run: hold(at(2, 10), `one-${n}`) })))
  check(`${CROWD} customers, one time`, tally(one.map(word)), { held: 1, taken: CROWD - 1 })

  // Half want 14:00 and half want 14:30. Whoever is first, only one can have an hour of it.
  const overlap = await together(crowd.map((n) => ({ uid: user(n), run: hold(at(3, n % 2 ? 14 : 14.5), `overlap-${n}`) })))
  check('times that only overlap', tally(overlap.map(word)), { held: 1, taken: CROWD - 1 })

  // Around the functions and their locks, straight into the table. Only the constraint is left.
  const direct = await together(crowd.map((n) => ({
    uid: user(n),
    run: `insert into bookings (shop_id, service_id, person_id, starts_at, ends_at, status)
      values ('${shop}', '${service}', '${person}', ${at(4, 10)}, ${at(4, 11)}, 'booked') returning 'in';`,
  })), 'postgres')
  check('direct inserts, no locks', direct.filter((x) => x === 'in').length, 1)
  check('the rest are stopped by the constraint', direct.filter((x) => x.includes('bookings_no_overlap')).length, CROWD - 1)

  sql(`update bookings set status = 'expired', hold_until = null where status = 'held'`)
  const greedy = await together(crowd.map((n) => ({ uid: user(1), run: hold(at(5 + n, 10), `greedy-${n}`) })))
  check(`one customer, ${CROWD} times`, tally(greedy.map(word)), { held: 3, too_many: CROWD - 3 })

  const again = await together(crowd.map(() => ({ uid: user(2), run: hold(at(50, 10), 'same') })))
  check('one request sent many times is one booking', [new Set(again).size, word(again[0])], [1, 'held'])

  // A payment that comes in late, against everyone who wants the time it was for.
  const late = again[0].split(' ')[1]
  sql(`update bookings set hold_until = now() - interval '1 second' where id = '${late}'`)
  const paid = await together([
    { uid: user(2), run: `reset role; select 'pay ' || status || ' ' || deposit_state from apply_payment('${late}', 50, 'EGP', 'late');` },
    ...crowd.slice(2).map((n) => ({ uid: user(n), run: hold(at(50, 10), `late-${n}`) })),
  ])
  const won = paid.filter((x) => x.startsWith('held')).length
  check('a late payment: booked, or returned because someone was first', paid[0], won ? 'pay expired returned' : 'pay booked paid')
  check('one of them has the time', sql(`select count(*) from bookings where starts_at = ${at(50, 10)} and status in ('held', 'booked')`), '1')
  check('nobody waited for each other in a circle', [one, overlap, direct, greedy, again, paid].flat().filter((x) => x.includes('deadlock')).length, 0)
} finally {
  docker(['rm', '-f', '-v', NAME])
}
process.exitCode = failed ? 1 : 0
console.log(failed ? `${failed} failed` : 'All as it should be')
