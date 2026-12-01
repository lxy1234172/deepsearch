/** Explainable research policy. Only current evidence and explicit human decisions can clear required checks. */
export const stages = ['scope', 'evidence', 'synthesis']
export const work = ['paper-search', 'paper-summary', 'paper-analysis', 'paper-relations', 'research-review']
export const decisionKinds = ['bibliography', 'scope', 'method', 'reporting', 'experiment']
export const impacts = ['low', 'material', 'high']
export const reversibilities = ['easy', 'costly', 'irreversible']
export const coverages = ['adequate', 'partial', 'missing']
export const stances = ['supports', 'qualified', 'opposes']
export const actions = ['accept', 'reject', 'modify', 'research']
const hardIssues = [
  ['scope', 'ambiguousScope', '研究目标或范围存在会影响结论的歧义。'],
  ['direction', 'directionChange', '备选方案涉及重大研究方向变更。'],
  ['resources', 'missingResources', '实验依赖的数据、环境或资源尚未确认。'],
  ['assumption', 'criticalAssumption', '关键假设需要研究者决定。'],
]
const strategies = {
  conflict: '对照原论文的实验设置、数据集、指标和结论；检索独立复现与反例。',
  evidence: '扩展检索词或使用其他公开索引；查找独立来源，合并重复标识。',
  pdf: '先试作者或出版社的替代版本；仍无法读全文时明确标注仅依据摘要。',
  review: '按独立审查列出的具体问题修改计划，重新核验影响结论的证据。',
}
const decision = (action, issue, reason, instruction) => ({ action, issue, reason, instruction })

function sourceKey(value) {
  const trimmed = value.trim()
  const url = URL.parse(trimmed)
  if (!url || !['https:', 'http:'].includes(url.protocol)) return trimmed
  url.hash = ''
  for (const name of [...url.searchParams.keys()]) {
    if (/^(utm_.+|tracking|fbclid|gclid)$/i.test(name)) url.searchParams.delete(name)
  }
  if (url.hostname === 'arxiv.org') {
    const paper = url.pathname.match(/^\/(?:pdf|abs)\/(\d{4}\.\d+)(?:v\d+)?(?:\.pdf)?$/)
    if (paper) return `arxiv:${paper[1]}`
  }
  if (['doi.org', 'dx.doi.org'].includes(url.hostname)) return url.pathname.slice(1).toLowerCase()
  return url.href.replace(/\/$/, '')
}

function paperKey(value) {
  const id = value.trim()
  if (/^(?:doi:\s*|10\.\d+\/)/i.test(id)) return id.toLowerCase().replace(/^doi:\s*/, '')
  if (/^arxiv:/i.test(id)) return id.toLowerCase().replace(/v\d+$/, '')
  return sourceKey(id)
}

/** Count independent documents once, grouping rows that share a paper identifier or source URL. */
export function evidenceCount(evidence) {
  const groups = []
  for (const item of evidence) {
    const keys = new Set([paperKey(item.id), sourceKey(item.source)])
    for (let i = groups.length - 1; i >= 0; i--) {
      if ([...groups[i]].some(key => keys.has(key))) {
        for (const key of groups[i]) keys.add(key)
        groups.splice(i, 1)
      }
    }
    groups.push(keys)
  }
  return groups.length
}

/** Read the decision context, including the defaults used for older checkpoints. */
export function contextOf(checkpoint) {
  return {
    kind: checkpoint.objective === 'metadata' ? 'bibliography' :
      checkpoint.phase === 'scope' ? 'scope' : checkpoint.phase === 'synthesis' ? 'reporting' : 'method',
    impact: 'low', reversibility: 'easy', ...checkpoint.assessment,
  }
}

