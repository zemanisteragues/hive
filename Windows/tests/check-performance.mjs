// node --test Windows/tests/check-performance.mjs after npm ci --prefix Examples/Piplo
import assert from 'node:assert/strict'
import { readFile } from 'node:fs/promises'
import { createRequire } from 'node:module'
import test from 'node:test'

const require = createRequire(new URL('../../Examples/Piplo/package.json', import.meta.url))
const { chromium } = require('playwright-core')

test('Windows probe animates real Studio SVG layers and rejects interrupted playback', async t => {
  const browser = await chromium.launch({channel:'chrome'})
  t.after(() => browser.close())
  const page = await browser.newPage()
  const home = 'https://studio.hive.invalid/'
  const files = new URL('../../Studio/', import.meta.url)
  await page.route('**/*', async route => {
    const url = route.request().url()
    const path = url.slice(home.length) || 'index.html'
    if (!url.startsWith(home) || !/^(assets\/)?[\w-]+\.(html|css|js|woff2|svg)$/.test(path)) return route.abort()
    const type = {html:'text/html',css:'text/css',js:'text/javascript',svg:'image/svg+xml',woff2:'font/woff2'}
    await route.fulfill({contentType:type[path.split('.').at(-1)], body:await readFile(new URL(path,files))})
  })
  await page.goto(home)
  await page.waitForFunction(() => document.body.dataset.ready === 'true')
  const source = await readFile(new URL('../PerformanceProbe.js',import.meta.url),'utf8')
  assert.equal(await page.evaluate(source), true)
  await page.waitForFunction(() => window.hivePerformance.status === 'ready')
  for (const layers of [24,240,500]) {
    await page.evaluate(n => window.hivePerformance.prepare(n), layers)
    await page.waitForFunction(() => window.hivePerformance.status !== 'loading')
    assert.equal(await page.evaluate(() => window.hivePerformance.status), 'playing')
    assert.equal(await page.evaluate(() => window.hivePerformance.start()), true)
    await page.waitForTimeout(900)
    const result = await page.evaluate(() => window.hivePerformance.finish())
    assert.equal(result.layers, layers)
    assert.ok(result.svg.count >= 2 && result.raf.count >= result.svg.count)
    assert.ok(result.svg.p95Ms >= result.svg.p50Ms)
    assert.ok(Math.abs(result.svg.hz * result.elapsedMs - result.svg.count*1000) < 0.01)
    assert.ok(!('fps' in result))
  }
  await page.evaluate(() => window.hivePerformance.prepare(24))
  await page.waitForFunction(() => window.hivePerformance.status === 'playing')
  const interrupted = await page.evaluate(() => {
    window.hivePerformance.start()
    document.getElementById('play').click()
    return window.hivePerformance.finish()
  })
  assert.equal(interrupted, null)
})
