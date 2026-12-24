// Real browser callbacks, no synthetic timestamps or frame-rate overrides.
// Run with --headed on the display under test. Keep the window in front.
import assert from 'node:assert/strict'
import { mkdir, writeFile } from 'node:fs/promises'
import { cpus, platform, release } from 'node:os'
import { chromium } from 'playwright-core'

const headed = process.argv.includes('--headed')
const browser = await chromium.launch({ channel: 'chrome', headless: !headed })
const results = {
  date: new Date().toISOString(), browser: browser.version(), headed,
  platform: [platform(), release(), cpus()[0].model].join(' '),
  width: 480, height: 420, samples: [],
}
try {
  const page = await browser.newPage({ viewport: { width: 800, height: 640 } })
  // Only serve the checked-in generated modules, without a dev server.
  await page.route('**/*', route => {
    const path = new URL(route.request().url()).pathname
    if (path === '/') return route.fulfill({ contentType: 'text/html', body: `
      <!doctype html><title>Hive playback test</title>
      <style>body{margin:40px auto;text-align:center;font:18px system-ui;color:#483294;background:#f3f0ff}
      main{margin:auto;width:${results.width}px;height:${results.height}px}</style>
      <h1>Hive playback test</h1><main></main><p></p>` })
    if (!/^\/(Library|Vault|runtime)\.js$/.test(path)) return route.abort()
    return route.fulfill({ contentType: 'application/javascript', path: 'src/hive' + path })
  })
  await page.goto('http://hive.test/')
  for (const asset of ['Library', 'Vault']) {
    for (const cap of [60, 120]) {
      const rows = await page.evaluate(async ({ asset, cap }) => {
        const { default: mount } = await import('/' + asset + '.js')
        const p = mount(document.querySelector('main'), { renderer: 'canvas' })
        p.setFrameRates(30, cap)
        const frame = () => new Promise(resolve => requestAnimationFrame(resolve))
        const rounded = value => Math.round(value * 10) / 10
        async function sample() {
          const state = p.state
          document.querySelector('p').textContent = asset + ' · ' + state + ' · limit ' + p.frameRate + '/s'
          const start = await frame(), count = p.updates
          let now = start
          const gaps = []
          while (now - start < 1000) {
            const next = await frame()
            if (document.hidden || p.state !== state) throw Error('Interrupted trial. Keep Chrome visible.')
            gaps.push(next - now)
            now = next
          }
          gaps.sort((a, b) => a - b)
          return {
            asset, cap, state, renderer: p.renderer, elapsedMs: rounded(now - start),
            callbacksHz: rounded(1000 * gaps.length / (now - start)),
            updatesPerSec: rounded(1000 * (p.updates - count) / (now - start)),
            p95GapMs: rounded(gaps[Math.ceil(gaps.length * .95) - 1]),
          }
        }
        try {
          await frame()
          const idle = await sample()
          p.fire('Tap')
          await frame()
          // Exclude the initial 80 ms crossfade from steady-state timing.
          await new Promise(resolve => setTimeout(resolve, 180))
          return [idle, await sample()]
        } finally { p.destroy() }
      }, { asset, cap })
      assert.equal(rows[0].state, 'Idle')
      assert.equal(rows[1].state, asset === 'Library' ? 'Flight' : 'Treasure')
      results.samples.push(...rows)
    }
  }
} finally {
  await browser.close()
}

console.table(results.samples)
const directory = new URL('../../../.build/piplo-refresh/', import.meta.url)
await mkdir(directory, { recursive: true })
const file = new URL(headed ? 'headed.json' : 'headless.json', directory)
await writeFile(file, JSON.stringify(results, null, 2) + '\n')
console.log('Browser callbacks and player updates only. Physical presentation is unmeasured.', file.pathname)
