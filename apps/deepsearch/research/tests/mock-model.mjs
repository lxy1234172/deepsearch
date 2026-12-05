/** A deterministic LLM adapter for the built DeepSearch profile integration test. */
import { randomUUID } from 'node:crypto'
import { LlmAdapter } from '@deepseek-ai/dsh-llm'
import { assessment, packet, pass } from './fixtures.mjs'

const textOf = message => message?.content.filter(item => item.type === 'text').map(item => item.text).join('\n') ?? ''
const call = (name, args) => ({ type: 'tool-call', name, id: randomUUID(), arguments: JSON.stringify(args) })
const text = value => ({ type: 'text', text: value })
const checkpoint = (phase, flags, extra) => call('research_checkpoint', packet(phase, flags, { assessment: assessment(), ...extra }))
const blocked = { severity: 'major', stance: 'opposes', findings: [{ kind: 'method', detail: 'An additive comparison pooled incompatible metrics.' }] }
const missing = { severity: 'major', stance: 'opposes', findings: [{ kind: 'resources', detail: 'The evaluation environment is unconfirmed.' }] }

function choose(messages) {
  const user = messages.filter(message => message.role === 'user')
  const initial = textOf(user[0])
  const latest = textOf(messages.at(-1))
  if (initial.includes('Review the proposal against the original user question')) {
    const finding = initial.includes('PROPOSE_UNSOUND_METHOD') ? blocked
      : initial.includes('NEEDS_RESOURCE_CONFIRMATION') ? missing : pass
    return [call('structured_output', finding)]
  }
  if (initial.includes('Mock specialist:')) {
    if (initial.includes('metadata')) {
      const writes = messages.filter(message => message.role === 'tool').length
      if (writes < 2) {
        return [call('library_save_paper', { id: writes === 0 ? 'arxiv:2401.00123' : 'arXiv:2401.00123v2',
          title: 'Deduplicated fixture paper', authors: ['Fixture Author'], source: 'https://arxiv.org/abs/2401.00123' })]
      }
    }
    return [text('Mock paper role completed using fixture sources.')]
  }
  if (initial.includes('MOCK_UNCHECKED')) return [text('Unreviewed fixture output must never be a final report.')]

  const metadata = initial.includes('MOCK_METADATA')
  const highImpact = initial.includes('MOCK_HIGH_IMPACT')
  const reversibleChoice = initial.includes('MOCK_REVERSIBLE_CHOICE')
  const checkResources = initial.includes('MOCK_RESOURCES')
  const objective = metadata ? 'metadata' : checkResources ? 'experiment' : 'literature'
  const submitted = messages.flatMap(message => message.role === 'assistant' ? message.content : [])
    .filter(block => block.type === 'tool-call' && block.name === 'research_checkpoint')
    .map(block => JSON.parse(block.arguments))
  if (submitted.length === 0) {
    const risk = highImpact || reversibleChoice
      ? assessment({ impact: 'high', reversibility: reversibleChoice ? 'easy' : 'irreversible' })
      : assessment()
    return [checkpoint('scope', initial.includes('MOCK_REJECT') ? ['directionChange'] : [], { objective, assessment: risk })]
  }
  const resumeText = user.map(textOf).findLast(value => value.includes('<research-resume>'))
  const feedback = resumeText && JSON.parse(resumeText.split('<research-resume>\n')[1].split('\n</research-resume>')[0]).latestFeedback
  if (latest.includes('<research-resume>')) {
    if (highImpact || reversibleChoice) {
      if (feedback?.action !== 'accept' || !feedback.option?.id) throw new Error('The approved candidate must be explicit.')
      return [call('research_checkpoint', { ...submitted[0], recommended: feedback.option.id })]
    }
    if (checkResources) {
      if (!latest.includes('"action":"modify"') || !latest.includes('CPU available')) throw new Error('Missing user resource decision.')
      if (!submitted.some(item => item.phase === 'evidence')) throw new Error('Evidence history was lost.')
      return [checkpoint('evidence', [], { objective })]
    }
    if (!latest.includes('"action":"reject"') || !latest.includes('Public datasets only')) {
      throw new Error('A rejection and its reason must reach the resumed Agent.')
    }
    if (!initial.includes('MOCK_REJECT')) throw new Error('The original prompt must remain in the resumed Session.')
    return [checkpoint('scope', [], { proposal: 'Keep the original scope and use public datasets only.',
      revision: { number: feedback.number, summary: 'Restricted the study to available public datasets.' } })]
  }
  const tool = messages.findLast(message => message.role === 'tool')
  const decision = JSON.parse(textOf(tool).startsWith('{') ? textOf(tool) : '{}')
  if (decision.action === 'REQUEST_HUMAN') throw new Error('The root made a model call after a blocking checkpoint.')
  if (decision.action === 'REPLAN') return [checkpoint('synthesis', [], { proposal: 'Compare the metrics separately.' })]
  const phase = submitted.at(-1).phase
  if (phase === 'scope') {
    const searched = messages.some(message => message.role === 'user' && message.source?.kind === 'subagent-settled')
    if (!searched) {
      if (messages.some(message => message.role === 'assistant' && message.content.some(block =>
        block.type === 'tool-call' && block.name === 'subagent'))) return [call('wait_agent', {})]
      return [call('subagent', { name: 'paper-search', description: 'paper-search mock specialist',
        prompt: metadata || checkResources ? 'Mock specialist: metadata' : 'Mock specialist: search fixture sources.' })]
    }
    return [checkpoint('evidence', [], { objective })]
  }
  if (phase === 'evidence') {
    const confirmed = user.some(message => textOf(message).includes('CPU available'))
    const proposal = initial.includes('MOCK_REPLAN') ? 'PROPOSE_UNSOUND_METHOD'
      : checkResources && !confirmed ? 'NEEDS_RESOURCE_CONFIRMATION' : 'Compare the verified evidence.'
    return [checkpoint('synthesis', [], { objective, proposal, ...(checkResources && feedback?.action === 'modify' ? {
      revision: { number: feedback.number, summary: 'Plan the evaluation within the confirmed CPU-only environment.' },
    } : {}) })]
  }
  return [text('Mock report from the original DSH Session with reviewed evidence.')]
}

class MockModel extends LlmAdapter {
  async * stream(input) {
    for (const block of choose(input.messages)) {
      yield { type: 'block-start', index: 0, blockType: block.type }
      yield block.type === 'text' ? { type: 'text-delta', index: 0, text: block.text }
        : { type: 'tool-call-delta', index: 0, id: block.id, name: block.name, argumentsDelta: block.arguments }
      yield { type: 'block-end', index: 0, block }
      yield { type: 'usage', usage: { inputTokens: 10, outputTokens: 5 } }
      yield { type: 'finish', reason: { kind: block.type === 'text' ? 'stop' : 'tool-calls' } }
    }
  }
}

export const name = 'deepsearch-test-model'
export const inject = ['llm']
export function apply(ctx) {
  ctx.llm.registerAdapter(['deepsearch-test'], new MockModel())
}
