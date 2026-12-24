import { readFileSync, writeFileSync } from 'node:fs'
import { resolve } from 'node:path'
import { pathToFileURL } from 'node:url'

export function render(path) {
  const results = JSON.parse(readFileSync(path, 'utf8'))
  const template = readFileSync(new URL('scroll-report.html', import.meta.url), 'utf8')
  const data = JSON.stringify(results).replaceAll('<', '\\u003c')
  const html = template.replace('__SCROLL_RESULTS__', () => data)
  const output = resolve(path, '../PiploScroll.html')
  writeFileSync(output, html)
  console.log(output)
}

if (process.argv[1] && pathToFileURL(process.argv[1]).href === import.meta.url) render(resolve(process.argv[2]))
