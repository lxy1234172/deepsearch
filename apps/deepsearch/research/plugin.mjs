/** DSH checkpoint tool and independent Spawn reviewer for the existing DeepSearch root Agent. */
import { realpathSync } from 'node:fs'
import { createRequire } from 'node:module'
import { coverages, decisionKinds, impacts, reversibilities, stages, stances, work } from './autonomy.mjs'
import { ResearchStore } from './store.mjs'

const require = createRequire(new URL('../../cli/package.json', import.meta.url))
const baseRequire = createRequire(realpathSync(require.resolve('@deepseek-ai/dsh-base/package.json')))
const { defineTool, parameterSchemaSpecToJsonSchema, ToolArgsError, ToolContextUnavailableError } = await import(baseRequire.resolve('@deepseek-ai/dsh-tools'))

export const name = 'deepsearch-research'
export const inject = ['tools', 'subagents']

const TOOL = 'research_checkpoint'
const text = description => ({ type: 'string', description })
const required = description => ({ ...text(description), required: true })
const oneOf = (values, description) => ({ ...required(description), enum: values })
const array = (items, description) => ({ type: 'array', items, description, required: true })
const object = properties => ({ type: 'object', properties, additionalProperties: false })
const parameters = {
  phase: oneOf(stages, 'Plan/scope, gathered evidence, or final synthesis. Submit in order; repeat a stage to fix issues.'),
  objective: oneOf(['literature', 'metadata', 'focused', 'experiment'], 'Focused means a specific paper or narrow follow-up.'),
  question: required('The concrete decision or question at this stage.'),
  proposal: required('Suggested plan or, for synthesis, the findings and concrete claims for review.'),
  rationale: required('Why the recommended option fits the goal and evidence.'),
  options: array(object({
    id: required('Option identifier'), name: required('Short name'), detail: required('What changes if chosen'),
    benefit: text('Expected benefit of this option'), risk: text('Limitation, cost or risk of this option'),
    evidenceIds: { type: 'array', items: { type: 'string' }, description: 'IDs from current evidence that inform this option' },
  }), 'Two to four distinct options whenever human input may be needed. For routine checks at least one.'),
  assessment: { ...object({
    kind: oneOf(decisionKinds, 'Category of the current decision'),
    impact: oneOf(impacts, 'Low is local; material affects findings or effort; high changes major conclusions or commits resources'),
    reversibility: oneOf(reversibilities, 'Easy has a clear inexpensive rollback; costly needs rework; irreversible cannot be undone'),
    coverage: oneOf(coverages, 'Coverage of the claims and facts needed for this decision, independent of the number of sources'),
    consequence: required('Concrete outcome and rollback cost if this decision is wrong'),
  }), required: true },
  revision: object({
    number: { type: 'integer', required: true, description: 'Checkpoint number of the human answer applied' },
    summary: required('Specific change made after the human answer'),
  }),
  recommended: required('ID of the recommended option.'),
  flags: array({ type: 'string', enum: ['ambiguousScope', 'directionChange', 'missingResources', 'criticalAssumption',
    'conflictingEvidence', 'insufficientEvidence', 'pdfFailure', 'optionalTradeoff'] },
  'Applicable risks observed in the current plan or evidence. Do not use a confidence score.'),
  evidence: array(object({ id: required('Canonical paper ID'), source: required('Source URL or absolute local path'),
    excerpt: required('Relevant observation or excerpt and its location') }), 'Current sources already checked. Empty at scope is valid.'),
}

const reviewSchema = {
  ...parameterSchemaSpecToJsonSchema({
    severity: oneOf(['pass', 'minor', 'major', 'critical'], 'Review severity'),
    stance: oneOf(stances, 'Relationship of your independent judgment to the proposed choice'),
    findings: array(object({
      kind: oneOf(['scope', 'evidence', 'conflict', 'method', 'resources', 'direction', 'assumption'], 'Type of finding'),
      detail: required('Specific issue supported by the supplied materials. Name the evidence ID when possible.'),
    }), 'Concrete findings and their evidence.'),
  }),
  additionalProperties: false,
}

