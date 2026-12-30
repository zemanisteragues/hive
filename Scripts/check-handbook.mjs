// Run after npm ci --prefix Examples/Piplo. The reader itself needs no server.
import assert from 'node:assert/strict'
import { createRequire } from 'node:module'
import { after, before, test } from 'node:test'
import { handbookSources } from './handbook-sources.mjs'

const { chromium } = createRequire(new URL('../Examples/Piplo/package.json', import.meta.url))('playwright-core')
const handbook = new URL('../Docs/Handbook.html', import.meta.url)
const { chapters, digest } = await handbookSources()
let browser
before(async () => { browser = await chromium.launch({ channel: 'chrome' }) })
after(async () => { await browser?.close() })

async function reader(t, width = 1280) {
  const page = await browser.newPage({ viewport: { width, height: 800 }, offline: true })
  const errors = []
  page.setDefaultTimeout(5000)
  page.on('pageerror', error => errors.push(error.message))
  page.on('request', request => {
    if (/^https?:/.test(request.url())) errors.push('Unexpected network request ' + request.url())
  })
  t.after(async () => {
    await page.close()
    assert.deepEqual(errors, [])
  })
  await page.goto(handbook.href)
  return page
}

test('offline handbook matches all chapter sources and resolves internal links', async t => {
  const page = await reader(t)
  assert.equal(await page.locator('meta[name="hive-sources"]').getAttribute('content'), digest,
    'The handbook is out of date. Run node Scripts/build-handbook.mjs (see Docs/Operations.md).')
  assert.deepEqual(await page.locator('nav a').evaluateAll(nodes => nodes.map(node => node.hash)),
    chapters.map(item => '#' + item.chapter))
  const broken = await page.locator('a[href^="#"]').evaluateAll(nodes =>
    nodes.map(n => n.hash).filter(hash => !document.getElementById(decodeURIComponent(hash.slice(1)))))
  assert.deepEqual(broken, [])
  assert.ok(await page.locator('figure svg').count() > 0)
})

test('search for an error, jump with Enter and follow a native recipe', async t => {
  const page = await reader(t)
  const search = page.getByRole('searchbox')
  await search.fill('Port 8000 is in use')
  await search.press('Enter')
  const target = await page.evaluate(() => document.querySelector(':target')?.closest('article')?.id)
  assert.equal(target, 'Troubleshooting')
  await search.fill('this phrase should have no matching article')
  assert.equal(await page.locator('#hits').textContent(), 'No matches')
  await search.clear()
  await page.getByRole('link', { name: 'Playback controls', exact: true }).first().click()
  assert.equal(new URL(page.url()).hash, '#Playback')
  assert.match(await page.locator('#Playback pre').first().textContent(), /JumpScrubber/)
})

test('code examples copy the displayed source or select it when permission is unavailable', async t => {
  const page = await reader(t)
  // Never touch the developer's clipboard from a browser test.
  await page.evaluate(() => Object.defineProperty(navigator, 'clipboard', {
    value: { writeText: async text => { window.copiedText = text } }
  }))
  const chapter = page.locator('#iOS')
  const button = chapter.getByRole('button', { name: 'Copy code' }).first()
  const expected = await chapter.locator('pre code').first().textContent()
  await button.click()
  assert.equal(await page.evaluate(() => window.copiedText), expected)
  await page.evaluate(() => { navigator.clipboard.writeText = async () => { throw Error('Permission denied') } })
  await page.locator('#Playback button.copy-code').first().click()
  assert.match(await page.evaluate(() => getSelection().toString()), /struct JumpScrubber/)
})

test('first project and troubleshooting fit a phone viewport', async t => {
  const page = await reader(t, 375)
  for (const chapter of ['GettingStarted', 'Troubleshooting']) {
    await page.locator('nav a[href="#' + chapter + '"]').click()
    assert.equal(new URL(page.url()).hash, '#' + chapter)
    assert.ok(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth))
  }
})
