import assert from 'node:assert/strict'
import { after, before, test } from 'node:test'
import { chromium } from 'playwright-core'
import { preview } from 'vite'

let server, browser
before(async () => {
  server = await preview({ preview: { host: '127.0.0.1', port: 0 } })
  browser = await chromium.launch({ channel: 'chrome', headless: true })
})
after(() => Promise.all([browser?.close(), server?.close()]))

async function openTour(t, options) {
  const page = await browser.newPage(options)
  const errors = []
  page.setDefaultTimeout(5000)
  page.on('pageerror', error => errors.push(error.message))
  page.on('requestfailed', request => errors.push(request.url()))
  t.after(async () => {
    await page.close()
    assert.deepEqual(errors, [])
  })
  // Attribute actual Hive paints in the shadow trees to individual actors.
  await page.addInitScript(() => {
    window.paints = new Set()
    function observe(prototype, method) {
      const original = prototype[method]
      prototype[method] = function (...args) {
        const host = (this.canvas ?? this).getRootNode().host
        const actor = host?.closest('[data-hive]')
        if (actor) window.paints.add(actor)
        return original.apply(this, args)
      }
    }
    observe(SVGSVGElement.prototype, 'setCurrentTime')
    observe(CanvasRenderingContext2D.prototype, 'clearRect')
  })
  const url = options.offline ? new URL('../../../dist/Piplo.html?tour', import.meta.url) : new URL('?tour', server.resolvedUrls.local[0])
  await page.goto(url.href)
  await page.locator('#hello .stage > div').waitFor()
  await page.evaluate(() => document.fonts.ready)
  assert.equal(await page.locator('[data-scene]').count(), 10)
  assert.equal(await page.locator('#start .stage > div').count(), 0, 'distant actors should mount lazily')
  assert.ok(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth))
  assert.equal(await page.evaluate(() => performance.getEntriesByType('resource')
    .some(r => /\/(Library|Vault)-[^/]+\.js$/.test(r.name))), false)
  return page
}

// A wall timer can expire before Chrome delivers a single frame on a busy
// runner. Observe a fixed minimum number of render opportunities for both
// playing and paused scenes, keeping every paint in the observation window.
async function checkPaints(page, running) {
  const { visible, painted } = await page.evaluate(async () => {
    async function frames(count) {
      for (let i = 0; i < count; i++) await new Promise(requestAnimationFrame)
    }
    // Let intersection observers, React effects and initial static poses settle.
    await frames(5)
    window.paints.clear()
    await Promise.all([frames(6), new Promise(resolve => setTimeout(resolve, 220))])
    const actors = [...document.querySelectorAll('[data-hive]')]
    const names = nodes => nodes.map(n => n.closest('[data-scene]').id + '/' + n.dataset.hive).sort()
    const visible = actors.filter(actor => {
      const box = actor.getBoundingClientRect()
      return box.bottom > 0 && box.top < innerHeight
    })
    return { visible: names(visible), painted: names([...window.paints]) }
  })
  assert.ok(visible.length > 0)
  assert.deepEqual(painted, running ? visible : [])
}

for (const mobile of [false, true]) {
  test('tour loads, pauses and resumes only visible actors on ' + (mobile ? 'mobile' : 'desktop'), async t => {
    const page = await openTour(t, {
      viewport: mobile ? { width: 390, height: 844 } : { width: 1440, height: 900 },
      isMobile: mobile, hasTouch: mobile, reducedMotion: 'no-preference',
    })
    await checkPaints(page, true)
    await page.getByRole('button', { name: 'Pause animations' }).click()
    await checkPaints(page, false)
    await page.getByRole('button', { name: 'Play animations' }).click()
    await page.getByRole('link', { name: 'Take the tour' }).click()
    await page.getByRole('button', { name: 'French' }).click()
    await page.locator('.tour-sample[lang=fr]').waitFor()
    await page.locator('#languages .stage > div').waitFor()
    await checkPaints(page, true)
    for (const [id, asset, action] of [
      ['guidebook', 'Library', 'Next phrase'], ['treasure', 'Vault', 'Try opening the chest'],
    ]) {
      await page.locator('#' + id).evaluate(node => node.scrollIntoView())
      const actor = page.locator('[data-hive=' + asset + '] canvas')
      await actor.waitFor()
      await checkPaints(page, true)
      // A real state transition replaces the idle surface after its fade.
      const idle = await actor.elementHandle()
      await page.getByRole('button', { name: action }).click()
      await page.waitForFunction(canvas => !canvas.isConnected, idle)
      await actor.waitFor()
      await checkPaints(page, true)
      await page.getByRole('button', { name: 'Pause animations' }).click()
      await checkPaints(page, false)
      await page.getByRole('button', { name: 'Play animations' }).click()
    }
    await page.evaluate(() => scrollTo(0, document.body.scrollHeight))
    await page.locator('#start [data-hive="Cafe"] .stage > div').waitFor()
    await checkPaints(page, true)
    await page.getByRole('link', { name: 'Back to top' }).click()
    await page.waitForFunction(() => scrollY === 0)
    await checkPaints(page, true)
    await page.locator('#hello .tour-start').click()
    await page.getByText('Lesson 3 of 5').waitFor()
  })
}

test('standalone tour honors reduced motion and accepts manual playback', async t => {
  const page = await openTour(t, { offline: true, reducedMotion: 'reduce' })
  await checkPaints(page, false)
  await page.getByRole('button', { name: 'Play animations' }).click()
  await checkPaints(page, true)
  await page.locator('#start .tour-start').click()
  await page.getByText('Lesson 3 of 5').waitFor()
})
