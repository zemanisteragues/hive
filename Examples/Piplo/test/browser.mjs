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

// Hive drives the SVG clocks in open shadow roots. Sample across actual display callbacks.
async function checkMotion(page, running) {
  await Promise.all(['Pip', 'Cafe'].map(async asset => {
    const svg = page.locator(`[data-hive="${asset}"] svg`).first()
    const [start, end] = await svg.evaluate(async node => {
      const start = node.getCurrentTime()
      for (let i = 0; i < 5; i++) await new Promise(requestAnimationFrame)
      return [start, node.getCurrentTime()]
    })
    assert.ok(running ? end > start : end === start,
      `${asset} should be ${running ? 'playing' : 'paused'} (SVG clock ${start} → ${end})`)
  }))
}

test('Hive playback, café lesson, rewards and saved course progress', async t => {
  const page = await open(t, { viewport: { width: 1440, height: 960 }, reducedMotion: 'no-preference' })
  const click = name => button(page, name).click()
  const dialog = page.getByRole('dialog')
  await checkMotion(page, true)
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
  await click('Collect 20 gems')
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
  await dialog.getByText(/^\d+(\.\d+)? Hz$/).waitFor()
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
  await button(page, 'Greet Pip').hover()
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
  await click('Reset demo progress')
  await click('Reset progress')
  await button(page, 'Course, Spanish').waitFor()
  await page.getByText('Lesson 3 of 5').waitFor()
})
