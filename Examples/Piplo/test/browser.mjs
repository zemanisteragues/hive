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

async function open(t, options, url = server.resolvedUrls.local[0]) {
  const page = await browser.newPage(options)
  const errors = []
  page.on('pageerror', error => errors.push(error.message))
  page.on('response', response => {
    if (!response.ok() && response.status() >= 400) errors.push(`${response.status()} ${response.url()}`)
  })
  t.after(async () => {
    await page.close()
    assert.deepEqual(errors, [])
  })
  page.setDefaultTimeout(5000)
  const requests = []
  page.on('request', request => requests.push(request.url()))
  await page.goto(url)
  await page.getByText('Lesson 3 of 5').waitFor()
  if (url.startsWith('file:')) assert.deepEqual(requests.filter(item => !item.startsWith('data:')), [url])
  return page
}

const button = (page, name) => page.getByRole('button', { name, exact: true })

test('standalone HTML opens with all assets embedded', async t => {
  const file = new URL('../../../dist/Piplo.html', import.meta.url)
  const page = await open(t, { offline: true, reducedMotion: 'no-preference' }, file.href)
  await checkMotion(page, true)
  assert.ok(await page.evaluate(async () => {
    await document.fonts.ready
    return document.querySelector('.logo img').naturalWidth > 0
      && getComputedStyle(document.querySelector('.hero')).backgroundImage.includes('data:image/svg+xml')
      && Array.from(document.fonts).some(font => font.status === 'loaded' && font.family.includes('Nunito'))
  }))
  await button(page, 'Continue').click()
  await button(page, 'Un café, por favor').click()
  await button(page, 'Check').click()
  await button(page, 'Done').click()
  await page.getByText('Lesson 4 of 5').waitFor()
})

// A crossfade mounts the new clip last, then removes the previous surface.
// Require a pixel/clock change on one current surface, never across two clips.
async function checkSurface(stage, running = true) {
  const deadline = performance.now() + 5000
  do {
    const surface = await stage.last().elementHandle()
    const result = await surface.evaluate(async node => {
      if (!node.isConnected) return 'replaced'
      const host = node.getRootNode().host
      const state = () => node.localName === 'canvas' ? node.toDataURL() : node.getCurrentTime()
      const before = state()
      // Allow at least two render opportunities even on a busy runner.
      await Promise.all([
        new Promise(resolve => requestAnimationFrame(() => requestAnimationFrame(resolve))),
        new Promise(resolve => setTimeout(resolve, 240)),
      ])
      if (!node.isConnected || host.nextElementSibling) return 'replaced'
      return state() === before ? 'still' : 'moving'
    })
    if (!running) assert.equal(result, 'still', 'Expected paused artwork in ' + stage)
    if (!running || result === 'moving') return surface
    await surface.dispose()
  } while (performance.now() < deadline)
  assert.fail('Expected motion on the current surface in ' + stage)
}

async function checkMotion(page, running) {
  const pip = page.locator('[data-hive="Pip"] canvas')
  const cafe = page.locator('[data-hive="Cafe"] svg')
  await Promise.all([pip, cafe].map(stage => checkSurface(stage, running)))
}

test('an offscreen canvas stays still and resumes when scrolled back', async t => {
  const page = await open(t, { viewport: { width: 390, height: 760 }, reducedMotion: 'no-preference' })
  const pip = page.locator('[data-hive="Pip"] canvas')
  await checkMotion(page, true)
  await page.evaluate(() => scrollTo(0, document.body.scrollHeight))
  // Wait for the visibility callbacks that pause playback after scrolling.
  await page.waitForFunction(() => ['Pip', 'Cafe'].every(asset =>
    document.querySelector(`[data-hive="${asset}"] .stage`).getBoundingClientRect().bottom <= 0))
  await page.evaluate(() => new Promise(resolve => requestAnimationFrame(resolve)))
  await checkMotion(page, false)
  await page.evaluate(() => scrollTo(0, 0))
  await checkSurface(pip)
})

