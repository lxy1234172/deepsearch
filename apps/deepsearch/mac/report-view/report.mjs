/** Render persisted and streaming research turns in the local WebKit document. */
import { cjkFriendlyStrong } from '@deepseek-ai/dsh-client-ui-primitives/src/markdown/cjkFriendlyStrong.ts'
import { micromark } from 'micromark'
import { gfm, gfmHtml } from 'micromark-extension-gfm'

const options = {
  allowDangerousHtml: false,
  allowDangerousProtocol: false,
  extensions: [gfm({ singleTilde: false }), cjkFriendlyStrong()],
  htmlExtensions: [gfmHtml()],
}
const webURL = /^https?:\/\//i

/**
 * Render Markdown with no automatic requests to sources cited by the report.
 * @param {Document} document - The document that will display the fragment.
 * @param {string} source - Markdown supplied by the research runner.
 * @returns {DocumentFragment} Markup containing only elements produced by the Markdown compiler.
 */
export function renderMarkdown(document, source) {
  const template = document.createElement('template')
  template.innerHTML = micromark(source, options)
  for (const image of template.content.querySelectorAll('img')) {
    const url = image.getAttribute('src')
    const title = image.alt || '查看图片'
    if (url && webURL.test(url)) {
      const link = document.createElement('a')
      link.setAttribute('href', url)
      link.textContent = title
      image.replaceWith(link)
    } else {
      image.replaceWith(title)
    }
  }
  for (const link of template.content.querySelectorAll('a')) {
    const url = link.getAttribute('href')
    if (!url || !webURL.test(url)) link.removeAttribute('href')
  }
  for (const table of template.content.querySelectorAll('table')) {
    const wrapper = document.createElement('div')
    wrapper.className = 'table-scroll'
    wrapper.setAttribute('role', 'region')
    wrapper.setAttribute('aria-label', '报告表格')
    wrapper.tabIndex = 0
    table.replaceWith(wrapper)
    wrapper.append(table)
  }
  return template.content
}

let previousTurns = []

/**
 * Update the transcript, keeping unchanged turns mounted. Follow incremental output only at the end.
 * @param {{question: string, report: string, state: string, label: string}[]} turns - Saved and pending turns.
 * @param {number | null} scrollTo - The index of a question to reveal.
 * @param {boolean} followOutput - Whether the pending research run appended output.
 */
export function updateTranscript(turns, scrollTo, followOutput) {
  const main = document.querySelector('main')
  const follow = followOutput
    && document.documentElement.scrollHeight - window.innerHeight - window.scrollY <= 8
  for (const [index, turn] of turns.entries()) {
    const previous = previousTurns[index]
    let article = main.children[index]
    if (!article) {
      article = document.createElement('article')
      article.append(document.createElement('h2'), document.createElement('div'), document.createElement('div'))
      article.children[0].className = 'question'
      article.children[1].className = 'report-label'
      article.children[2].className = 'markdown'
      main.append(article)
    }
    const [question, label, report] = article.children
    if (previous?.question !== turn.question) question.textContent = turn.question
    if (previous?.state !== turn.state || previous?.label !== turn.label) {
      label.textContent = turn.label
      label.className = `report-label ${turn.state}`
      label.hidden = !turn.label
    }
    if (previous?.report !== turn.report) report.replaceChildren(renderMarkdown(document, turn.report))
  }
  while (main.children.length > turns.length) main.lastElementChild.remove()
  previousTurns = turns
  if (scrollTo !== null) main.children[scrollTo]?.scrollIntoView({ block: 'start' })
  else if (follow) window.scrollTo(0, document.documentElement.scrollHeight)
}
