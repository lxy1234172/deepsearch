/** Deterministic source and decision packets for unit tests, bridge replay, and evaluation. */
export const papers = [
  { id: 'arxiv:2401.00123', source: 'https://example.org/method', excerpt: 'Mock paper A, Table 2: method gains 3 points on corpus X.' },
  { id: 'doi:10.1000/second', source: 'https://example.org/replication', excerpt: 'Mock paper B, Table 1: replication uses corpus Y and metric Z.' },
]
export function packet(phase, flags = [], extra = {}) {
  return { phase, objective: 'literature', flags, evidence: phase === 'scope' ? [] : papers, completed: [],
    question: 'Which evaluation scope should be used?',
    proposal: 'Compare retrieval methods on public evidence.',
    options: [{ id: 'public', name: 'Public datasets', detail: 'Limit evidence to reproducible public datasets.' },
      { id: 'all', name: 'All datasets', detail: 'Include reports using private collections with explicit caveats.' }],
    recommended: 'public', rationale: 'Public data supports reproducibility.', ...extra }
}
export function assessment(extra = {}) {
  return { kind: 'method', impact: 'low', reversibility: 'easy', coverage: 'adequate',
    consequence: 'Repeat the analysis on the same public corpus.', ...extra }
}
export const pass = { severity: 'pass', stance: 'supports', findings: [] }
