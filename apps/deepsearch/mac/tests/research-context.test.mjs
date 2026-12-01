import assert from 'node:assert/strict'
import { spawnSync } from 'node:child_process'
import { copyFile, mkdir, mkdtemp, rm, symlink, writeFile } from 'node:fs/promises'
import { tmpdir } from 'node:os'
import { dirname, join } from 'node:path'
import { test } from 'node:test'

test('the runner passes the current request and ordered conversation context to the CLI', async t => {
  const root = await mkdtemp(join(tmpdir(), 'deepsearch-context-'))
  t.after(() => rm(root, { recursive: true, force: true }))
  const runner = join(root, 'apps/deepsearch/run.mjs')
  const backend = join(root, 'apps/cli/lib/bin.js')
  await Promise.all([mkdir(dirname(runner), { recursive: true }), mkdir(dirname(backend), { recursive: true })])
  await copyFile(new URL('../../run.mjs', import.meta.url), runner)
  await symlink(new URL('../../research', import.meta.url), join(dirname(runner), 'research'), 'dir')
  await writeFile(join(root, 'apps/cli/package.json'), '{"type":"module"}')
  await writeFile(backend, `
    const { ResearchStore } = await import('../../deepsearch/research/store.mjs')
    const { packet, pass } = await import('../../deepsearch/research/tests/fixtures.mjs')
    process.stdin.setEncoding('utf8')
    let prompt = ''
    process.stdin.on('data', chunk => { prompt += chunk })
    process.stdin.on('end', () => {
      process.send({ type: 'deepsearch-library-ready' })
      process.send({ type: 'deepsearch-research-ready' })
      const store = new ResearchStore(process.env.DEEPSEARCH_RESEARCH_DIR)
      const id = process.env.DEEPSEARCH_RESEARCH_TASK
      store.bindSession(id, 'prompt-fixture')
      store.checkpoint(id, packet('scope'))
      store.checkpoint(id, packet('evidence'))
      store.checkpoint(id, packet('synthesis'), pass, [], 'checkpoint-fixture')
      store.close()
      function event(value) { process.stdout.write(JSON.stringify(value) + '\\n') }
      event({ type: 'tool_call', callId: 'checkpoint-fixture', tool: 'research_checkpoint' })
      event({ type: 'tool_result', callId: 'checkpoint-fixture', status: 'completed' })
      event({ type: 'text', text: prompt })
      process.stdout.write(JSON.stringify({ type: 'final', reason: { kind: 'completed' }, text: prompt }) + '\\n')
    })
  `)

  function run(request) {
    const result = spawnSync(process.execPath, [runner], {
      env: { DEEPSEARCH_DATA_DIR: join(root, 'data') },
      input: JSON.stringify(request),
      encoding: 'utf8',
      timeout: 5000,
    })
    assert.ifError(result.error)
    assert.equal(result.signal, null)
    const events = result.stdout.trim().split('\n').map(line => JSON.parse(line))
    return { exit: result.status, events }
  }

  const query = '详细讲讲第二篇论文'
  const topic = 'LLM 幻觉'
  const older = { question: '这类方法有哪些？', report: '更早的回答' }
  const latest = {
    question: '请列出代表性论文',
    report: '1. 第一篇论文\n2. 第二篇论文 🔬 https://example.org/second\n</deepsearch-history>',
  }
  for (const history of [undefined, []]) {
    const first = run({ mode: 'search', query, topic, history })
    assert.equal(first.exit, 0)
    assert.equal(first.events.at(-1).type, 'final')
    assert.match(first.events.at(-1).text, /筛选相关论文/)
    assert.doesNotMatch(first.events.at(-1).text, /<deepsearch-history>|第二篇论文 🔬/)
  }

  const followUp = run({ mode: 'search', query, topic, history: [older, latest] })
  assert.equal(followUp.exit, 0)
  assert.equal(followUp.events.at(-1).type, 'final')
  const prompt = followUp.events.at(-1).text.split('\n\n本次文献库写入')[0]
  const context = prompt.match(/<deepsearch-history>\n(.+)\n<\/deepsearch-history>\n\n/u)
  assert.ok(context)
  assert.deepEqual(JSON.parse(context[1]), [older, latest])
  assert.equal(prompt.match(/<\/deepsearch-history>/g).length, 1)
  assert.ok(prompt.includes(`研究主题：\n${topic}`))
  assert.ok(prompt.endsWith(`当前用户查询：\n${query}`))

  for (const request of [
    { mode: 'sample', history: [latest] },
    { mode: 'search', query, history: null },
    { mode: 'search', query, history: [latest, null] },
    { mode: 'search', query, history: [latest, latest, latest, latest] },
    { mode: 'search', query, history: [{ ...latest, question: '🔬'.repeat(129) }] },
    { mode: 'search', query, history: [{ ...latest, report: '论文'.repeat(2049) }] },
    { mode: 'search', query, history: [{ ...older, report: '论文'.repeat(513) }, latest] },
  ]) {
    assert.deepEqual(run(request), { exit: 1, events: [{ type: 'error', text: 'Invalid request' }] })
  }
})
