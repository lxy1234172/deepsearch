/** Run the real bridge, built DSH profile, tools, independent subagent and Session persistence with a mock LLM. */
import assert from 'node:assert/strict'
import { spawnSync } from 'node:child_process'
import { mkdtempSync, mkdirSync, readFileSync, rmSync, symlinkSync, writeFileSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { test } from 'node:test'
import { fileURLToPath, pathToFileURL } from 'node:url'

const project = fileURLToPath(new URL('../../../../', import.meta.url))
const app = fileURLToPath(new URL('../../', import.meta.url))
const backend = join(project, 'apps/cli/lib/bin.js')
const patch = fileURLToPath(new URL('./mock-model.patch.yml', import.meta.url))

function harness(t) {
  const root = mkdtempSync(join(tmpdir(), 'deepsearch-profile-'))
  t.after(() => rmSync(root, { recursive: true, force: true }))
  mkdirSync(join(root, 'apps/cli/lib'), { recursive: true })
  // Copy the runner entrypoint as a real file so it resolves the isolated runtime tree.
  mkdirSync(join(root, 'apps/deepsearch'))
  for (const name of ['research', 'library', 'paper.patch.yml', 'use-dsh-key.patch.yml']) {
    symlinkSync(join(app, name), join(root, 'apps/deepsearch', name))
  }
  symlinkSync(join(project, '.dsh'), join(root, '.dsh'), 'dir')
  const runner = join(root, 'apps/deepsearch/run.mjs')
  const source = join(app, 'run.mjs')
  // Preserve the relative bridge paths without adding a production path for test overlays.
  writeFileSync(runner, readFileSync(source))
  symlinkSync(join(project, 'apps/cli/node_modules'), join(root, 'apps/cli/node_modules'), 'dir')
  writeFileSync(join(root, 'apps/cli/lib/bin.js'), `
    process.argv.splice(2, 0, '--patch', ${JSON.stringify(patch)})
    import(${JSON.stringify(pathToFileURL(backend).href)}).then(({ runCli }) => runCli())
  `)
  return request => {
    const env = { ...process.env, DEEPSEARCH_DATA_DIR: join(root, 'data') }
    delete env.DEEPSEEK_API_KEY
    delete env.DEEPSEEK_BASE_URL
    const result = spawnSync(process.execPath, [runner], { input: JSON.stringify(request), env, encoding: 'utf8', timeout: 45_000 })
    assert.ifError(result.error)
    assert.equal(result.signal, null, result.stderr)
    const events = result.stdout.trim().split('\n').map(line => JSON.parse(line))
    return { code: result.status, events, last: events.at(-1), snapshot: events.findLast(event => event.type === 'research')?.value }
  }
}


test('headless pauses and accepts a rejection in the same persisted Session', t => {
  const run = harness(t)
  const first = run({ mode: 'search', query: 'MOCK_REJECT Evaluate a proposed research direction.' })
  assert.equal(first.code, 0, JSON.stringify(first.events))
  assert.equal(first.last.type, 'paused')
  assert.equal(first.snapshot.status, 'awaiting_human')
  const { id, sessionId, pending } = first.snapshot
  assert.ok(sessionId)
  const status = run({ mode: 'research-status', taskId: id })
  assert.equal(status.last.value.pending, pending)
  const second = run({ mode: 'research-respond', taskId: id, response: { number: pending, action: 'reject', reason: 'Public datasets only' } })
  assert.equal(second.code, 0, JSON.stringify(second.events))
  assert.equal(second.last.type, 'final')
  assert.equal(second.snapshot.sessionId, sessionId)
  assert.equal(second.snapshot.decisions[0].feedback.action, 'reject')
  assert.ok(second.snapshot.completed.includes('paper-search'))
  assert.ok(second.snapshot.decisions.at(-1).review.sessionId)
  assert.notEqual(second.snapshot.decisions.at(-1).review.sessionId, sessionId)
  const journal = run({ mode: 'research-history', taskId: id })
  assert.equal(journal.last.value.filter(event => event.event === 'feedback').length, 1)
  assert.ok(journal.last.value.some(event => event.event === 'checkpoint' &&
    event.data.feedbackResolution?.number === pending && event.data.feedbackResolution.outcome === 'resolved'))
  assert.equal(run({ mode: 'research-respond', taskId: id, response: { number: pending, action: 'reject' } }).code, 1)
})

test('major review forces a revision, and unchecked text is never an accepted report', t => {
  const run = harness(t)
  const replan = run({ mode: 'search', query: 'MOCK_REPLAN Compare two methods.' })
  assert.equal(replan.code, 0, JSON.stringify(replan.events))
  assert.equal(replan.last.type, 'final')
  assert.deepEqual(replan.snapshot.decisions.map(entry => entry.action), ['CONTINUE', 'CONTINUE', 'REPLAN', 'CONTINUE'])
  assert.equal(replan.snapshot.decisions[2].review.severity, 'major')
  const unchecked = run({ mode: 'search', query: 'MOCK_UNCHECKED' })
  assert.equal(unchecked.code, 1, JSON.stringify(unchecked.events))
  assert.equal(unchecked.last.type, 'error')
  assert.equal(unchecked.snapshot.canRetry, true)
})

test('a routine metadata search deduplicates library writes without human confirmation', t => {
  const run = harness(t)
  const result = run({ mode: 'search', query: 'MOCK_METADATA Find and organize paper metadata.' })
  assert.equal(result.code, 0, JSON.stringify(result.events))
  assert.equal(result.last.type, 'final')
  assert.equal(result.snapshot.status, 'completed')
  assert.ok(result.snapshot.decisions.every(entry => entry.action === 'CONTINUE'))
  const library = run({ mode: 'library-papers' }).last.value
  assert.equal(library.length, 1)
  assert.equal(library[0].title, 'Deduplicated fixture paper')
})

test('a mid-task review asks for resources and continues without redoing the completed search', t => {
  const run = harness(t)
  const start = run({ mode: 'search', query: 'MOCK_RESOURCES Plan an evaluation of public experiments.' })
  assert.equal(start.code, 0, JSON.stringify(start.events))
  assert.equal(start.last.type, 'paused')
  assert.equal(start.snapshot.decisions.at(-1).issue, 'resources')
  assert.deepEqual(start.snapshot.completed, ['paper-search'])
  const { id, sessionId, pending } = start.snapshot
  const resumed = run({ mode: 'research-respond', taskId: id, response: { number: pending, action: 'modify', text: 'CPU available', reason: 'The project has no GPU quota.' } })
  assert.equal(resumed.code, 0, JSON.stringify(resumed.events))
  assert.equal(resumed.last.type, 'final_incomplete')
  assert.equal(resumed.snapshot.sessionId, sessionId)
  const feedback = resumed.snapshot.decisions.find(d => d.number === pending).feedback
  assert.equal(feedback.text, 'CPU available')
  assert.equal(feedback.outcome, 'resolved')
  assert.match(feedback.revision, /CPU-only/)
  assert.equal(resumed.events.some(event => event.text === '正在检索论文'), false)
  assert.match(resumed.last.text, /论文 1 新建/)
})


test('L3 keeps the explicit alternative and L1 notifies after approval', t => {
  const run = harness(t)
  const first = run({ mode: 'search', query: 'MOCK_HIGH_IMPACT Assess a consequential choice.' })
  assert.equal(first.code, 0, JSON.stringify(first.events))
  assert.equal(first.last.type, 'paused')
  const { id, sessionId, pending } = first.snapshot
  assert.equal(first.snapshot.decisions.at(-1).autonomy.level, 'L3')
  assert.equal(run({ mode: 'research-respond', taskId: id, response: { number: pending, action: 'accept' } }).code, 1)
  const second = run({ mode: 'research-respond', taskId: id, response: { number: pending, action: 'accept', option: 'all' } })
  assert.equal(second.code, 0, JSON.stringify(second.events))
  assert.equal(second.last.type, 'final')
  assert.equal(second.snapshot.sessionId, sessionId)
  assert.equal(second.snapshot.decisions[1].recommended, 'all')
  assert.equal(second.snapshot.decisions[1].autonomy.level, 'L1')
  assert.ok(second.events.some(event => event.type === 'status' && event.text.startsWith('L1')))
})

for (const option of ['public', 'all']) {
  test(`L2 resumes the original Session with the selected ${option} candidate`, t => {
    const run = harness(t)
    const first = run({ mode: 'search', query: 'MOCK_REVERSIBLE_CHOICE Compare methods with a reversible choice.' })
    assert.equal(first.code, 0, JSON.stringify(first.events))
    assert.equal(first.last.type, 'paused')
    const { id, sessionId, pending } = first.snapshot
    assert.ok(sessionId)
    assert.equal(first.snapshot.decisions.at(-1).autonomy.level, 'L2')
    assert.equal(first.snapshot.decisions.at(-1).recommended, 'public')
    const second = run({ mode: 'research-respond', taskId: id, response: { number: pending, action: 'accept', option } })
    assert.equal(second.code, 0, JSON.stringify(second.events))
    assert.equal(second.last.type, 'final')
    assert.equal(second.snapshot.sessionId, sessionId)
    assert.equal(second.snapshot.decisions[0].feedback.option.id, option)
    assert.equal(second.snapshot.decisions[0].feedback.outcome, 'resolved')
    assert.equal(second.snapshot.decisions[1].recommended, option)
  })
}
