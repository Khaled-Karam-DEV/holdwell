// npm run contract: writes the files again from the web code and from the real migration.
import { spawnSync } from 'node:child_process'

for (const args of [['node_modules/vitest/vitest.mjs', 'run', 'contract/'], ['--test', 'supabase/tests/contract.test.mjs']]) {
  const { status } = spawnSync(process.execPath, args, { stdio: 'inherit', env: { ...process.env, CONTRACT: 'write' } })
  if (status !== 0) process.exit(1)
}
