import { test } from 'node:test'
import assert from 'node:assert/strict'
import { mkdtemp, readFile, appendFile, rm, writeFile } from 'node:fs/promises'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { savePaper, saveAnalysis, saveSummary, saveRelations, listPapers, listRelations, listSummaries } from './store.mjs'

test('repeat and concurrent writes preserve notes and identify aliases', async () => {
  const root = await mkdtemp(join(tmpdir(), 'literature-'))
  try {
    const input = { id: 'https://doi.org/10.1234/ABC', title: 'A Paper', authors: ['Jane Doe'], source: 'https://example.org', aliases: ['https://arxiv.org/abs/2401.12345v2'] }
    const copies = await Promise.all(Array.from({ length: 8 }, () => savePaper(root, input)))
    assert.equal(copies.filter(p => p.status === 'created').length, 1)
    const p = copies[0]
    await appendFile(join(root, p.path), '\nMy notes.\n')
    assert.equal((await savePaper(root, { ...input, id: 'arxiv:2401.12345v3', title: 'A different title' })).id, p.id)
    assert.match(await readFile(join(root, p.path), 'utf8'), /My notes\./)
    assert.equal((await listPapers(root)).length, 1)
    const a = await saveAnalysis(root, { paperId: p.id, analysis: 'First\nsecond', evidence: 'source' })
    await appendFile(join(root, a.path), 'Human notes.\n')
    assert.equal((await saveAnalysis(root, { paperId: p.id, analysis: 'Rephrased', evidence: 'other' })).status, 'existing')
    assert.match(await readFile(join(root, a.path), 'utf8'), /Human notes\./)
    const q = await savePaper(root, { id: 'https://openalex.org/W123', title: 'Another', authors: ['Jane Doe'], source: 'source' })
    const edge = { kind: 'shared_author', from: p.id, to: q.id, author: 'Jane Doe', evidence: 'both papers' }
    assert.equal((await saveRelations(root, { relations: [edge] }))[0].status, 'created')
    assert.equal((await saveRelations(root, { relations: [{ ...edge, from: q.id, to: p.id, author: 'JANE DOE', evidence: 'different' }] }))[0].status, 'existing')
    await assert.rejects(saveRelations(root, { relations: [{ ...edge, to: 'openalex:W999' }] }), /Unknown paper/)
    await assert.rejects(saveRelations(root, { relations: [{ ...edge, to: p.id }] }), /Self relation/)
  } finally { await rm(root, { recursive: true, force: true }) }
})

test('normalizes identifiers without merging conflicting papers or parsing notes as metadata', async () => {
  const root = await mkdtemp(join(tmpdir(), 'literature-'))
  try {
    const data = { title: 'Same title', authors: ['A Author'], source: 'source' }
    await writeFile(join(root, '.literature.lock'), '2147483647\n')
    const first = await savePaper(root, { ...data, id: '2401.12345v1' })
    assert.equal((await savePaper(root, { ...data, id: 'https://doi.org/10.48550/arXiv.2401.12345v4' })).id, first.id)
    const second = await savePaper(root, { ...data, id: 'arxiv:2401.54321' })
    assert.notEqual(first.id, second.id)
    await appendFile(join(root, first.path), '\n- Alias: an ordinary note\n')
    await savePaper(root, { ...data, id: '2401.12345', aliases: ['https://openalex.org/W777'] })
    assert.match(await readFile(join(root, first.path), 'utf8'), /- Alias: an ordinary note/ )
    assert.deepEqual((await listPapers(root)).find(p => p.id === first.id).aliases, ['openalex:w777'])
    assert.equal((await listPapers(root)).length, 2)
    const acl = await savePaper(root, { ...data, title: 'ACL paper', id: 'https://aclanthology.org/2023.acl-long.1.pdf' })
    assert.equal((await savePaper(root, { ...data, title: 'ACL paper', id: 'acl:2023.acl-long.1' })).id, acl.id)
    const oa = await savePaper(root, { ...data, title: 'OA paper', id: 'https://openalex.org/W123' })
    assert.equal((await savePaper(root, { ...data, title: 'OA paper', id: 'openalex:w123' })).id, oa.id)
    await assert.rejects(savePaper(root, { ...data, id: 'junk 10.1234/example' }), /Invalid identifier/)
    await assert.rejects(saveRelations(root, { relations: [{ kind: 'shared_author', from: first.id, to: second.id, author: 'Someone Else', evidence: 'source' }] }), /Shared author/)
  } finally { await rm(root, { recursive: true, force: true }) }
})

