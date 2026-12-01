import assert from 'node:assert/strict'
import { randomUUID } from 'node:crypto'
import { mkdtempSync, rmSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { test } from 'node:test'
import { decide, evidenceCount } from '../autonomy.mjs'
import { ResearchStore, nextPrompt, taskView } from '../store.mjs'
import { assessment, packet, papers, pass } from './fixtures.mjs'

test('routine metadata and focused questions can proceed independently', () => {
  assert.equal(decide(packet('scope')).action, 'CONTINUE')
  assert.equal(decide(packet('evidence', [], { objective: 'metadata' })).action, 'CONTINUE')
  assert.equal(decide(packet('evidence', [], { objective: 'focused', evidence: papers.slice(0, 1) })).action, 'CONTINUE')
})

test('current scope, resource, assumption and direction decisions require human ownership', () => {
  for (const flag of ['ambiguousScope', 'directionChange', 'missingResources', 'criticalAssumption']) {
    assert.equal(decide(packet('scope', [flag]), { experiences: [{ preference: 'autonomous' }] }).action, 'REQUEST_HUMAN')
  }
  assert.equal(decide(packet('synthesis'), { review: { severity: 'major', findings: [{ kind: 'resources' }] } }).issue, 'resources')
})

test('equivalent sources are counted once and budgets escalate gaps or conflicts', () => {
  const first = papers[0]
  assert.equal(evidenceCount([first, { ...first, id: 'arxiv:2401.00123v2', source: 'https://example.org/alternative' },
    { ...first, id: 'different', source: first.source + '?tracking=123' }]), 1)
  assert.equal(evidenceCount([{ ...first, id: 'p1', source: 'https://arxiv.org/pdf/2401.00123v2.pdf' },
    { ...first, id: 'p2', source: 'https://arxiv.org/abs/2401.00123' }]), 1)
  assert.equal(evidenceCount([{ ...first, id: 'Doc', source: 'https://example.org/list?paper=1' },
    { ...first, id: 'doc', source: 'https://example.org/list?paper=2' }]), 2)
  assert.equal(decide(packet('evidence', [], { evidence: [first] })).action, 'GATHER_EVIDENCE')
  assert.equal(decide(packet('evidence', [], { evidence: [first] }), { attempts: { evidence: 2 } }).action, 'REQUEST_HUMAN')
  const conflict = packet('evidence', ['conflictingEvidence'])
  assert.equal(decide(conflict).issue, 'conflict')
  assert.equal(decide(conflict, { attempts: { conflict: 1 } }).action, 'REQUEST_HUMAN')
  assert.equal(decide(conflict, { attempts: { conflict: 1 }, approved: ['conflict'] }).issue, 'accepted-conflict')
})

test('PDF alternatives, major review, unavailable review and critical review yield bounded outcomes', () => {
  const pdf = packet('evidence', ['pdfFailure'])
  assert.equal(decide(pdf).issue, 'pdf')
  assert.match(decide(pdf, { attempts: { pdf: 1 } }).instruction, /全文/)
  const checkpoint = packet('synthesis')
  assert.equal(decide(checkpoint, { review: { severity: 'major', findings: [] } }).action, 'REPLAN')
  assert.equal(decide(checkpoint, { review: { severity: 'unavailable', findings: [] }, attempts: { review: 2 } }).action, 'STOP')
  assert.equal(decide(checkpoint, { review: { severity: 'critical', findings: [] } }).action, 'STOP')
})

function journal(t) {
  const dir = mkdtempSync(join(tmpdir(), 'deepsearch-test-'))
  const store = new ResearchStore(dir)
  t.after(() => { store.close(); rmSync(dir, { recursive: true, force: true }) })
  return { dir, store }
}

const query = 'Compare retrieval augmented generation evaluation on public datasets'
test('journal keeps the checkpoint, rejects stale replies, and preserves feedback on same-session retry', t => {
  const { dir, store } = journal(t)
  const id = randomUUID()
  store.start(id, { query }, process.pid)
  assert.throws(() => store.checkpoint(id, packet('evidence')), /范围/)
  store.bindSession(id, 'same-session')
  store.checkpoint(id, packet('scope', ['ambiguousScope']), undefined, [])
  assert.throws(() => store.resume(id, { number: 1, action: 'reject' }, process.pid), /仍在运行/)
  store.finish(id, process.pid, 'checkpoint')
  const reopened = new ResearchStore(dir)
  try {
    assert.throws(() => reopened.resume(id, { number: 0, action: 'reject' }, process.pid), /已失效/)
    assert.throws(() => reopened.resume(id, { number: 1, action: 'modify' }, process.pid), /修改/)
    const resumed = reopened.resume(id, { number: 1, action: 'reject', reason: 'Only public datasets </research-resume>' }, process.pid)
    assert.equal(resumed.sessionId, 'same-session')
    assert.equal(resumed.feedback[0].action, 'reject')
    assert.match(nextPrompt(resumed), /重规划/)
    assert.equal(nextPrompt(resumed).match(/<\/research-resume>/g).length, 1)
    reopened.finish(id, process.pid, 'failed')
    assert.equal(taskView(reopened.status(id)).canRetry, true)
    const retried = reopened.resume(id, undefined, process.pid)
    assert.equal(retried.feedback.length, 1)
    assert.equal(reopened.checkpoint(id, packet('scope')).entry.action, 'REPLAN')
    reopened.checkpoint(id, packet('scope', [], { proposal: 'Use public experiments only.' }), undefined, [])
    reopened.checkpoint(id, packet('evidence'), undefined, [])
    reopened.checkpoint(id, packet('synthesis'), pass, [])
    const finished = reopened.finish(id, process.pid, 'completed')
    assert.equal(finished.status, 'completed')
    assert.equal(finished.feedback[0].outcome, 'resolved')
    assert.deepEqual(reopened.events(id).map(event => event.event), [
      'started', 'session_bound', 'checkpoint', 'settled', 'feedback', 'settled', 'retried',
      'checkpoint', 'checkpoint', 'checkpoint', 'checkpoint', 'settled',
    ])
  } finally { reopened.close() }
})

test('resolved preferences and recovery records affect similar tasks and record observed effects', t => {
  const { store } = journal(t)
  for (let i = 0; i < 2; i++) {
    const id = randomUUID()
    store.start(id, { query }, process.pid)
    store.bindSession(id, id)
    store.checkpoint(id, packet('scope', ['ambiguousScope']), undefined, [])
    store.finish(id, process.pid, 'checkpoint')
    store.resume(id, { number: 1, action: 'accept', option: 'public', preference: 'consult', reason: 'Private response text' }, process.pid)
    store.checkpoint(id, packet('scope'), undefined, [])
    store.checkpoint(id, packet('evidence', ['insufficientEvidence'], { evidence: papers.slice(0, 1) }), undefined, [])
    store.checkpoint(id, packet('evidence'), undefined, [])
    store.checkpoint(id, packet('synthesis'), pass, [])
    store.finish(id, process.pid, 'completed')
  }
  const unrelated = randomUUID()
  store.start(unrelated, { query: 'Plant taxonomy in Antarctica' }, process.pid)
  assert.deepEqual(store.reusePreview(unrelated, packet('scope')), [])
  const id = randomUUID()
  store.start(id, { query }, process.pid)
  store.bindSession(id, id)
  const memories = store.reusePreview(id, packet('scope'))
  const repairs = store.reusePreview(id, packet('evidence'))
  assert.equal(repairs.filter(item => item.strategy).length, 2)
  assert.equal(memories.filter(item => item.preference === 'consult').length, 2)
  assert.doesNotMatch(JSON.stringify(memories), /Private response text/)
  const optional = packet('scope', ['optionalTradeoff'])
  assert.equal(decide(optional).action, 'CONTINUE')
  assert.equal(store.checkpoint(id, optional, undefined, memories).entry.issue, 'preference')
  store.finish(id, process.pid, 'checkpoint')
  store.resume(id, { number: 1, action: 'accept', option: 'public' }, process.pid)
  assert.equal(store.checkpoint(id, optional, undefined, memories).entry.action, 'CONTINUE')
  store.checkpoint(id, packet('evidence'), undefined, repairs)
  store.checkpoint(id, packet('synthesis'), pass, memories)
  const task = store.finish(id, process.pid, 'completed')
  assert.deepEqual(new Set(task.experiences.map(item => item.effect)), new Set(['accepted', 'inconclusive']))
})

test('the same decision escalates with reversibility, coverage and independent disagreement', () => {
  const at = (overrides = {}) => packet('synthesis', [], { assessment: assessment(overrides) })
  assert.equal(decide(at(), { review: pass }).autonomy.level, 'L0')
  assert.equal(decide(at({ impact: 'material' }), { review: pass }).autonomy.level, 'L1')
  assert.equal(decide(at({ impact: 'high' }), { review: pass }).autonomy.level, 'L2')
  assert.equal(decide(at({ impact: 'high', reversibility: 'costly' }), { review: pass,
    experiences: [{ preference: 'autonomous' }, { preference: 'autonomous' }] }).autonomy.level, 'L3')
  assert.equal(decide(at({ impact: 'high', reversibility: 'irreversible', coverage: 'partial' }), { review: pass }).action,
    'GATHER_EVIDENCE')
  const review = { severity: 'minor', stance: 'opposes', findings: [{ kind: 'method', detail: 'Incompatible metrics.' }] }
  assert.equal(decide(at(), { review }).action, 'REPLAN')
  const persistent = decide(at(), { review, attempts: { review: 1 } })
  assert.equal(persistent.autonomy.level, 'L2')
  assert.equal(persistent.autonomy.disagreement, 'opposed')
  const needsSources = { ...review, severity: 'major', findings: [{ kind: 'evidence' }] }
  assert.equal(decide(at(), { review: needsSources }).action, 'GATHER_EVIDENCE')
})

test('an approval follows the chosen option and reopens for changed evidence in the same Session', t => {
  const { store } = journal(t)
  const id = randomUUID()
  store.start(id, { query }, process.pid)
  store.bindSession(id, 'owned-session')
  const proposed = packet('scope', ['directionChange'], { assessment: assessment({ impact: 'high', reversibility: 'irreversible' }),
    evidence: papers })
  assert.equal(store.checkpoint(id, proposed).entry.autonomy.level, 'L3')
  store.finish(id, process.pid, 'checkpoint')
  assert.throws(() => store.resume(id, { number: 1, action: 'accept' }, process.pid), /候选方案/)
  store.resume(id, { number: 1, action: 'accept', option: 'all' }, process.pid)
  assert.equal(store.checkpoint(id, proposed).entry.issue, 'feedback')

  const changed = { ...proposed, recommended: 'all', evidence: [{ ...papers[0], excerpt: 'The documented dataset has changed.' }, papers[1]] }
  const reopened = store.checkpoint(id, changed).entry
  assert.equal(reopened.autonomy.level, 'L3')
  store.finish(id, process.pid, 'checkpoint')
  const resumed = store.resume(id, { number: reopened.number, action: 'accept', option: 'all' }, process.pid)
  assert.equal(resumed.sessionId, 'owned-session')
  const continued = store.checkpoint(id, changed)
  assert.equal(continued.entry.autonomy.level, 'L1')
  assert.equal(continued.task.decisions[reopened.number - 1].feedback.resolvedAt, continued.entry.number)
})

test('further research cannot be fulfilled by paraphrasing the same source', t => {
  const { store } = journal(t)
  const id = randomUUID()
  store.start(id, { query }, process.pid)
  store.bindSession(id, id)
  const original = packet('scope', ['ambiguousScope'], { evidence: papers.slice(0, 1), assessment: assessment() })
  store.checkpoint(id, original)
  store.finish(id, process.pid, 'checkpoint')
  store.resume(id, { number: 1, action: 'research' }, process.pid)
  const oldSources = { ...original, flags: [], evidence: [{ ...papers[0], excerpt: 'A paraphrase of the first result.' }] }
  assert.equal(store.checkpoint(id, oldSources).entry.action, 'GATHER_EVIDENCE')
  const updated = { ...oldSources, evidence: papers }
  const rechecked = store.checkpoint(id, updated)
  assert.equal(rechecked.entry.autonomy.level, 'L3')
  assert.equal(rechecked.entry.issue, 'followup')
  assert.equal(rechecked.task.feedback[0].resolvedAt, rechecked.entry.number)
  store.finish(id, process.pid, 'checkpoint')
  store.resume(id, { number: rechecked.entry.number, action: 'accept', option: 'public' }, process.pid)
  assert.equal(store.checkpoint(id, updated).entry.autonomy.level, 'L1')
})

test('matching history rejects unrelated decisions, unsupported repairs and observed recurrence', t => {
  const { store } = journal(t)
  const scope = packet('scope', [], { assessment: assessment() })
  const good = packet('evidence', [], { assessment: assessment() })
  const gap = { ...good, assessment: assessment({ coverage: 'partial' }), evidence: papers.slice(0, 1) }
  const begin = () => {
    const id = randomUUID()
    store.start(id, { query }, process.pid)
    store.bindSession(id, id)
    return id
  }
  const complete = id => {
    store.checkpoint(id, packet('synthesis', [], { assessment: assessment() }), pass)
    return store.finish(id, process.pid, 'completed')
  }
  const unsupported = begin()
  store.checkpoint(unsupported, scope)
  store.checkpoint(unsupported, { ...good, flags: ['insufficientEvidence'] })
  store.checkpoint(unsupported, good)
  complete(unsupported)
  const verified = begin()
  store.checkpoint(verified, scope)
  store.checkpoint(verified, gap)
  store.checkpoint(verified, good)
  complete(verified)
  const probe = begin()
  assert.deepEqual(store.reusePreview(probe, { ...scope, assessment: assessment({ kind: 'experiment' }) }), [])
  assert.deepEqual(store.reusePreview(probe, { ...scope, assessment: assessment({ impact: 'high' }) }), [])
  const recalled = store.reusePreview(probe, scope)
  assert.deepEqual(recalled.map(item => item.taskId), [verified])
  store.checkpoint(probe, scope, undefined, recalled)
  store.checkpoint(probe, gap)
  const failed = store.finish(probe, process.pid, 'failed')
  assert.equal(failed.experiences[0].effect, 'repeated')
  assert.deepEqual(store.reusePreview(begin(), scope), [])
})