/** Return the next action and how much authority the Agent has to perform it. */
export function decide(checkpoint, {
  attempts = {}, review, experiences = [], approved = [],
  rejected = false, revisionRequired, furtherEvidenceRequired = false, deferredCriticalChoice = false,
} = {}) {
  const risk = contextOf(checkpoint)
  const count = evidenceCount(checkpoint.evidence)
  const hasFinding = kind => review?.findings.some(item => item.kind === kind)
  const conflict = checkpoint.flags.includes('conflictingEvidence') || hasFinding('conflict')
  const insufficient = furtherEvidenceRequired || checkpoint.flags.includes('insufficientEvidence') || hasFinding('evidence') ||
    ['partial', 'missing'].includes(risk.coverage) ||
    checkpoint.phase !== 'scope' && count < (checkpoint.objective === 'focused' ? 1 : 2)
  const mandatoryRisk = risk.reversibility === 'irreversible' || risk.impact === 'high' && risk.reversibility === 'costly'
  const disagreement = review?.stance === 'opposes' ? 'opposed' :
    review?.stance === 'qualified' || review?.severity === 'minor' ? 'qualified' :
      review?.severity === 'major' || review?.severity === 'critical' ? 'objection' :
        review?.severity === 'pass' ? 'supported' : 'unassessed'
  const factors = { kind: risk.kind, impact: risk.impact, reversibility: risk.reversibility,
    independentSources: count, coverage: insufficient ? 'insufficient' : conflict ? 'conflicting' :
      checkpoint.phase === 'scope' && !count ? 'not-required-yet' : 'adequate',
    disagreement, consequence: risk.consequence }
  const retried = issue => attempts[issue] ?? 0
  const result = (level, action, issue, reason, instruction, preferenceApplied) =>
    ({ ...decision(action, issue, reason, instruction), autonomy: { level, ...factors, preferenceApplied } })
  const stop = (issue, reason) => result('L1', 'STOP', issue, reason, '停止并说明当前限制。保留已经完成的工作。')
  const ask = (level, issue, reason, preferenceApplied) => result(level, 'REQUEST_HUMAN', issue, reason,
    level === 'L3' ? '将关键决策交给用户。取得针对当前方案的明确选择后，重新核验条件。' :
      '给出推荐方案和取舍，等待用户确认或补充。', preferenceApplied)
  const retry = (action, issue, reason, limit, instruction = strategies[issue]) =>
    retried(issue) < limit ? result('L1', action, issue, reason, instruction) : undefined
  const hasApproval = issue => approved.includes(issue)

  if (review?.severity === 'critical') return stop('review', '独立审查发现当前证据无法支持可靠结论。')
  const hard = hardIssues.find(([issue, flag]) => (checkpoint.flags.includes(flag) || hasFinding(issue)) &&
    (issue !== 'direction' || !hasApproval('direction')))

  if (Object.values(attempts).reduce((total, n) => total + n, 0) >= 8) {
    return stop('budget', '本任务已用尽自动补证和重规划预算。')
  }
  if (rejected || revisionRequired) {
    return retry('REPLAN', 'feedback', rejected ? '当前建议重复了用户拒绝的方案。' : revisionRequired, 2,
      '按保存的反馈调整方案；使用 revision 提交答复编号和具体改变。')
      ?? stop('feedback', '尚未落实人工反馈，重规划预算已用尽。')
  }
  if (hard && !furtherEvidenceRequired) return ask('L3', hard[0], hard[2])
  const humanLevel = mandatoryRisk || hard || deferredCriticalChoice ? 'L3' : 'L2'
  if (insufficient) {
    return retry('GATHER_EVIDENCE', 'evidence', furtherEvidenceRequired ? '用户要求进一步核验，目前没有新增核验资料。' :
      '当前独立来源数量或覆盖范围不足。', 2)
      ?? ask(humanLevel, 'evidence', '补证后仍缺少充分依据，请选择缩小范围或补充资料。')
  }
  if (conflict && !hasApproval('conflict')) {
    return retry('GATHER_EVIDENCE', 'conflict', '来源的实验结论有实质性冲突。', 1)
      ?? ask(humanLevel, 'conflict', '补证后来源仍有实质性冲突，需要用户选择如何处理。')
  }
  if (review?.severity === 'major' || review?.severity === 'unavailable') {
    return retry('REPLAN', 'review', review.severity === 'major' ? '独立审查提出必须修正的问题。' : '未取得有效的独立审查结果。', 2)
      ?? stop('review', '独立审查问题在有限重试后仍未解决。')
  }
  if (disagreement === 'opposed' && !hasApproval('disagreement')) {
    return retry('REPLAN', 'review', '独立审查对建议提出不同判断，先比较分歧和依据。', 1)
      ?? ask(humanLevel, 'disagreement', '重规划后 Lead 与独立审查仍意见不同，需要用户选择。')
  }
  if (checkpoint.flags.includes('pdfFailure')) {
    const recovery = retry('GATHER_EVIDENCE', 'pdf', '至少一篇论文的全文无法读取，先尝试替代来源。', 1)
    if (recovery) return recovery
  }
  if (deferredCriticalChoice) {
    return ask('L3', 'followup', '已补充核验资料，仍需由用户对本轮关键方案作出明确选择。')
  }
  if ((mandatoryRisk || risk.impact === 'high' || (risk.impact === 'material' && risk.reversibility === 'costly')) &&
    !hasApproval('impact')) {
    return ask(humanLevel, 'impact', mandatoryRisk ? '方案影响重大或难以撤回，关键选择须由用户明确作出。' :
      '方案影响较大或回退成本明显，请先确认取舍。')
  }

  const optional = checkpoint.flags.includes('optionalTradeoff')
  const preference = experiences.filter(item => item.preference === 'consult').length -
    experiences.filter(item => item.preference === 'autonomous').length
  const delegable = optional && risk.impact === 'material' && risk.reversibility === 'easy'
  const delegated = delegable && preference <= -2 && !conflict &&
    ['supported', 'unassessed'].includes(disagreement) && factors.coverage === 'adequate'
  if (optional && !hasApproval('preference') && (preference >= 2 || delegable && !delegated)) {
    return ask('L2', 'preference', preference >= 2 ? '相似且已解决的决定中，用户多次选择参与这类取舍。' :
      '存在影响研究结果的可逆取舍，需要确认用户选择。', preference >= 2 ? 'consult' : undefined)
  }

  const acceptedConflict = conflict && hasApproval('conflict')
  const caveats = [
    checkpoint.flags.includes('pdfFailure') ? '在报告中标注无法获得全文的论文及来源覆盖。' : '',
    disagreement === 'qualified' || disagreement === 'opposed' ? '在报告中保留独立审查提出的异议及局限。' : '',
    acceptedConflict ? '保留当前文献冲突及用户选择的处理方式。' : '',
  ].filter(Boolean)
  const notified = caveats.length > 0 || risk.impact !== 'low' || risk.reversibility !== 'easy' || optional ||
    approved.length > 0 || acceptedConflict
  return result(notified ? 'L1' : 'L0', 'CONTINUE', acceptedConflict ? 'accepted-conflict' : 'routine',
    acceptedConflict ? '用户已选择如何处理此组冲突证据。' :
      delegated ? '已核实的相似偏好允许这次可逆取舍自主执行。' :
        notified ? '可以自主推进，需同步取舍或局限。' : '当前阶段所需信息已具备，可以自主执行。',
    caveats.join(' ') || '推进下一阶段。', delegated ? 'autonomous' : undefined)
}