test('retains record paths after title edits and ignores unrelated documents', async () => {
  const root = await mkdtemp(join(tmpdir(), 'literature-'))
  try {
    const data = { title: 'Original title', authors: ['A Author'], source: 'source' }
    const first = await savePaper(root, { ...data, id: 'W12345' })
    const second = await savePaper(root, { ...data, title: 'Second', id: 'N19-1423' })
    assert.equal((await savePaper(root, { ...data, title: 'Second', id: 'ACL Anthology: N19-1423' })).id, second.id)
    const analysisInput = { paperId: first.id, analysis: 'Analysis', evidence: 'Evidence' }
    const edgeInput = { relations: [{ kind: 'cites', from: first.id, to: second.id, evidence: 'Evidence' }] }
    const analysis = await saveAnalysis(root, analysisInput)
    const [edge] = await saveRelations(root, edgeInput)
    const file = join(root, first.path)
    const body = await readFile(file, 'utf8')
    await writeFile(file, body.replace('- Title: "Original title"', '- Title: "Edited title"'))
    await writeFile(join(root, 'papers', 'README.md'), '# My reading notes\n')
    assert.equal((await listPapers(root)).length, 2)
    assert.deepEqual(await saveAnalysis(root, analysisInput), { ...analysis, status: 'existing' })
    assert.deepEqual((await saveRelations(root, edgeInput))[0], { ...edge, status: 'existing' })
    await writeFile(join(root, 'papers', 'broken.md'), '<!-- literature-metadata -->\n')
    await assert.rejects(listPapers(root), /Malformed record/)
  } finally { await rm(root, { recursive: true, force: true }) }
})

test('retains case in publisher URL paths and queries', async () => {
  const root = await mkdtemp(join(tmpdir(), 'literature-'))
  try {
    const first = await savePaper(root, { id: 'https://Example.org/Paper/ABC?Token=AbC', title: 'First', authors: ['A'], source: 'source' })
    assert.equal(first.id, 'https://example.org/Paper/ABC?Token=AbC')
    const second = await savePaper(root, { id: 'https://example.org/Paper/abc?Token=AbC', title: 'Second', authors: ['B'], source: 'source' })
    assert.notEqual(first.id, second.id)
  } finally { await rm(root, { recursive: true, force: true }) }
})

