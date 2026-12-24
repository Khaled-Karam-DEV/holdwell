import { readFileSync, readdirSync } from 'node:fs'
import { PGlite } from '@electric-sql/pglite'
import { btree_gist } from '@electric-sql/pglite/contrib/btree_gist'

export const read = (p) => readFileSync(new URL(p, import.meta.url), 'utf8')
export const migrations = readdirSync(new URL('../migrations', import.meta.url)).sort().map((f) => read(`../migrations/${f}`))
/** The real migration on Postgres in memory. */
export const fresh = async (between = '') => {
  const pg = await PGlite.create({ extensions: { btree_gist } })
  for (const sql of [read('auth_stub.sql'), between, ...migrations]) await pg.exec(sql)
  return pg
}
