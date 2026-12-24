// Build from checked-in Markdown. See Docs/Operations.md for pinned tool versions.
import { readFile, writeFile, stat } from 'node:fs/promises'
import { fileURLToPath } from 'node:url'
import { createRequire } from 'node:module'
import { marked } from '../.build/handbook/node_modules/marked/lib/marked.esm.js'

const root = new URL('../Docs/', import.meta.url)
const tools = createRequire(new URL('../.build/handbook/package.json', import.meta.url))
const { chromium } = tools('playwright-core')
const chapters = ['Architecture', 'RuntimeFlows', 'EntityRelationships', 'DataDictionary', 'RefreshRates', 'Operations']
const template = await readFile(new URL('./handbook.html', import.meta.url), 'utf8')
const pages = await Promise.all(chapters.map(async chapter => ({
  chapter, html: marked.parse(await readFile(new URL(chapter + '.md', root), 'utf8')),
})))

const browser = await chromium.launch({ channel: 'chrome', headless: true })
try {
  const page = await browser.newPage({ viewport: { width: 1440, height: 900 } })
  await page.route('**/*', route => route.abort())
  await page.setContent('<main style="width:1300px"></main>')
  await page.addScriptTag({ path: fileURLToPath(new URL('../.build/handbook/node_modules/mermaid/dist/mermaid.min.js', import.meta.url)) })
  const { content, count, references } = await page.evaluate(async pages => {
    mermaid.initialize({
      startOnLoad: false, securityLevel: 'strict', handDrawnSeed: 42, deterministicIds: true, deterministicIDSeed: 'hive',
      er: { rankSpacing: 110, nodeSpacing: 68 },
      theme: 'base', fontFamily: 'Arial, sans-serif',
      themeVariables: {
        primaryColor: '#f2edff', primaryBorderColor: '#7951d4', primaryTextColor: '#272043',
        lineColor: '#655783', secondaryColor: '#e3f8f4', tertiaryColor: '#fff3d3',
        actorBkg: '#ede8ff', actorBorder: '#856ace', noteBkgColor: '#fff6dc', noteBorderColor: '#e8b95f',
      },
    })
    const main = document.querySelector('main')
    const references = new Set()
    let count = 0
    for (const { chapter, html } of pages) {
      const article = document.createElement('article')
      article.id = chapter
      article.innerHTML = html
      main.append(article)
      for (const element of article.querySelectorAll('h2, h3, h4')) {
        element.id = chapter + '-' + element.textContent.toLowerCase().replace(/[^\p{L}\p{N} -]/gu, '').replaceAll(' ', '-')
      }
      for (const link of article.querySelectorAll('a[href]')) {
        const href = link.getAttribute('href')
        if (href.startsWith('https://') || href.startsWith('http://')) continue
        const [path, hash] = href.split('#')
        const target = path ? pages.find(item => item.chapter + '.md' === path)?.chapter : chapter
        if (target) link.setAttribute('href', '#' + target + (hash ? '-' + hash : ''))
        else if (path !== 'Handbook.html') references.add(path)
      }
      for (const table of article.querySelectorAll('table')) {
        const wrap = document.createElement('div')
        wrap.className = 'sheet'
        table.replaceWith(wrap)
        wrap.append(table)
      }
      for (const code of article.querySelectorAll('code.language-mermaid')) {
        const title = [...article.querySelectorAll('h2, h3')].filter(node =>
          node.compareDocumentPosition(code) & Node.DOCUMENT_POSITION_FOLLOWING).at(-1).textContent
        const { svg } = await mermaid.render('figure-' + (++count), code.textContent)
        const figure = document.createElement('figure')
        const pane = document.createElement('div')
        pane.className = 'pane'
        pane.innerHTML = svg
        const drawing = pane.querySelector('svg')
        if (!drawing || !drawing.viewBox.baseVal.width || drawing.querySelector('.error-icon')) throw Error(title)
        drawing.setAttribute('aria-label', title)
        drawing.setAttribute('role', 'img')
        drawing.style.maxWidth = drawing.viewBox.baseVal.width + 'px'
        const caption = document.createElement('figcaption')
        caption.textContent = 'Figure ' + count + ' · ' + title
        figure.append(caption, pane)
        code.parentElement.replaceWith(figure)
      }
    }
    for (const link of main.querySelectorAll('a[href^="#"]')) {
      if (!document.getElementById(link.hash.slice(1))) throw Error('Missing anchor ' + link.hash)
    }
    return { content: main.innerHTML, count, references: [...references] }
  }, pages)
  for (const path of references) await stat(new URL(path, root))
  const html = template.replace('<!-- CHAPTERS -->', () => content)
  await page.setContent(html)
  if (await page.locator('figure svg').count() < count || await page.locator('nav a').count() !== chapters.length) {
    throw Error('Incomplete reader')
  }
  await page.fill('input', 'MachineTransition')
  await page.locator('#hits a').first().waitFor({ timeout: 3000 })
  await writeFile(new URL('Handbook.html', root), html)
  console.log(chapters.length, 'chapters,', count, 'diagrams,', references.length, 'repository destinations')
} finally {
  await browser.close()
}
