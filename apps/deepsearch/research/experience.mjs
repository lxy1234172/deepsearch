/** Match history by task similarity, decision context and observed outcomes. */
import { contextOf, evidenceCount, evidenceKey, sameProposal } from './autonomy.mjs'
const stopWords = new Set(['research', 'paper', 'papers', 'review', 'literature', 'study', 'please', 'find', 'with', 'from',
  '研究', '论文', '综述', '请帮', '帮我', '检索', '调研'])
const segmenter = new Intl.Segmenter('zh', { granularity: 'word' })
function terms(task) {
  return new Set([...segmenter.segment(`${task.topic ?? ''} ${task.query}`.normalize('NFKC').toLowerCase())]
    .filter(item => item.isWordLike).map(item => item.segment).filter(word => word.length >= 2 && !stopWords.has(word)))
}

function similarity(left, right) {
  const intersection = [...left].filter(term => right.has(term)).length
  return intersection >= 2 ? intersection / new Set([...left, ...right]).size : 0
}

const lessons = {
  conflict: '提前按数据集和指标对比原论文，并查找独立复现。',
  evidence: '先确定两个互补索引及同义检索词，按规范 ID 排重。',
  pdf: '在制定研读计划时并行寻找公开全文和备用来源。',
  review: '在形成方案时先检查主张与证据的对应关系及关键资源条件。',
}

function contextMatches(left, right) {
  const a = contextOf(left)
  const b = contextOf(right)
  return left.objective === right.objective && a.kind === b.kind && a.impact === b.impact &&
    a.reversibility === b.reversibility
}

function recurring(issue, checkpoint) {
  const flag = { evidence: 'insufficientEvidence', pdf: 'pdfFailure', conflict: 'conflictingEvidence' }[issue]
  return checkpoint.action !== 'CONTINUE' && checkpoint.issue === issue ||
    flag && checkpoint.flags.includes(flag) ||
    issue === 'review' && (['major', 'critical', 'unavailable'].includes(checkpoint.review?.severity) ||
      checkpoint.review?.stance === 'opposes')
}

function verifiedRepair(issue, before, after) {
  if (after.action !== 'CONTINUE' || recurring(issue, after)) return false
  const evidenceChanged = evidenceKey(before).join('\n') !== evidenceKey(after).join('\n')
  switch (issue) {
    case 'evidence':
      return evidenceCount(after.evidence) > evidenceCount(before.evidence) ||
        evidenceChanged && after.assessment?.coverage === 'adequate'
    case 'pdf':
    case 'conflict': return evidenceChanged
    case 'review':
      return !sameProposal(before, after) && ['pass', 'minor'].includes(after.review?.severity) && after.review?.stance !== 'opposes'
    default: return false
  }
}

/** Return at most one preference and one verified repair per comparable completed task. */
export function recall(task, past, current) {
  const query = terms(task)
  const quarantined = new Set(past.flatMap(record => record.experiences ?? [])
    .filter(item => item.effect === 'repeated').map(item => JSON.stringify([item.taskId, item.issue])))
  return past.filter(record => record.status === 'completed')
    .map(record => ({ record, score: similarity(query, terms(record)) }))
    .filter(({ score }) => score >= 0.45)
    .sort((a, b) => b.score - a.score)
    .map(({ record, score }) => {
      const decisions = record.decisions
      const original = item => decisions[item.number - 1]
      const preference = record.feedback.findLast(item => {
        if (item.outcome !== 'resolved' || !item.preference) return false
        const before = original(item)
        const after = decisions[item.resolvedAt - 1]
        return before?.phase === current.phase && after?.phase === before.phase && after.action === 'CONTINUE' &&
          after.number > before.number && contextMatches(before, after) && contextMatches(before, current)
      })
      const repair = decisions.find(item =>
        lessons[item.issue] && ['GATHER_EVIDENCE', 'REPLAN'].includes(item.action) &&
        !quarantined.has(JSON.stringify([record.id, item.issue])) && contextMatches(item, current) &&
        (item.phase === current.phase ||
          (['evidence', 'pdf', 'conflict'].includes(item.issue) && item.phase === 'evidence' && current.phase === 'scope')) &&
        decisions.some(later => later.number > item.number && later.phase === item.phase &&
          contextMatches(item, later) && verifiedRepair(item.issue, item, later) &&
          !decisions.some(subsequent => subsequent.number > later.number &&
            subsequent.phase === item.phase && recurring(item.issue, subsequent))))
      const { kind, impact, reversibility } = contextOf(current)
      const matches = []
      if (preference) matches.push({ taskId: record.id, score, phase: current.phase,
        objective: current.objective, kind, impact, reversibility, preference: preference.preference })
      if (repair) matches.push({ taskId: record.id, score, phase: repair.phase, objective: current.objective,
        kind, impact, reversibility, issue: repair.issue, strategy: lessons[repair.issue] })
      return matches
    }).filter(matches => matches.length).slice(0, 6).flat()
}

/** Track later evidence of benefit or recurrence, with inconclusive results kept distinct. */
export function experienceEffect(item, decisions, status) {
  const matching = d => {
    const { kind, impact, reversibility } = contextOf(d)
    return d.objective === item.objective && (!item.phase || d.phase === item.phase) &&
      (!item.kind || kind === item.kind) && (!item.impact || impact === item.impact) &&
      (!item.reversibility || reversibility === item.reversibility)
  }
  const applied = decisions.find(d => d.number === item.appliedAt)
  const relevant = decisions.filter(d => d.number > item.appliedAt && matching(d))
  if (item.issue && relevant.some(d => recurring(item.issue, d))) return 'repeated'
  if (item.preference === 'consult' && applied?.feedback?.action === 'accept') return 'accepted'
  if (item.preference === 'autonomous' && applied?.autonomy?.preferenceApplied === 'autonomous' &&
    status === 'completed') return 'delegated'
  if (item.issue && status === 'completed' && relevant.some(d => d.action === 'CONTINUE')) return 'completed'
  return 'inconclusive'
}
