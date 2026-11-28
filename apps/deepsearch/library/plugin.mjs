/** DeepSearch library tools registered in the normal Cordis tool registry. */
import { createRequire } from 'node:module'
import { realpathSync } from 'node:fs'
import { savePaper, saveAnalysis, saveSummary, saveRelations, listPapers, SUMMARY_COVERAGE } from './store.mjs'

const require = createRequire(new URL('../../cli/package.json', import.meta.url))
const baseRequire = createRequire(realpathSync(require.resolve('@deepseek-ai/dsh-base/package.json')))
const { defineTool } = await import(baseRequire.resolve('@deepseek-ai/dsh-tools'))
export const name = 'deepsearch-library'
export const inject = ['tools', 'subagents']

const string = description => ({ type: 'string', description })
const required = description => ({ ...string(description), required: true })
const strings = description => ({ type: 'array', items: { type: 'string' }, description })
const output = {
  schema: { type: 'string' },
  render: (_args, value) => [{ type: 'text', text: value }],
}
function root() {
  if (!process.env.DEEPSEARCH_LIBRARY_DIR) throw new Error('DEEPSEARCH_LIBRARY_DIR is required')
  return process.env.DEEPSEARCH_LIBRARY_DIR
}
function report(stage, records) {
  try {
    if (process.connected && process.send) {
      process.send({
        type: 'deepsearch-library-write', stage,
        records: records.map(({ id, paperId, path, status }) => ({ paperId: paperId ?? id, path, status })),
      }, () => {})
    }
  } catch {
    // A closed bridge does not undo a committed write.
  }
}
export function apply(ctx) {
  function register(name, description, parameters, execute, role) {
    ctx.tools.register(defineTool({
      name, description, parameters, output,
      async execute(args, exec) {
        if (role && (!exec.agent || ctx.subagents.namesOf(exec.agent).self !== role)) {
          throw new Error(`Delegate this write to ${role}.`)
        }
        return JSON.stringify(await execute(args))
      },
    }))
  }
  register('library_save_paper', 'Save a paper in the library and return its ID, path, and status.', {
    id: string('DOI, arXiv ID, or verified source identifier. Omit if unavailable; title and first author identify the paper.'),
    title: required('Paper title.'),
    authors: { ...strings('Author names.'), required: true },
    year: string('Publication year.'),
    source: required('Source or citation for this paper.'),
    aliases: strings('Verified stable alternative identifiers for the same paper.'),
  }, async args => {
    const receipt = await savePaper(root(), args)
    report('papers', [receipt])
    return receipt
  }, 'paper-search')
  register('library_save_analysis', 'Save an analysis for a library paper and return its path and status.', {
    paperId: required('ID of an existing paper.'),
    analysis: required('Analysis of the paper.'),
    evidence: required('Evidence supporting the analysis.'),
  }, async args => {
    const receipt = await saveAnalysis(root(), args)
    report('analyses', [receipt])
    return receipt
  }, 'paper-analysis')
  register('library_save_summary', 'Save a content summary for an existing paper and return its ID, path, and status.', {
    paperId: required('Canonical ID of the paper being summarized.'),
    summary: required('Content summary in the user’s language.'),
    coverage: { type: 'string', enum: Object.keys(SUMMARY_COVERAGE), required: true, description: 'Scope of the material read for this summary.' },
    evidence: required('Source URL or local path and the relevant section or excerpt when available.'),
  }, async args => {
    const receipt = await saveSummary(root(), args)
    report('summaries', [receipt])
    return receipt
  }, 'paper-summary')
  register('library_save_relations', 'Save evidence-supported paper relations and return a receipt for each relation.', {
    relations: {
      type: 'array', required: true, description: 'Relations to save.',
      items: { type: 'object', additionalProperties: false, properties: {
        kind: { type: 'string', enum: ['shared_author', 'cites'], required: true },
        from: required('Source paper ID.'),
        to: required('Target paper ID.'),
        author: string('Shared author name.'),
        evidence: required('Evidence for the relation.'),
      } },
    },
  }, async args => {
    const receipts = await saveRelations(root(), args)
    report('relations', receipts)
    return receipts
  }, 'paper-relations')
  register('library_find_papers', 'Find papers already in the library by title, author, alias, or ID.', {
    query: string('Case-insensitive text to match; omit to list all papers.'),
    offset: { type: 'integer', description: 'Zero-based result offset; defaults to 0.' },
  }, async ({ query, offset = 0 }) => {
    if (offset < 0) throw new Error('offset must be non-negative')
    const papers = await listPapers(root())
    const term = query?.trim().toLowerCase()
    const matches = term
      ? papers.filter(p => [p.id, p.title, ...p.authors, ...p.aliases].some(s => s.toLowerCase().includes(term)))
      : papers
    const papersPage = matches.slice(offset, offset + 30)
    const nextOffset = offset + papersPage.length
    return { papers: papersPage, total: matches.length, ...(nextOffset < matches.length ? { nextOffset } : {}) }
  })
  try {
    if (process.connected && process.send) process.send({ type: 'deepsearch-library-ready' }, () => {})
  } catch {
    // A closed bridge does not affect tool registration.
  }
}
