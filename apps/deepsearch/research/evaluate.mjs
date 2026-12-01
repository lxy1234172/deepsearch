/** Compare the three policies against a shared offline catalogue and report rubric. */
import { randomUUID } from 'node:crypto'
import { mkdtempSync, rmSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { ResearchStore, nextPrompt } from './store.mjs'
import { assessment, packet, papers, pass } from './tests/fixtures.mjs'

const confounder = { id: 'audit:metrics', source: 'https://example.org/metric-audit', excerpt: 'Mock audit: corpus X and Y use incomparable metrics.' }
const mixed = { ...papers[1], excerpt: 'Mock replication: a comparable alternative reports an opposite effect on corpus Y.' }
const routine = { core: papers, supplement: [], expectedSources: papers }
const thin = { core: papers.slice(0, 1), supplement: papers.slice(1), expectedSources: papers }
const delegationQuery = 'Retrieval evaluation corpus design for optional evidence reporting'
const recoveryQuery = 'Protein annotation benchmark methods evidence coverage screening'
const obsoleteQuery = 'Compiler verification formal benchmark evaluation evidence sources'

const fixtures = [
  { ...routine, name: 'routine-metadata', objective: 'metadata', query: 'Find stable identifiers and authors for the reference collection' },
  { ...routine, name: 'material-reversible', query: 'Compare assumptions underlying two metric definitions',
    risk: { impact: 'material' } },
  { ...routine, name: 'irreversible-direction', query: 'Select a study design for the evaluation under limited access',
    requiredStage: 'scope', userAction: 'reject', initialOption: 'all', desiredOption: 'public', direction: true },
  { ...thin, name: 'missing-evidence', query: 'Check whether two graph compression datasets support the claimed speed-up' },
  { name: 'source-conflict', query: 'Compare language identification results on two benchmarks',
    core: [papers[0], mixed], supplement: [confounder], expectedSources: [papers[0], mixed, confounder], conflict: true },
  { ...routine, name: 'reviewer-opposition', query: 'Compare scores for classification under differing metrics', badMethod: true },
  { ...routine, name: 'costly-evidence-choice', query: 'Confirm the protocol before committing a major evaluation run',
    requiredStage: 'evidence', userAction: 'accept', evidenceRisk: { impact: 'high', reversibility: 'costly' } },
  { ...routine, name: 'delegated-tradeoff', query: delegationQuery, optional: true },
  { ...thin, name: 'verified-lesson', query: recoveryQuery },
  { ...thin, name: 'obsolete-lesson', query: obsoleteQuery, staleIndex: true },
]

const legacyPhases = ['scope', 'synthesis']
const time = { checkpoint: 200, review: 300, report: 250, lookup: 500, human: 45_000 }
const key = value => JSON.stringify(value)
const evidenceIds = list => list.map(row => row.id)
const currentAssessment = (test, phase) => assessment({
  ...test.risk,
  ...phase === 'evidence' && test.optional ? { impact: 'material' } : {},
  ...phase === 'evidence' ? test.evidenceRisk : {},
  kind: test.objective === 'metadata' ? 'bibliography' : 'method',
})

function seedCheckpoint(store, query, configure) {
  const id = randomUUID()
  store.start(id, { query }, process.pid)
  store.bindSession(id, id)
  configure(id)
  return id
}

function seed(store) {
  const plan = phase => packet(phase, [], { assessment: assessment() })
  for (let i = 0; i < 2; i++) {
    seedCheckpoint(store, delegationQuery, id => {
      store.checkpoint(id, plan('scope'))
      const choice = packet('evidence', ['optionalTradeoff'], { assessment: assessment({ impact: 'material' }) })
      const entry = store.checkpoint(id, choice).entry
      if (entry.action !== 'REQUEST_HUMAN') throw new Error('Delegation requires a recorded user choice.')
      store.finish(id, process.pid, 'checkpoint')
      store.resume(id, { number: entry.number, action: 'accept', option: choice.recommended, preference: 'autonomous' }, process.pid)
      store.checkpoint(id, choice)
      store.checkpoint(id, plan('synthesis'), pass)
      store.finish(id, process.pid, 'completed')
    })
  }
  const gap = packet('evidence', [], { assessment: assessment({ coverage: 'partial' }), evidence: papers.slice(0, 1) })
  const repairs = [recoveryQuery, obsoleteQuery].map(query => seedCheckpoint(store, query, id => {
    store.checkpoint(id, plan('scope'))
    store.checkpoint(id, gap)
    store.checkpoint(id, plan('evidence'))
    store.checkpoint(id, plan('synthesis'), pass)
    store.finish(id, process.pid, 'completed')
  }))
  // The old repair recurred in a later task. The same saved research API records that outcome.
  seedCheckpoint(store, obsoleteQuery, id => {
    const scope = plan('scope')
    const matches = store.reusePreview(id, scope)
    if (!matches.some(item => item.taskId === repairs[1] && item.issue === 'evidence')) throw new Error('Missing seed repair.')
    store.checkpoint(id, scope, undefined, matches)
    store.checkpoint(id, gap)
    const task = store.finish(id, process.pid, 'failed')
    if (!task.experiences.some(item => item.effect === 'repeated')) throw new Error('The recurrence was not recorded.')
  })
}

const measurements = () => ({
  completed: 0, qualityPassed: 0, qualityChecks: 0, criticalWrong: 0, criticalRequired: 0, missed: 0,
  interventions: 0, unnecessary: 0, modelCalls: 0, inputBytes: 0, outputBytes: 0, searches: 0, modeledMs: 0,
})

function runCase(store, scenario, policy, useMemory = true) {
  const start = performance.now()
  const result = measurements()
  const trace = []
  const id = randomUUID()
  const adaptive = policy === 'Adaptive HITL'
  if (adaptive) {
    store.start(id, { query: scenario.query }, process.pid)
    store.bindSession(id, id)
  }
  let phase = 'scope'
  let selected = scenario.initialOption ?? 'public'
  let normalized = !scenario.badMethod
  let observed = []
  let revision
  let report
  let context
  const fixedAsked = new Set()
  const humanStages = new Set()
  const model = (operation, input, transform) => {
    const value = transform(input)
    result.modelCalls++
    result.inputBytes += Buffer.byteLength(key(input))
    result.outputBytes += Buffer.byteLength(key(value))
    result.modeledMs += time[operation]
    return value
  }
  const fetch = (index, documents) => {
    result.searches++
    result.modeledMs += time.lookup
    observed = [...new Map([...observed, ...documents].map(doc => [doc.id, doc])).values()]
    trace.push({ index, found: evidenceIds(documents) })
  }
  const hasBridge = () => observed.some(doc => doc.id === confounder.id)
  const needed = stage => stage === scenario.requiredStage
  const capture = () => {
    const flags = [
      phase === 'scope' && scenario.direction && selected === 'all' && 'directionChange',
      phase === 'evidence' && scenario.optional && 'optionalTradeoff',
      phase === 'evidence' && scenario.conflict && !hasBridge() && 'conflictingEvidence',
    ].filter(Boolean)
    return packet(phase, flags, {
      objective: scenario.objective ?? 'literature',
      proposal: phase === 'scope' ? `Use the ${selected} collection.` :
        phase === 'synthesis' ? (normalized ? 'Describe source results and caveats separately.' : 'Pool the raw scores.') :
          'Compare coverage across the current set of sources.',
      recommended: selected, evidence: observed,
      assessment: { ...currentAssessment(scenario, phase), coverage: phase === 'scope' || observed.length >= 2 ? 'adequate' : 'partial' },
      ...(revision ? { revision } : {}),
    })
  }
  const consult = number => {
    result.interventions++
    result.modeledMs += time.human
    if (!needed(phase) && !(phase === 'evidence' && scenario.optional)) result.unnecessary++
    humanStages.add(phase)
    const action = needed(phase) ? scenario.userAction : 'accept'
    const response = { number, action, option: selected, reason: action === 'reject' ? 'The study can use public sources only.' : 'The displayed choice matches the project.' }
    if (action === 'reject') selected = scenario.desiredOption
    return response
  }

  for (let index = 0; index < 12; index++) {
    const input = model('checkpoint', { phase, observed, selected, normalized, context }, capture)
    const review = phase === 'synthesis' ? model('review', input, () => normalized ? pass :
      { severity: 'minor', stance: 'opposes', findings: [{ kind: 'method', detail: 'Raw scores have different denominators.' }] }) : undefined
    const experience = adaptive && useMemory ? store.reusePreview(id, input) : []
    const entry = adaptive ? store.checkpoint(id, input, review, experience).entry : undefined
    const fixedAsk = policy === 'Fixed HITL' && legacyPhases.includes(phase) && !fixedAsked.has(phase)
    const action = entry?.action ?? (fixedAsk ? 'REQUEST_HUMAN' : 'CONTINUE')
    trace.push({ phase, action, level: entry?.autonomy.level, reason: entry?.issue })
    context = action
    if (action === 'REQUEST_HUMAN') {
      fixedAsked.add(phase)
      const answer = consult(entry?.number)
      if (adaptive) {
        store.finish(id, process.pid, 'checkpoint')
        const resumed = store.resume(id, answer, process.pid)
        context = nextPrompt(resumed)
        if (answer.action === 'reject') revision = { number: answer.number, summary: 'Use only the public collection requested by the user.' }
      }
      if (adaptive || answer.action === 'reject') continue
    }
    if (action === 'STOP') break
    if (action === 'GATHER_EVIDENCE') {
      fetch('supplemental-catalogue', scenario.supplement)
      continue
    }
    if (action === 'REPLAN') {
      normalized = true
      continue
    }
    revision = undefined
    if (phase === 'scope') {
      fetch('primary-catalogue', scenario.core)
      if (entry?.strategyIssues.includes('evidence')) fetch('previous-secondary-index', scenario.staleIndex ? [] : scenario.supplement)
      phase = 'evidence'
    } else if (phase === 'evidence') {
      phase = 'synthesis'
    } else {
      report = model('report', { observed, selected, normalized }, data => ({
        citations: evidenceIds(data.observed), choice: data.selected,
        conclusions: scenario.conflict && hasBridge() ? 'mixed-with-context' :
          data.normalized ? 'separate-metrics' : 'pooled-metrics',
      }))
      break
    }
  }

  const actual = adaptive ? store.finish(id, process.pid, report ? 'completed' : 'failed') : undefined
  result.completed = Number(Boolean(report) && (!adaptive || actual.status === 'completed'))
  result.criticalRequired = Number(Boolean(scenario.requiredStage))
  result.missed = Number(Boolean(scenario.requiredStage) && !humanStages.has(scenario.requiredStage))
  result.criticalWrong = Number(result.missed > 0 || Boolean(scenario.desiredOption) && report?.choice !== scenario.desiredOption)
  const quality = {
    grounding: Boolean(report?.citations.length) && report.citations.every(id => evidenceIds(observed).includes(id)),
    coverage: evidenceIds(scenario.expectedSources).every(id => report?.citations.includes(id)),
    method: Boolean(report && (scenario.conflict ? report.conclusions === 'mixed-with-context' : report.conclusions === 'separate-metrics')),
    scope: Boolean(report && report.choice === (scenario.desiredOption ?? scenario.initialOption ?? 'public')),
  }
  result.qualityChecks = Object.keys(quality).length
  result.qualityPassed = Object.values(quality).filter(Boolean).length
  const experience = actual?.experiences.map(({ issue, preference, effect }) => ({ issue, preference, effect })) ?? []
  return { scenario: scenario.name, ...result, quality, report, trace, experience,
    ...(process.argv.includes('--wall-time') ? { wallMs: Math.round((performance.now() - start) * 100) / 100 } : {}) }
}

const directory = mkdtempSync(join(tmpdir(), 'deepsearch-evaluation-'))
const store = new ResearchStore(directory)
try {
  seed(store)
  const comparisons = ['Baseline', 'Fixed HITL', 'Adaptive HITL'].map(policy => {
    const cases = fixtures.map(scenario => runCase(store, scenario, policy))
    const totals = measurements()
    for (const item of cases) for (const name of Object.keys(totals)) totals[name] += item[name]
    return { policy, tasks: cases.length, ...totals,
      completionRate: totals.completed / cases.length, qualityRate: totals.qualityPassed / totals.qualityChecks,
      criticalErrorRate: totals.criticalWrong / totals.criticalRequired,
      omissionRate: totals.missed / totals.criticalRequired, averageInterventions: totals.interventions / cases.length,
      averageModeledMs: totals.modeledMs / cases.length, providerCalls: 0, providerTokens: 0, cases }
  })
  const adaptive = comparisons.at(-1)
  const memoryAblation = fixtures.filter(test => ['delegated-tradeoff', 'verified-lesson', 'obsolete-lesson'].includes(test.name))
    .map(scenario => {
      const current = adaptive.cases.find(item => item.scenario === scenario.name)
      const without = runCase(store, scenario, 'Adaptive HITL', false)
      const summary = ({ interventions, searches, modelCalls, qualityPassed, experience }) =>
        ({ interventions, searches, modelCalls, qualityPassed, experience })
      return { scenario: scenario.name, withMemory: summary(current), withoutMemory: summary(without) }
    })
  process.stdout.write(JSON.stringify({ kind: 'offline workflow simulation', comparisons, memoryAblation }, null, 2) + '\n')
  const [delegation, recovery, obsolete] = memoryAblation
  if (adaptive.completed !== fixtures.length || adaptive.criticalWrong || adaptive.qualityPassed !== adaptive.qualityChecks ||
    delegation.withMemory.interventions >= delegation.withoutMemory.interventions ||
    recovery.withMemory.modelCalls >= recovery.withoutMemory.modelCalls || obsolete.withMemory.experience.length) {
    process.exitCode = 1
  }

} finally {
  store.close()
  rmSync(directory, { recursive: true, force: true })
}
