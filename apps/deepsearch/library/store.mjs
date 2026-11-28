/** A create-only Markdown literature store. Paths in receipts are relative to root. */
import { mkdir, readdir, readFile, writeFile, link, unlink, stat } from 'node:fs/promises'
import { createHash, randomUUID } from 'node:crypto'
import { join } from 'node:path'
import { createRequire } from 'node:module'

const require = createRequire(new URL('../../cli/package.json', import.meta.url))
const { withFileLock, writeFileAtomic } = require('@deepseek-ai/dsh-atomic-write')

/** Supported levels of source coverage for a paper summary. */
export const SUMMARY_COVERAGE = Object.freeze({
  full_text: '全文',
  abstract: '摘要',
  excerpt: '部分原文',
  provided_description: '提供的内容简介',
})

const hash = value => createHash('sha256').update(value).digest('hex').slice(0, 20)
const text = (value, name) => {
  if (typeof value !== 'string' || !value.trim() || /[\x00-\x1f\x7f]/.test(value)) throw new Error(`Invalid ${name}`)
  return value.trim()
}
const prose = (value, name) => {
  if (typeof value !== 'string' || !value.trim() || /[\x00-\x08\x0b\x0c\x0e-\x1f\x7f]/.test(value)) throw new Error(`Invalid ${name}`)
  return value.trim()
}
const norm = value => value.normalize('NFKC').toLowerCase().replace(/[^\p{L}\p{N}]+/gu, ' ').trim()
const key = value => {
  const original = text(value, 'identifier')
  let v = original.toLowerCase()
  try { v = decodeURIComponent(v) } catch { throw new Error('Invalid identifier encoding') }
  const arxiv = v.match(/^(?:(?:https?:\/\/(?:www\.)?arxiv\.org\/(?:abs|pdf)\/|arxiv:|https?:\/\/(?:dx\.)?doi\.org\/10\.48550\/arxiv\.|doi:10\.48550\/arxiv\.|10\.48550\/arxiv\.)?)(\d{4}\.\d{4,5}|[a-z.-]+\/\d{7})(?:v\d+)?(?:\.pdf)?$/)
  if (arxiv) return `arxiv:${arxiv[1]}`
  const doi = v.match(/^(?:(?:https?:\/\/(?:dx\.)?doi\.org\/)|doi:\s*)?(10\.\d{4,9}\/[^\s?#]+)$/)
  if (doi) return `doi:${doi[1]}`
  const openalex = v.match(/^(?:https?:\/\/(?:www\.)?openalex\.org\/|openalex:)?(w\d+)\/?$/)
  if (openalex) return `openalex:${openalex[1]}`
  const acl = v.match(/^(?:https?:\/\/(?:www\.)?aclanthology\.org\/|acl:|acl anthology:\s*)([a-z0-9.-]+)\/?$/)
  if (acl) return `acl:${acl[1].replace(/\.pdf$/, '')}`
  if (/^[a-z]\d{2}-\d{4,}$/.test(v)) return `acl:${v}`
  if (/^title:[^\x00-\x1f]+\|[^\x00-\x1f]+$/.test(v)) return v
  if (/^https?:\/\//.test(v)) {
    const url = new URL(original)
    if (url.username || url.password || !url.hostname || url.pathname.includes('..')) throw new Error('Invalid identifier')
    url.hash = ''
    return url.href.replace(/\/$/, '')
  }
  throw new Error('Invalid identifier')
}
const slug = s => norm(s).replace(/ /g, '-').slice(0, 55) || 'paper'
const line = (name, value) => `- ${name}: ${JSON.stringify(value)}\n`
const field = (body, name) => {
  const match = body.match(new RegExp(`^- ${name}: (.+)$`, 'm'))
  if (!match) throw new Error(`Malformed record: missing ${name}`)
  try { return JSON.parse(match[1]) } catch { throw new Error(`Malformed record: invalid ${name}`) }
}
async function locked(root, fn) {
  await mkdir(root, { recursive: true })
  return withFileLock(join(root, '.literature'), fn, { waitMs: 30000 })
}
async function publish(root, path, body) {
  await mkdir(join(root, path, '..'), { recursive: true })
  const temporary = join(root, path + '.' + randomUUID() + '.tmp')
  await writeFile(temporary, body, { flag: 'wx' })
  try {
    await link(temporary, join(root, path))
    return 'created'
  } catch (error) {
    if (error.code === 'EEXIST') return 'existing'
    throw error
  } finally {
    await unlink(temporary)
  }
}
async function establishedPath(root, directory, display, identity) {
  const suffix = `-${hash(identity)}.md`
  let names
  try {
    names = await readdir(join(root, directory))
  } catch (error) {
    if (error.code !== 'ENOENT') throw error
    names = []
  }
  const matches = names.filter(name => name.endsWith(suffix))
  if (matches.length > 1) throw new Error(`Duplicate records for ${directory}/${suffix}`)
  return `${directory}/${matches[0] || display + suffix}`
}

async function papers(root) {
  let names
  try { names = await readdir(join(root, 'papers')) } catch (e) { if (e.code === 'ENOENT') return []; throw e }
  return Promise.all(names.filter(n => n.endsWith('.md')).sort().map(async name => {
    const path = `papers/${name}`
    const body = await readFile(join(root, path), 'utf8')
    const metadata = body.match(/<!-- literature-metadata -->\n([\s\S]*?)<!-- end-literature-metadata -->/)
    if (!metadata) {
      if (body.includes('<!-- literature-metadata -->')) throw new Error(`Malformed record: ${path}`)
      return null
    }
    const data = metadata[1]
    const aliases = [...data.matchAll(/^- Alias: (.+)$/gm)].map(m => JSON.parse(m[1]))
    return { id: field(data, 'ID'), title: field(data, 'Title'), authors: field(data, 'Authors'), year: field(data, 'Year'), source: field(data, 'Source'), aliases, path }
  })).then(records => records.filter(Boolean))
}
export async function listPapers(root) { return papers(root) }

/**
 * List stored papers whose author names contain the normalized query.
 * @param {string} root Library directory.
 * @param {string} author Author name or part of a name. Blank queries return no results.
 * @returns {Promise<Awaited<ReturnType<typeof listPapers>>>} Matching paper records.
 */
export async function findPapersByAuthor(root, author) {
  const query = norm(author)
  if (!query) return []
  return (await papers(root)).filter(paper => paper.authors.some(name => norm(name).includes(query)))
}

/**
 * Read a paper and its saved content summary. A paper can exist before a summary is saved.
 * @param {string} root Library directory.
 * @param {string} paperId ID or alias of the paper.
 * @returns {Promise<{paper: Awaited<ReturnType<typeof listPapers>>[number], summary: {content: string, coverage?: string, evidence?: string} | null}>} Paper and optional summary.
 */
const summarySections = body => {
  const sections = body.replaceAll('\r\n', '\n').match(/^## 内容总结\n\n([\s\S]*?)\n\n## 资料范围\n\n([^\n]+)\n\n## 来源\n\n([\s\S]*?)\n## 笔记/m)
  return sections ? { content: sections[1].trim(), coverage: sections[2], evidence: sections[3].trim() } : { content: body.trim() }
}

/**
 * Read a paper and its saved content summary. A paper can exist before a summary is saved.
 * @param {string} root Library directory.
 * @param {string} paperId ID or alias of the paper.
 * @returns {Promise<{paper: Awaited<ReturnType<typeof listPapers>>[number], summary: {content: string, coverage?: string, evidence?: string} | null}>} Paper and optional summary.
 */
export async function readPaperDetails(root, paperId) {
  const paper = await findPaper(root, key(paperId))
  const path = await establishedPath(root, 'summaries', slug(paper.title), paper.id)
  let body
  try {
    body = await readFile(join(root, path), 'utf8')
  } catch (error) {
    if (error.code === 'ENOENT') return { paper, summary: null }
    throw error
  }
  return { paper, summary: summarySections(body) }
}

/**
 * Read every saved content summary keyed by canonical paper ID.
 * @param {string} root Library directory.
 * @returns {Promise<Array<{paperId: string, content: string, coverage?: string, evidence?: string}>>} One entry per paper that has a summary.
 */
export async function listSummaries(root) {
  const all = await papers(root)
  const entries = await Promise.all(all.map(async paper => {
    const path = await establishedPath(root, 'summaries', slug(paper.title), paper.id)
    let body
    try {
      body = await readFile(join(root, path), 'utf8')
    } catch (error) {
      if (error.code === 'ENOENT') return null
      throw error
    }
    return { paperId: paper.id, ...summarySections(body) }
  }))
  return entries.filter(Boolean)
}

const relationKind = heading => heading === 'cites' ? 'cites' : heading === 'shared author' ? 'shared_author' : null

/**
 * List stored relations with endpoints resolved to canonical paper IDs.
 * @param {string} root Library directory.
 * @returns {Promise<Array<{kind: 'shared_author' | 'cites', from: string, to: string, author: string, evidence: string}>>} Edges sorted by relation file name.
 */
export async function listRelations(root) {
  let names
  try { names = await readdir(join(root, 'relations')) } catch (e) { if (e.code === 'ENOENT') return []; throw e }
  const byPath = new Map((await papers(root)).map(paper => [paper.path, paper]))
  const endpoint = (body, path, name) => {
    const match = body.match(new RegExp(`^- ${name}: \\[(.+)\\]\\((.+)\\)$`, 'm'))
    if (!match) throw new Error(`Malformed record: ${path} missing ${name}`)
    const paper = byPath.get(match[2].replace(/^\.\.\//, ''))
    if (!paper) throw new Error(`Malformed record: ${path} references unknown paper`)
    return paper.id
  }
  return Promise.all(names.filter(n => n.endsWith('.md')).sort().map(async name => {
    const path = `relations/${name}`
    const body = (await readFile(join(root, path), 'utf8')).replaceAll('\r\n', '\n')
    const kind = relationKind(body.match(/^# (.+)$/m)?.[1] ?? '')
    if (!kind) throw new Error(`Malformed record: ${path} has invalid relation kind`)
    return {
      kind,
      from: endpoint(body, path, 'From'),
      to: endpoint(body, path, 'To'),
      author: body.match(/^- Author: (.+)$/m)?.[1] ?? '',
      evidence: body.match(/^## 证据\n\n([\s\S]*?)\n\n## 笔记/m)?.[1]?.trim() ?? '',
    }
  }))
}

async function findPaper(root, id) {
  const paper = (await papers(root)).find(p => [p.id, ...p.aliases].some(value => key(value) === id))
  if (!paper) throw new Error('Unknown paper')
  return paper
}

export async function savePaper(root, input) {
  const title = text(input.title, 'title'), source = text(input.source, 'source')
  if (!Array.isArray(input.authors) || !input.authors.length) throw new Error('Invalid authors')
  const authors = input.authors.map(a => text(a, 'author'))
  const year = input.year == null ? '' : text(input.year, 'year')
  if (input.aliases != null && !Array.isArray(input.aliases)) throw new Error('Invalid aliases')
  const primary = input.id ? [key(input.id)] : []
  const aliases = (input.aliases || []).map(key).filter(id => /^(?:doi|arxiv|openalex|acl):/.test(id))
  const ids = [...new Set([...primary, ...aliases])]
  const fallback = `title:${norm(title)}|${norm(authors[0])}`
  if (!ids.length) ids.push(fallback)
  return locked(root, async () => {
    const all = await papers(root)
    const matches = all.filter(p => {
      const existing = [p.id, ...p.aliases].map(key)
      if (existing.some(a => ids.includes(a))) return true
      const conflict = ids.some(id => existing.some(old => id.split(':')[0] === old.split(':')[0] && !id.startsWith('title:') && id !== old))
      return !conflict && norm(p.title) === norm(title) && norm(p.authors[0]) === norm(authors[0])
    })
    if (matches.length > 1) throw new Error('Identifiers match multiple papers')
    if (matches.length) {
      const p = matches[0], known = new Set([p.id, ...p.aliases].map(key))
      const additions = ids.filter(id => !known.has(id))
      if (additions.length) {
        const file = join(root, p.path)
        const body = await readFile(file, 'utf8')
        await writeFileAtomic(file, body.replace('<!-- end-literature-metadata -->', `${additions.map(id => line('Alias', id)).join('')}<!-- end-literature-metadata -->`), { mode: (await stat(file)).mode & 0o777 })
      }
      return { id: p.id, path: p.path, status: 'existing' }
    }
    const id = ids[0], path = `papers/${slug(title)}-${hash(id)}.md`
    const body = `# ${title}\n\n<!-- literature-metadata -->\n${line('ID', id)}${line('Title', title)}${line('Authors', authors)}${line('Year', year)}${line('Source', source)}${ids.slice(1).map(a => line('Alias', a)).join('')}<!-- end-literature-metadata -->\n\n## 笔记\n\n`
    return { id, path, status: await publish(root, path, body) }
  })
}
async function savePaperDocument(root, id, directory, render) {
  return locked(root, async () => {
    const p = await findPaper(root, id)
    const path = await establishedPath(root, directory, slug(p.title), p.id)
    return { paperId: p.id, path, status: await publish(root, path, render(p)) }
  })
}

/**
 * Save a query-specific analysis for an existing paper, preserving an earlier analysis.
 * @param {string} root Library directory.
 * @param {{paperId: string, analysis: string, evidence: string}} input Analysis and its source evidence.
 * @returns {Promise<{paperId: string, path: string, status: 'created' | 'existing'}>} Canonical paper ID and relative file receipt.
 */
export async function saveAnalysis(root, input) {
  const id = key(input.paperId), analysis = prose(input.analysis, 'analysis'), evidence = prose(input.evidence, 'evidence')
  return savePaperDocument(root, id, 'analyses', p =>
    `# Analysis: ${p.title}\n\nPaper: [${p.title}](../${p.path})\n\n## 分析\n\n${analysis}\n\n## 证据\n\n${evidence}\n\n## 笔记\n\n`)
}

/**
 * Save a source-grounded summary once per paper, preserving earlier summaries and notes.
 * @param {string} root Library directory.
 * @param {{paperId: string, summary: string, coverage: keyof typeof SUMMARY_COVERAGE, evidence: string}} input Summary, source coverage, and evidence.
 * @returns {Promise<{paperId: string, path: string, status: 'created' | 'existing'}>} Canonical paper ID and relative file receipt.
 */
export async function saveSummary(root, input) {
  const id = key(input.paperId), summary = prose(input.summary, 'summary'), evidence = prose(input.evidence, 'evidence')
  const coverage = SUMMARY_COVERAGE[input.coverage]
  if (!Object.hasOwn(SUMMARY_COVERAGE, input.coverage)) throw new Error('Invalid summary coverage')
  return savePaperDocument(root, id, 'summaries', p =>
    `# ${p.title}\n\n[论文记录](../${p.path})\n\n## 内容总结\n\n${summary}\n\n## 资料范围\n\n${coverage}\n\n## 来源\n\n${evidence}\n\n## 笔记\n\n`)
}

export async function saveRelations(root, input) {
  if (!Array.isArray(input.relations)) throw new Error('Invalid relations')
  return locked(root, async () => {
    const all = await papers(root)
    const resolve = id => {
      const normalized = key(id)
      const paper = all.find(p => [p.id, ...p.aliases].some(alias => key(alias) === normalized))
      if (!paper) throw new Error('Unknown paper')
      return paper
    }
    const edges = input.relations.map(r => {
      if (!['shared_author', 'cites'].includes(r.kind)) throw new Error('Invalid relation kind')
      let from = resolve(r.from), to = resolve(r.to)
      if (from.id === to.id) throw new Error('Self relation')
      const author = r.kind === 'shared_author' ? text(r.author, 'author') : ''
      if (author && (!from.authors.some(a => norm(a) === norm(author)) || !to.authors.some(a => norm(a) === norm(author)))) throw new Error('Shared author not listed on both papers')
      const evidence = prose(r.evidence, 'evidence')
      if (r.kind === 'shared_author' && from.id > to.id) [from, to] = [to, from]
      return { kind: r.kind, from, to, author, evidence }
    })
    const receipts = []
    for (const e of edges) {
      const display = `${slug(e.from.title).slice(0, 25)}--${slug(e.to.title).slice(0, 25)}`
      const identity = JSON.stringify([e.kind, e.from.id, e.to.id, norm(e.author)])
      const path = await establishedPath(root, 'relations', display, identity)
      const body = `# ${e.kind.replace('_', ' ')}\n\n- From: [${e.from.title}](../${e.from.path})\n- To: [${e.to.title}](../${e.to.path})\n${e.author ? `- Author: ${e.author}\n` : ''}\n## 证据\n\n${e.evidence}\n\n## 笔记\n\n`
      receipts.push({ kind: e.kind, from: e.from.id, to: e.to.id, path, status: await publish(root, path, body) })
    }
    return receipts
  })
}
