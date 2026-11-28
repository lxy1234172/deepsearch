import assert from 'node:assert/strict'
import { readFile } from 'node:fs/promises'
import { test } from 'node:test'
import { JSDOM } from 'jsdom'
import { renderMarkdown } from './report.mjs'

test('renders the bundled research report with tables, emphasis, citations, and the full receipt', async () => {
  const source = await readFile(new URL('../samples/llm-hallucination.md', import.meta.url), 'utf8')
  const { document } = new JSDOM().window
  const report = renderMarkdown(document, source)

  assert.match(report.querySelector('h1').textContent, /LLM 幻觉/)
  const emphasized = [...report.querySelectorAll('strong')].map(node => node.textContent)
  assert.ok(emphasized.includes('10 篇代表性论文'))
  assert.ok(emphasized.includes('内在幻觉（与源矛盾）/ 外在幻觉（源无法验证但可能事实正确）'))
  assert.ok(emphasized.includes('「未检出」不能当作「不存在」'))
  assert.equal(report.querySelector('.table-scroll table tbody').rows.length, 10)
  assert.ok(report.querySelector('a[href="https://doi.org/10.1145/3571730"]'))
  assert.match(report.textContent, /本次文献库写入：论文 10 新建/)
})

test('renders useful Markdown without promoting raw HTML or automatically fetching images', () => {
  const { document } = new JSDOM().window
  const report = renderMarkdown(document, [
    '<script>doSomething()</script>',
    '',
    '> 引用 **加粗** 与 *斜体*',
    '',
    '- 第一项',
    '- 第二项',
    '',
    '```js',
    'const item = 42',
    '```',
    '',
    '[链接](https://example.org) [脚本](javascript:alert%281%29) [文件](file:///private/file)',
    '',
    '![实验图](https://example.org/chart.png)',
  ].join('\n'))

  assert.equal(report.querySelector('script, img, a[href^="javascript:"], a[href^="file:"]'), null)
  assert.match(report.textContent, /<script>/)
  assert.equal(report.querySelector('blockquote strong').textContent, '加粗')
  assert.equal(report.querySelector('blockquote em').textContent, '斜体')
  assert.equal(report.querySelectorAll('li').length, 2)
  assert.match(report.querySelector('pre code').textContent, /const item = 42/)
  assert.equal(report.querySelector('a[href="https://example.org/chart.png"]').textContent, '实验图')
})
