/** Check the metadata passed by the macOS build entrypoint to the artifact build. */
import assert from 'node:assert/strict'
import { spawnSync } from 'node:child_process'
import { copyFileSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { delimiter, join } from 'node:path'
import { test } from 'node:test'

const command = JSON.parse(readFileSync(new URL('../../../../package.json', import.meta.url), 'utf8')).scripts['build:deepsearch']

for (const { label, metadata, override, expected } of [
  { label: 'a source archive', expected: '0000000' },
  { label: 'an explicit archive identifier', override: '123abcd', expected: '123abcd' },
  { label: 'a Git checkout', metadata: 'directory', expected: '<unset>' },
  { label: 'a linked Git worktree', metadata: 'file', expected: '<unset>' },
]) {
  test(`DeepSearch forwards build metadata for ${label}`, t => {
    const root = mkdtempSync(join(tmpdir(), 'deepsearch-build-'))
    t.after(() => rmSync(root, { recursive: true, force: true }))
    const mac = join(root, 'apps/deepsearch/mac')
    const bin = join(root, 'bin')
    mkdirSync(mac, { recursive: true })
    mkdirSync(bin)
    if (metadata === 'directory') mkdirSync(join(root, '.git'))
    if (metadata === 'file') writeFileSync(join(root, '.git'), 'gitdir: /fixture/worktrees/deepsearch\n')
    copyFileSync(new URL('../build.sh', import.meta.url), join(mac, 'build.sh'))
    // Stop at the artifact build so this test can also run on Linux.
    writeFileSync(join(bin, 'pnpm'), '#!/bin/sh\nprintf "%s\\n" "${DSH_CLIENT_COMMIT_HASH-<unset>}" "$@"\nexit 23\n', { mode: 0o755 })
    const env = { ...process.env, PATH: `${bin}${delimiter}${process.env.PATH ?? ''}`, DEEPSEARCH_NODE: process.execPath }
    if (override === undefined) delete env.DSH_CLIENT_COMMIT_HASH
    else env.DSH_CLIENT_COMMIT_HASH = override
    const result = spawnSync('sh', ['-c', command], { cwd: root, env, encoding: 'utf8', timeout: 5000 })
    assert.ifError(result.error)
    assert.equal(result.signal, null, result.stderr)
    assert.equal(result.status, 23, result.stderr)
    assert.deepEqual(result.stdout.trim().split('\n'), [expected, 'run', 'build:artifacts'])
  })
}
