// Shared by the generator and the browser checks. Regeneration is only needed
// when a chapter, the template or the conversion logic actually changes.
import { createHash } from 'node:crypto'
import { readFile } from 'node:fs/promises'

const sources = {
  GettingStarted: 'Your first project',
  iOS: 'SwiftUI and iOS',
  Playback: 'Playback controls',
  Web: 'JavaScript and React',
  Scripting: 'Layer scripts',
  Accessibility: 'Keyboard shortcuts',
  Troubleshooting: 'Troubleshooting',
  Testing: 'Testing',
  Architecture: 'Architecture',
  RuntimeFlows: 'Runtime flows',
  EntityRelationships: 'Entity relationships',
  DataDictionary: 'Data dictionary',
  RefreshRates: 'Playback timing',
  Operations: 'Operations',
}

export async function handbookSources() {
  const load = path => readFile(new URL(path, import.meta.url), 'utf8')
  const template = await load('handbook.html')
  const chapters = await Promise.all(Object.entries(sources).map(async ([chapter, title]) => ({
    chapter, title, markdown: await load('../Docs/' + chapter + '.md'),
  })))
  const digest = createHash('sha256')
    .update(await load('build-handbook.mjs'))
    .update(template)
    .update(JSON.stringify(chapters))
    .digest('hex')
  return { chapters, digest, template }
}