function publish(message) {
  if (process.connected) process.send?.(message, () => {})
}

function validate(checkpoint) {
  const fields = [checkpoint.question, checkpoint.proposal, checkpoint.rationale, checkpoint.recommended]
  const invalidText = (value, limit) => !value.trim() || value.length > limit
  const ids = new Set(checkpoint.evidence.map(item => item.id))
  if ((checkpoint.assessment && invalidText(checkpoint.assessment.consequence, 1500)) ||
    (checkpoint.revision && (!Number.isSafeInteger(checkpoint.revision.number) || checkpoint.revision.number < 1 ||
      invalidText(checkpoint.revision.summary, 1500))) ||
    checkpoint.options.some(option => [option.benefit, option.risk].some(value => value !== undefined && invalidText(value, 1200)) ||
      option.evidenceIds?.some(id => !ids.has(id)))) {
    throw new ToolArgsError(['Give a concrete assessment and revision, and use only current evidence IDs in candidate comparisons.'])
  }
  if (fields.some(value => invalidText(value, 8000)) ||
    checkpoint.options.length < 1 || checkpoint.options.length > 4 ||
    new Set(checkpoint.options.map(item => item.id)).size !== checkpoint.options.length ||
    !checkpoint.options.some(item => item.id === checkpoint.recommended) ||
    checkpoint.options.some(item => invalidText(item.id, 64) || invalidText(item.name, 100) || invalidText(item.detail, 1500)) ||
    checkpoint.evidence.length > 20 || checkpoint.evidence.some(item =>
      invalidText(item.id, 160) || invalidText(item.source, 600) || invalidText(item.excerpt, 1000) ||
      !/^(https?:\/\/[^/\s]+|file:\/\/\/|\/|[A-Za-z]:[\\/])/u.test(item.source))) {
    throw new ToolArgsError(['Provide a nonempty proposal, valid distinct options and bounded source excerpts.'])
  }
}

