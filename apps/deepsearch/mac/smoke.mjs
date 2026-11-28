/** Verify packaged CLI activation and local library reads without a model credential. */
import assert from 'node:assert/strict'
import { spawn, spawnSync } from 'node:child_process'
import { mkdir } from 'node:fs/promises'
import { join } from 'node:path'
import { pathToFileURL } from 'node:url'

const [node, runtime, home] = process.argv.slice(2)
if (!node || !runtime || !home) throw new Error('Expected node, runtime, and isolated home')
const env = { ...process.env, DSH_HOME: home, DEEPSEARCH_SKILLS_DIR: join(runtime, '.dsh/skills'), DEEPSEARCH_LIBRARY_DIR: join(home, 'library') }
delete env.DEEPSEEK_API_KEY
delete env.DEEPSEEK_BASE_URL
await mkdir(home, { recursive: true })
const child = spawn(node, [join(runtime, 'apps/cli/lib/bin.js'), '--profile', 'deepsearch', '--patch', join(runtime, 'apps/deepsearch/paper.patch.yml'), '--json', '-'], {
  cwd: home, env, stdio: ['pipe', 'pipe', 'pipe', 'ipc'],
})
let ready = false
let stdout = ''
let stderr = ''
child.on('message', message => { if (message?.type === 'deepsearch-library-ready') ready = true })
child.stdout.on('data', chunk => { stdout += chunk })
child.stderr.on('data', chunk => { stderr += chunk })
child.stdin.end('Hello')
const timeout = setTimeout(() => child.kill('SIGKILL'), 30000)
const result = await new Promise((resolve, reject) => {
  child.on('error', reject)
  child.on('close', (code, signal) => resolve({ code, signal }))
})
clearTimeout(timeout)
const missingCredential = stdout.includes('MISSING_CREDENTIAL')
const activationFailure = /failed to activate|entry did not activate/i.test(stderr)
if (!ready || result.signal || !missingCredential || activationFailure) {
  throw new Error(`Packaged library activation failed: ${JSON.stringify({ ready, ...result, missingCredential, activationFailure })}`)
}

const { savePaper, saveSummary, saveRelations } = await import(pathToFileURL(join(runtime, 'apps/deepsearch/library/store.mjs')).href)
const source = 'https://example.org/paper'
const paper = await savePaper(env.DEEPSEARCH_LIBRARY_DIR, { id: 'arxiv:2401.12345', title: 'Fixture paper', authors: ['Jane Doe'], source })
await savePaper(env.DEEPSEARCH_LIBRARY_DIR, { title: 'Jane Doe in a title', authors: ['John Doe'], source })
await saveSummary(env.DEEPSEARCH_LIBRARY_DIR, { paperId: paper.id, summary: 'Fixture summary', coverage: 'abstract', evidence: source })

function libraryRequest(mode, fields) {
  const request = spawnSync(node, [join(runtime, 'apps/deepsearch/run.mjs')], {
    cwd: home,
    env: { ...env, DEEPSEARCH_DATA_DIR: home },
    input: JSON.stringify({ mode, ...fields }),
    encoding: 'utf8',
    timeout: 30000,
  })
  assert.ifError(request.error)
  assert.equal(request.signal, null)
  assert.equal(request.status, 0, request.stdout + request.stderr)
  const response = JSON.parse(request.stdout)
  assert.equal(response.type, mode)
  return response.value
}

const matches = libraryRequest('author-search', { query: 'jane DOE' })
assert.deepEqual(matches.map(entry => entry.id), [paper.id])
assert.deepEqual(libraryRequest('paper-detail', { paperId: paper.id }), {
  paper: matches[0],
  summary: { content: 'Fixture summary', coverage: '摘要', evidence: source },
})
const [other] = libraryRequest('author-search', { query: 'John Doe' })
assert.deepEqual(libraryRequest('paper-detail', { paperId: other.id }), { paper: other, summary: null })
assert.deepEqual(libraryRequest('author-search', { query: 'An author outside the library' }), [])

await saveRelations(env.DEEPSEARCH_LIBRARY_DIR, {
  relations: [{ kind: 'cites', from: paper.id, to: other.id, evidence: 'Fixture citation evidence' }],
})
assert.deepEqual(libraryRequest('library-papers').map(entry => entry.id), [paper.id, other.id])
const graph = libraryRequest('library-graph')
assert.deepEqual(graph.papers.map(entry => entry.id), [paper.id, other.id])
assert.deepEqual(graph.relations, [
  { kind: 'cites', from: paper.id, to: other.id, author: '', evidence: 'Fixture citation evidence' },
])
const summaries = libraryRequest('library-summaries')
assert.deepEqual(summaries.papers.map(entry => entry.id), [paper.id, other.id])
assert.deepEqual(summaries.summaries, [
  { paperId: paper.id, content: 'Fixture summary', coverage: '摘要', evidence: source },
])