test('Hive playback, café lesson, rewards and saved course progress', async t => {
  const page = await open(t, { viewport: { width: 1440, height: 960 }, reducedMotion: 'no-preference' })
  const click = name => button(page, name).click()
  const dialog = page.getByRole('dialog')
  await checkMotion(page, true)
  const modules = () => page.evaluate(() => performance.getEntriesByType('resource')
    .flatMap(r => r.name.match(/\/(Library|Vault)-[^/]+\.js$/)?.[1] ?? []))
  assert.deepEqual(await modules(), [])
  await click('Guidebook')
  const book = dialog.locator('[data-hive="Library"] canvas')
  await book.last().waitFor()
  assert.deepEqual(await modules(), ['Library'])
  await checkSurface(book)
  await checkMotion(page, false)
  await click('Close')
  await click('Greet Pip')
  await button(page, 'Greet Pip').getByText('¡Hola!').waitFor()
  await click('Tap the coffee cup')
  await button(page, 'Tap the coffee cup').getByText('¡Café!').waitFor()

  await click('Continue')
  await click(/Un vaso de agua/)
  await click('Check')
  await dialog.getByText(/Almost!/).waitFor()
  await click('Try again')
  await click(/Un café, por favor/)
  await click('Check')
  await dialog.getByText(/\+10 XP/).waitFor()
  await click('Done')
  await button(page, '4 hearts').waitFor()
  for (const [name, value] of [['Earn 30 XP', '30'], ['Finish 3 lessons', '3'], ['Get 5 answers right', '4']]) {
    assert.equal(await page.getByRole('progressbar', { name }).getAttribute('aria-valuenow'), value, name)
  }
  await click('Open treasure chest')
  const chest = dialog.locator('[data-hive="Vault"] canvas')
  const resting = await chest.elementHandle()
  assert.deepEqual(await modules(), ['Library', 'Vault'])
  await click('Collect 20 gems')
  await page.waitForFunction(canvas => !canvas.isConnected, resting)
  const shower = await checkSurface(chest)
  await button(page, 'Replay the gem shower').click()
  await page.waitForFunction(canvas => !canvas.isConnected, shower)
  // Replay resets to Idle before the next frame consumes Tap. Follow the
  // moving shower through its full 2.6 s clip, not the temporary reset.
  const replay = await checkSurface(chest)
  await page.waitForFunction(canvas => !canvas.isConnected, replay, { timeout: 10000 })
  await chest.waitFor()
  await click('Done')
  await page.reload()
  await button(page, '440 gems').waitFor()
  await button(page, 'Reward collected').waitFor()
  await page.getByText('Lesson 4 of 5').waitFor()
  await click('Course, Spanish')
  await click('French')
  await page.getByText('Lesson 1 of 5').waitFor()
  await click('Greet Pip')
  await button(page, 'Greet Pip').getByText('Bonjour !').waitFor()

  await click('Hive live')
  await dialog.locator('.stats-grid').getByText(/^\d+(\.\d+)? Hz$/).waitFor()
  await click('Pause animations')
  await button(page, 'Play animations').waitFor()
  await checkMotion(page, false)
  await click('Play animations')
  await checkMotion(page, true)
})

test('mobile touch controls, reduced motion and horizontal fit', async t => {
  const page = await open(t, {
    viewport: { width: 375, height: 812 }, isMobile: true, hasTouch: true, reducedMotion: 'reduce',
  })
  await checkMotion(page, false)
  assert.ok(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth))
  await button(page, 'Greet Pip').tap()
  await button(page, 'Greet Pip').getByText('¡Hola!').waitFor()
  await button(page, 'Continue').tap()
  const dialog = page.getByRole('dialog')
  await dialog.getByText(/in Spanish\?/).waitFor()
  assert.ok(await dialog.evaluate(node => node.scrollWidth <= node.clientWidth && node.offsetWidth <= innerWidth))
  await button(page, 'Close').tap()
  await dialog.waitFor({ state: 'hidden' })
})

test('live inspector follows both state machines and preserves a paused bounce', async t => {
  const page = await open(t, { viewport: { width: 1280, height: 800 }, reducedMotion: 'no-preference' })
  await button(page, 'Hive live').click()
  const monitor = page.getByRole('dialog')
  const clip = name => monitor.getByRole('cell', { name, exact: true }).waitFor()
  const cap = monitor.getByRole('combobox', { name: 'Interaction limit' })
  assert.equal(await cap.inputValue(), '120')
  await cap.selectOption('60')
  await page.waitForFunction(() => Number(document.querySelector('[data-rate=Pip]')?.textContent) > 0)
  await button(page, 'Greet Pip').hover()
  await clip('Listen')
  await page.locator('[data-hive=Pip] .stage > div').evaluate(node => { window.mountedPlayer = node })
  await cap.selectOption('120')
  assert.ok(await page.locator('[data-hive=Pip] .stage > div').evaluate(node => window.mountedPlayer === node))
  await clip('Listen')
  await button(page, 'Greet Pip').click()
  await clip('Hop')
  await button(page, 'Tap the coffee cup').click()
  await clip('Bounce')
  await button(page, 'Pause animations').click()
  // Wait through the full one-second clip while paused. The same SVG must be retained.
  const cup = page.locator('[data-hive="Cafe"] svg').last()
  const state = await cup.evaluate(node => {
    window.cupAtPause = node
    return node.getCurrentTime()
  })
  await page.waitForTimeout(1100)
  assert.equal(await cup.evaluate(node => node === window.cupAtPause ? node.getCurrentTime() : -1), state)
  await button(page, 'Play animations').click()
  await Promise.all([clip('Hello'), clip('Idle')])
  await page.keyboard.press('Escape')
  await monitor.waitFor({ state: 'hidden' })
})