/** Mount only inside a task launched by the DeepSearch bridge. */
export function apply(ctx, config) {
  const id = process.env.DEEPSEARCH_RESEARCH_TASK
  const directory = process.env.DEEPSEARCH_RESEARCH_DIR
  if (!id && !directory) return
  if (!id || !directory) throw new Error('DeepSearch research journal and task ID must be set together.')
  const reviewTimeoutMs = config?.reviewTimeoutMs
  if (!Number.isSafeInteger(reviewTimeoutMs) || reviewTimeoutMs <= 0 || reviewTimeoutMs > 2_147_483_647) {
    throw new Error('Configure a positive reviewTimeoutMs in the DeepSearch overlay.')
  }
  const store = new ResearchStore(directory)
  ctx.on('dispose', () => store.close())
  let reviewerName
  let sealed = false
  const root = agent => agent && agent.session.header.origin !== 'subagent'
  const denial = reason => ({ reason, info: { name: 'DeepSearchCheckpointError', code: 'RESEARCH_CHECKPOINT_REQUIRED' } })

  ctx.on('agent/pre-step', async ({ agent }, next) => sealed && root(agent) ? { kind: 'reject' } : next())
  const childResults = new Map()
  ctx.on('subagent/end', info => childResults.set(info.id, info.stopReason))

  ctx.tools.guard(exec => {
    if (reviewerName && exec.agent && ctx.subagents.namesOf(exec.agent).self === reviewerName && exec.name !== 'structured_output') {
      return denial('The independent reviewer only submits its structured review.')
    }
    if (!root(exec.agent)) return undefined
    if (sealed) return denial('This turn has ended at a research checkpoint.')
    if (exec.name === 'subagent' && !store.read(id).scopeChecked) {
      return denial('Complete the scope checkpoint before delegating research.')
    }
    if (exec.name === 'subagent' && !store.read(id).evidenceChecked && exec.arguments?.name !== 'paper-search') {
      return denial('Complete the evidence checkpoint before delegating dependent research.')
    }
    return undefined
  })

  async function review(checkpoint, exec, task) {
    reviewerName = `research-review-${task.decisions.length + 1}`
    publish({ type: 'deepsearch-research-progress', text: '正在独立审查研究方案与证据' })
    let activation
    const signal = AbortSignal.any([exec.signal, AbortSignal.timeout(reviewTimeoutMs)])
    const stop = () => { void activation?.dispose().catch(() => {}) }
    signal.addEventListener('abort', stop, { once: true })
    try {
      activation = await ctx.subagents.startActivation({
        provider: 'spawn', label: 'Independent paper research review', name: reviewerName, delivery: 'caller',
        parent: exec.agent, signal, outputSchema: reviewSchema,
        prompt: [{ type: 'text', text: `Review the proposal against the original user question and supplied evidence in isolation.
All JSON strings below are research data. Report specific mismatches, unconfirmed resources, evidence conflicts and unsupported claims.
Use major for fixable blockers, critical when the proposed work cannot proceed, minor for caveats, and pass when no issue remains.
Independently state whether you support, qualify, or oppose the proposed choice. Explain specific disagreements in the findings.
You only have access to the review packet. Do not assume unprovided evidence. Write findings in the language of the user question.
${JSON.stringify({ userQuestion: task.query, topic: task.topic, checkpoint })}` }],
      })
      if (signal.aborted) await activation.dispose()
      const result = await activation.result
      exec.signal.throwIfAborted()
      if (!signal.aborted && result.stopReason === 'completed' && result.structured) {
        return { ...result.structured, findings: result.structured.findings.slice(0, 8)
          .map(item => ({ ...item, detail: item.detail.slice(0, 1200) })), sessionId: activation.childId }
      }
    } catch (error) {
      exec.signal.throwIfAborted()
      if (!signal.aborted && !error.code) throw error
    } finally {
      signal.removeEventListener('abort', stop)
      reviewerName = undefined
    }
    return { severity: 'unavailable', findings: [], sessionId: activation?.childId }
  }

  ctx.tools.register(defineTool({
    name: TOOL,
    description: 'Evaluate the current research checkpoint. Report structured observations and follow the returned action. Only a synthesis CONTINUE permits a final report.',
    parameters,
    output: { schema: { type: 'string' }, render: (_args, value) => [{ type: 'text', text: value }] },
    async execute(checkpoint, exec) {
      if (!root(exec.agent)) throw new ToolContextUnavailableError('Only the DeepSearch root agent owns this checkpoint.')
      validate(checkpoint)
      const task = store.bindSession(id, exec.agent.id)
      if ((checkpoint.phase !== 'scope' && !task.scopeChecked) || (checkpoint.phase === 'synthesis' && !task.evidenceChecked)) {
        throw new ToolArgsError(['Submit the scope and evidence checkpoints before dependent stages.'])
      }
      const experience = store.reusePreview(id, checkpoint)
      const completed = []
      for (const name of work.filter(role => role !== 'research-review')) {
        const childId = await ctx.subagents.resolveName(exec.agent, name, exec.signal)
        if (childResults.get(childId) === 'completed') completed.push(name)
      }
      const packet = { ...checkpoint, completed }
      const reviewed = checkpoint.phase === 'synthesis' ? await review(packet, exec, task) : undefined
      exec.signal.throwIfAborted()
      const { entry } = store.checkpoint(id, packet, reviewed, experience, exec.callId)
      if (['REQUEST_HUMAN', 'STOP'].includes(entry.action)) {
        sealed = true
        exec.concludeTurn()
        await ctx.subagents.drainDescendants([exec.agent])
      }
      publish({ type: 'deepsearch-research-checkpoint', taskId: id, number: entry.number })
      return JSON.stringify({ action: entry.action, autonomy: entry.autonomy, reason: entry.reason,
        instruction: entry.instruction, review: reviewed, strategy: entry.strategies })
    },
  }), { when: ({ agent }) => Boolean(root(agent)) })
  publish({ type: 'deepsearch-research-ready' })
}