/** Map an explicit human response to a model instruction for the saved decision. */
export function feedbackInstruction(action) {
  return {
    accept: '按用户选定的候选方案继续，重新检查受影响的条件和证据。',
    reject: '拒绝的建议不可执行。保留已核验资料，重规划后重新提交相关检查点。',
    modify: '按用户的修改重规划，再检查受影响的条件和证据。',
    research: '先补充检索或核验，再重新提交检查点。',
  }[action]
}

const normalized = value => value.normalize('NFKC').trim().replace(/\s+/g, ' ').toLowerCase()

/** Combine normalized identities and checked observations for approval and outcome comparison. */
export function evidenceKey(checkpoint) {
  return checkpoint.evidence.map(({ id, source, excerpt }) =>
    JSON.stringify([paperKey(id), sourceKey(source), normalized(excerpt)])).sort()
}

/** Bind a reply to the current question, proposal, candidates, risk, evidence and independent stance. */
export function decisionKey(checkpoint, issue, review) {
  return JSON.stringify([issue, checkpoint.phase, checkpoint.objective, normalized(checkpoint.question), normalized(checkpoint.proposal),
    checkpoint.options.map(({ id, name, detail, benefit, risk, evidenceIds }) =>
      JSON.stringify([id, name, detail, benefit, risk, evidenceIds?.slice().sort()])).sort(),
    checkpoint.flags.slice().sort(), contextOf(checkpoint), evidenceKey(checkpoint), review?.severity, review?.stance,
    review?.findings.map(item => item.kind).sort()])
}

export function sameProposal(left, right) {
  return normalized(left.proposal) === normalized(right.proposal)
}