test('complete a unit, review a phrase, then reset the local demo', async t => {
  const page = await open(t, { viewport: { width: 390, height: 844 }, hasTouch: true, isMobile: true })
  const click = name => button(page, name).click()
  const dialog = page.getByRole('dialog')
  await click('Course, Spanish')
  await click('Italian')
  for (const [index, phrase] of ['Ciao!', 'Grazie', 'Un caffè, per favore', 'Un bicchiere d’acqua', 'Il conto, per favore'].entries()) {
    await page.getByText('Lesson ' + (index + 1) + ' of 5').waitFor()
    assert.ok(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth))
    await page.locator('.tip').click()
    await click(phrase)
    await click('Check')
    if (index === 4) await dialog.getByText(/Unit complete/).waitFor()
    await click('Done')
  }
  await click('Review')
  await click('Ciao!')
  await click('Check')
  await dialog.getByText(/\+5 XP/).waitFor()
  await click('Done')
  await page.getByRole('navigation').getByRole('button', { name: /profile/i }).click()
  await click('Settings')
  await dialog.getByRole('combobox').selectOption('60')
  await click('Reset demo progress')
  await click('Reset progress')
  await button(page, 'Course, Spanish').waitFor()
  await page.getByText('Lesson 3 of 5').waitFor()
  await page.reload()
  await page.getByRole('navigation').getByRole('button', { name: /profile/i }).click()
  await click('Settings')
  assert.equal(await dialog.getByRole('combobox').inputValue(), '60')
})

test('shared Hive clock caps poses across refresh rates without slowing the animation', async t => {
  // Load the generated modules directly, independent of Vite's minification.
  const page = await browser.newPage()
  t.after(() => page.close())
  await page.route('http://hive.test/**', route => {
    const file = new URL(route.request().url()).pathname.slice(1)
    if (!file) return route.fulfill({ contentType: 'text/html', body: '<main></main>' })
    if (!['Pip.js', 'Cafe.js', 'Library.js', 'Vault.js', 'runtime.js'].includes(file)) return route.abort()
    return route.fulfill({ contentType: 'application/javascript', path: 'src/hive/' + file })
  })
  await page.goto('http://hive.test/')
  for (const hz of [60, 90, 120, 144, 240]) {
    const result = await page.evaluate(async hz => {
      const [{default: pip}, {default: cafe}] = await Promise.all([import('/Pip.js'), import('/Cafe.js')])
      const [{default: library}, {default: vault}] = await Promise.all([import('/Library.js'), import('/Vault.js')])
      const queue = new Map()
      let id = 0, now = 0
      window.requestAnimationFrame = callback => { queue.set(++id, callback); return id }
      window.cancelAnimationFrame = key => queue.delete(key)
      function step(ms) {
        if (queue.size !== 1) throw Error('Expected one shared callback, got ' + queue.size)
        now += ms
        const callbacks = Array.from(queue.values())
        queue.clear()
        callbacks.forEach(callback => callback(now))
      }
      const host = document.querySelector('main')
      const a = pip(host), b = cafe(host)
      if (a.setFrameRates(-1) || b.setFrameRates(30, NaN)) throw Error('Accepted invalid rate')
      const c = library(host, { renderer: 'canvas' }), d = vault(host, { renderer: 'svg' })
      c.setFrameRates(30, 120)
      d.setFrameRates(30, 120)
      a.setFrameRates(30, 60)
      b.setFrameRates(30, 60)
      step(0)
      for (let i = 0; i < hz; i++) step(1000 / hz)
      const idle = [a.updates, b.updates, Math.round(a.time * 1000)]
      c.fire('Tap')
      d.fire('Tap')
      a.fire('Jump')
      step(1000 / hz)
      const jump = a.state
      const start = a.updates
      const flight = c.updates, treasure = d.updates
      for (let i = 0; i < hz; i++) step(1000 / hz)
      // At e.g. 90 Hz the most recent 60 Hz pose can precede the sample.
      const active = a.updates - start
      if (a.time < 1 - 1 / 60 || a.time > 1.0001) throw Error('Unexpected clip time ' + a.time)
      const motion = [c.state, d.state, c.renderer, d.renderer, c.updates - flight, d.updates - treasure]
      if (c.time < 1 - 1 / 120 || c.time > 1.0001 || c.time !== d.time) throw Error('High-refresh clock drift')
      const before = c.updates, beforeTime = c.time
      c.setFrameRates(30, 60)
      for (let i = 0; i < hz; i++) step(1000 / hz)
      if (c.updates - before !== 60 || Math.abs(c.time - beforeTime - 1) > 1 / 60) throw Error('Rate change broke playback')
      for (let i = 0; i < hz; i++) step(1000 / hz)
      if ([c,d].some(p => p.state !== 'Idle' || p.frameRate !== 30)) throw Error('Did not return to idle')
      c.destroy()
      d.destroy()
      b.pause()
      const held = b.time
      step(1200)
      b.play()
      step(40)
      const resumed = b.time === held
      a.destroy()
      b.destroy()
      return { idle, jump, active, motion, resumed, pending: queue.size, children: host.childElementCount }
    }, hz)
    const expected = Math.min(120, hz)
    assert.deepEqual(result, {
      idle: [30, 30, 1000], jump: 'Hop', active: 60,
      motion: ['Flight', 'Treasure', 'canvas', 'svg', expected, expected],
      resumed: true, pending: 0, children: 0,
    }, hz + ' Hz')
  }
})