test('stores a source-scoped summary beside the analysis and reuses it by alias', async () => {
  const root = await mkdtemp(join(tmpdir(), 'literature-'))
  try {
    const paper = await savePaper(root, {
      id: 'arxiv:2401.12345', aliases: ['doi:10.1234/summary'],
      title: 'A Paper', authors: ['Jane Doe'], source: 'https://arxiv.org/abs/2401.12345',
    })
    const input = { paperId: paper.id, summary: 'This paper studies a research question.', coverage: 'abstract', evidence: 'https://arxiv.org/abs/2401.12345, Abstract' }
    await assert.rejects(saveSummary(root, { ...input, paperId: 'arxiv:2401.54321' }), /Unknown paper/)
    await assert.rejects(saveSummary(root, { ...input, coverage: 'metadata' }), /Invalid summary coverage/)
    await assert.rejects(saveSummary(root, { ...input, evidence: ' ' }), /Invalid evidence/)
    const analysis = await saveAnalysis(root, { paperId: paper.id, analysis: 'Research relevance', evidence: input.evidence })
    const saved = await saveSummary(root, input)
    assert.equal(saved.status, 'created')
    assert.match(saved.path, /^summaries\//)
    assert.match(analysis.path, /^analyses\//)
    const file = join(root, saved.path)
    await appendFile(file, 'My reading notes.\n')
    const original = await readFile(file, 'utf8')
    assert.ok(original.includes(`../${paper.path}`))
    assert.ok(original.includes(input.summary))
    assert.ok(original.includes('## 资料范围\n\n摘要'))
    assert.ok(original.includes(input.evidence))
    assert.deepEqual(await saveSummary(root, { ...input, paperId: 'doi:10.1234/summary', summary: 'A different draft.' }), { ...saved, status: 'existing' })
    assert.equal(await readFile(file, 'utf8'), original)
  } finally { await rm(root, { recursive: true, force: true }) }
})

test('lists saved summaries keyed by paper ID and skips papers without one', async () => {
  const root = await mkdtemp(join(tmpdir(), 'literature-'))
  try {
    assert.deepEqual(await listSummaries(root), [])
    const first = await savePaper(root, { id: 'arxiv:2401.00001', title: 'First paper', authors: ['Jane Doe'], source: 'source' })
    const second = await savePaper(root, { id: 'arxiv:2401.00002', aliases: ['doi:10.1234/second'], title: 'Second paper', authors: ['John Doe'], source: 'source' })
    await saveSummary(root, { paperId: first.id, summary: 'First summary', coverage: 'full_text', evidence: 'https://example.org/first' })
    await saveSummary(root, { paperId: 'doi:10.1234/second', summary: 'Second summary', coverage: 'abstract', evidence: 'source' })
    const listed = await listSummaries(root)
    assert.deepEqual(listed.map(entry => entry.paperId).sort(), [first.id, second.id].sort())
    assert.deepEqual(listed.find(entry => entry.paperId === first.id), {
      paperId: first.id, content: 'First summary', coverage: '全文', evidence: 'https://example.org/first',
    })
    assert.equal(listed.find(entry => entry.paperId === second.id).coverage, '摘要')
  } finally { await rm(root, { recursive: true, force: true }) }
})

test('lists relations with resolved endpoints, authors, and evidence', async () => {
  const root = await mkdtemp(join(tmpdir(), 'literature-'))
  try {
    assert.deepEqual(await listRelations(root), [])
    const cited = await savePaper(root, { id: 'arxiv:1706.03762', title: 'Attention Is All You Need', authors: ['Jane Doe'], source: 'source' })
    const citing = await savePaper(root, { id: 'arxiv:1810.04805', title: 'BERT', authors: ['John Doe', 'Jane Doe'], source: 'source' })
    await saveRelations(root, { relations: [
      { kind: 'cites', from: citing.id, to: cited.id, evidence: 'BERT builds on the Transformer encoder.' },
      { kind: 'shared_author', from: cited.id, to: citing.id, author: 'Jane Doe', evidence: 'Both papers list Jane Doe.' },
    ] })
    const edges = (await listRelations(root)).sort((a, b) => a.kind.localeCompare(b.kind))
    assert.deepEqual(edges, [
      { kind: 'cites', from: citing.id, to: cited.id, author: '', evidence: 'BERT builds on the Transformer encoder.' },
      { kind: 'shared_author', from: cited.id, to: citing.id, author: 'Jane Doe', evidence: 'Both papers list Jane Doe.' },
    ])
    await writeFile(join(root, 'relations', 'broken.md'), '# cites\n\n- From: [missing](../papers/unknown-paper.md)\n\n## 证据\n\nx\n\n## 笔记\n\n')
    await assert.rejects(listRelations(root), /references unknown paper/)
  } finally { await rm(root, { recursive: true, force: true }) }
})
