// npm ci --prefix Examples/Piplo
// HIVE_BROWSER=chrome|firefox|webkit node --test Scripts/check-studio.mjs
// Optionally set HIVE_STUDIO_URL to the full URL of the deployed editor.
import assert from 'node:assert/strict'
import { once } from 'node:events'
import { readFile, readdir } from 'node:fs/promises'
import { createServer } from 'node:http'
import { createRequire } from 'node:module'
import { after, before, test } from 'node:test'
import { createLayer, createProject, parseProject } from '../Studio/model.js'

const require = createRequire(new URL('../Examples/Piplo/package.json', import.meta.url))
const { chromium, firefox, webkit } = require('playwright-core')
const engine = process.env.HIVE_BROWSER ?? 'chrome'
const driver = new Map([['chrome', chromium], ['firefox', firefox], ['webkit', webkit]]).get(engine)
assert.ok(driver, 'Use chrome, firefox or webkit for HIVE_BROWSER')
const hosted = process.env.HIVE_STUDIO_URL
let browser, server, editor

// The test server exposes only the editor and its local dependencies. Never
// turn a request path into a filesystem read, even for the loopback server.
async function serve() {
  const files = new Map()
  const mime = { html: 'text/html', css: 'text/css', js: 'text/javascript', svg: 'image/svg+xml', woff2: 'font/woff2' }
  for (const prefix of ['', 'assets/']) {
    const dir = new URL('../Studio/' + prefix, import.meta.url)
    for (const entry of await readdir(dir, { withFileTypes: true })) {
      if (!entry.isFile() || !/^[\w.-]+\.(?:html|css|js|svg|woff2)$/.test(entry.name)) continue
      const type = mime[entry.name.split('.').pop()]
      files.set('/' + prefix + entry.name, { type, data: await readFile(new URL(entry.name, dir)) })
    }
  }
  server = createServer((req, res) => {
    const path = req.url.split('?')[0]
    const file = files.get(path === '/' ? '/index.html' : path)
    if (!file || !['GET', 'HEAD'].includes(req.method)) return res.writeHead(404).end()
    res.writeHead(200, { 'Content-Type': file.type, 'X-Content-Type-Options': 'nosniff' }).end(file.data)
  })
  server.listen(0, '127.0.0.1')
  await once(server, 'listening')
  return 'http://127.0.0.1:' + server.address().port + '/'
}

before(async () => {
  editor = hosted || await serve()
  browser = await driver.launch(engine === 'chrome' ? { channel: 'chrome' } : {})
  console.log(engine, browser.version())
})
after(async () => {
  await browser?.close()
  if (server?.listening) await new Promise(resolve => server.close(resolve))
})

async function open(t, { noStorage = false, ...options } = {}) {
  const context = await browser.newContext({
    viewport: { width: 1440, height: 900 }, reducedMotion: 'reduce', acceptDownloads: true, ...options,
  })
  const errors = []
  context.setDefaultTimeout(hosted ? 20000 : 7000)
  context.on('weberror', e => errors.push(e.error().message))
  context.on('response', r => {
    if (r.status() >= 400 && new URL(r.url()).origin === new URL(editor).origin) {
      errors.push(r.status() + ' ' + r.url())
    }
  })
  if (!hosted) context.on('request', r => {
    if (/^https?:/.test(r.url()) && !r.url().startsWith(editor)) errors.push('External request ' + r.url())
  })
  t.after(async () => {
    await context.close()
    assert.deepEqual(errors, [])
  })
  const page = await context.newPage()
  if (noStorage) await page.addInitScript(() => {
    Object.defineProperty(window, 'localStorage', {
      get() { throw new DOMException('Storage is unavailable', 'SecurityError') },
    })
  })
  const res = await page.goto(editor)
  assert.equal(res.status(), 200)
  await page.locator('#scene [data-layer]').first().waitFor()
  await page.evaluate(() => document.fonts.ready)
  return page
}

async function blank(page, name = 'Moonrise') {
  await page.locator('#file').click()
  await page.locator('#new').click()
  await page.locator('#settings[open], #confirm[open]').first().waitFor()
  if (await page.locator('#confirm').isVisible()) await page.locator('#replace').click()
  const form = page.locator('#settings')
  await form.locator('[name=name]').fill(name)
  await form.locator('button[type=submit]').click()
  if (await page.locator('#confirm').isVisible()) await page.locator('#replace').click()
  await page.waitForFunction(name => document.querySelector('#project-name').value === name, name)
  assert.equal(await page.locator('#scene [data-layer]').count(), 0)
}

async function seek(page, frame) {
  const input = page.locator('#frame')
  await input.fill(String(frame))
  await input.blur()
  await page.waitForFunction(frame => document.querySelector('#scrub').valueAsNumber === frame, frame)
}

async function download(page, selector, extension) {
  const [file] = await Promise.all([page.waitForEvent('download'), page.locator(selector).click()])
  assert.ok(file.suggestedFilename().endsWith('.' + extension), file.suggestedFilename())
  assert.equal(await file.failure(), null)
  return readFile(await file.path())
}

async function upload(page, buffer, name) {
  await page.locator('#upload').setInputFiles({ name: 'Test.hive', mimeType: 'application/json', buffer })
  await page.waitForFunction(name => document.querySelector('#confirm').open ||
    document.querySelector('#project-name').value === name, name)
  if (await page.locator('#confirm').isVisible()) await page.locator('#replace').click()
  await page.waitForFunction(name => document.querySelector('#project-name').value === name, name)
}

async function center(shape) {
  const box = await shape.boundingBox()
  assert.ok(box && box.width > 0 && box.height > 0, 'Expected a visible layer')
  return { x: box.x + box.width / 2, y: box.y + box.height / 2 }
}

test('draw and move a shape, undo the drag, play, save, reopen, export SVG and PNG', async t => {
  const page = await open(t)
  await blank(page)
  assert.equal(await page.locator('#auto').getAttribute('aria-pressed'), 'true')
  await page.locator('#add-rect').click()
  const shape = page.locator('#scene rect[data-layer]')
  const from = await center(shape)
  await seek(page, 45)
  await page.mouse.move(from.x, from.y)
  await page.mouse.down()
  await page.mouse.move(from.x + 88, from.y - 32, { steps: 8 })
  await page.mouse.up()
  const moved = await center(shape)
  assert.ok(Math.abs(moved.x - from.x - 88) < 2 && Math.abs(moved.y - from.y + 32) < 2)
  await page.locator('#undo').click()
  assert.deepEqual(await center(shape), from, 'A whole drag should be a single command')
  await page.locator('#redo').click()
  assert.deepEqual(await center(shape), moved)
  await seek(page, 22)
  const halfway = await center(shape)
  assert.ok(halfway.x > from.x && halfway.x < moved.x)
  await seek(page, 0)
  await page.locator('#play').click()
  await page.waitForFunction(() => document.querySelector('#frame').valueAsNumber > 2)
  assert.equal(await page.locator('#play').getAttribute('aria-pressed'), 'true')
  await page.locator('#play').click()
  assert.equal(await page.locator('#play').getAttribute('aria-pressed'), 'false')

  const saved = await download(page, '#save', 'hive')
  const project = parseProject(saved.toString('utf8'))
  const [board] = project.boards, [clip] = board.clips
  assert.equal(project.name, 'Moonrise')
  assert.equal(board.layers.length, 1)
  assert.equal(clip.duration, 90)
  for (const prop of ['x', 'y']) {
    const track = clip.tracks.find(t => t.layerId === board.layers[0].id && t.prop === prop)
    assert.deepEqual(track.keys.map(key => key.frame), [0, 45])
    assert.notEqual(track.keys[0].value, track.keys[1].value)
  }

  await blank(page, 'Another scene')
  await upload(page, saved, 'Moonrise')
  await seek(page, 45)
  assert.deepEqual(await center(shape), moved)
  assert.deepEqual(parseProject((await download(page, '#save', 'hive')).toString('utf8')), project)
  await page.locator('#export').click()
  const svg = await download(page, '#svg', 'svg')
  const motion = await page.evaluate(source => {
    const doc = new DOMParser().parseFromString(source, 'image/svg+xml')
    if (doc.querySelector('parsererror, script')) throw Error('Expected standalone SVG without scripts')
    return [...doc.querySelectorAll('animateTransform')].map(n => n.getAttribute('dur'))
  }, svg.toString('utf8'))
  assert.deepEqual(motion, Array(2).fill(clip.duration / clip.fps + 's'))
  await page.locator('#export').click()
  const png = await download(page, '#png', 'png')
  assert.equal(png.subarray(0, 8).toString('hex'), '89504e470d0a1a0a')
  assert.equal(png.readUInt32BE(16), board.width)
  assert.equal(png.readUInt32BE(20), board.height)
})

test('undo keeps both scale axes, rotation and the selection in sync, locking protects the layer', async t => {
  const page = await open(t)
  await blank(page)
  await page.locator('#add-rect').click()
  const shape = page.locator('#scene rect[data-layer]')
  const transform = () => shape.getAttribute('transform')
  const base = await transform()
  for (const [prop, value] of [['scaleX', '150'], ['scaleY', '75'], ['rotation', '90']]) {
    const field = page.locator('[data-prop=' + prop + ']')
    await field.fill(value)
    await field.blur()
  }
  const rotated = await transform()
  assert.notEqual(rotated, base)
  const axes = await shape.evaluate(node => {
    const matrix = node.ownerSVGElement.getScreenCTM().inverse().multiply(node.getScreenCTM())
    return [matrix.a, matrix.b, matrix.c, matrix.d].map(n => Math.round(n * 100) || 0)
  })
  assert.deepEqual(axes, [0, 150, -75, 0])
  await page.locator('#undo').click()
  assert.equal(await page.locator('[data-prop=rotation]').inputValue(), '0')
  assert.equal(await page.locator('[data-prop=scaleX]').inputValue(), '150')
  assert.equal(await page.locator('[data-prop=scaleY]').inputValue(), '75')
  assert.notEqual(await transform(), rotated)
  assert.equal(await page.locator('#overlay g').getAttribute('transform'), await transform())
  await page.locator('#redo').click()
  assert.equal(await transform(), rotated)
  assert.equal(await page.locator('#overlay g').getAttribute('transform'), rotated)
  await page.locator('#layer-name').fill('Protected')
  await page.keyboard.press('ArrowLeft')
  await page.keyboard.press('Delete')
  await page.locator('#layer-name').blur()
  assert.equal(await page.locator('#layer-name').inputValue(), 'Protecte')
  await page.locator('#lock').click()
  for (const selector of ['#layer-name', '[data-prop=x]', '#add-key', '[data-act=remove]']) {
    assert.ok(await page.locator(selector).isDisabled(), selector)
  }
  await page.keyboard.press('ArrowLeft')
  await page.keyboard.press('Delete')
  assert.equal(await transform(), rotated)
  assert.equal(await page.locator('#overlay [data-handle]').count(), 0)
})

test('a timeline diamond moves both position keys, preserves easing and can be deleted and restored', async t => {
  const page = await open(t)
  await blank(page)
  await page.locator('#add-rect').click()
  await seek(page, 45)
  await page.locator('#add-key').click()
  await page.locator('#ease').selectOption('easeOut')
  await page.locator('#ease').blur()
  const lane = page.locator('#rows .lane')
  const box = await lane.boundingBox()
  const key = await center(lane.locator('[data-frame="45"]'))
  await page.mouse.move(key.x, key.y)
  await page.mouse.down()
  await page.mouse.move(box.x + box.width / 3, key.y, { steps: 6 })
  await page.mouse.up()
  const moved = lane.locator('[data-frame="30"]')
  await moved.click()
  assert.equal(await page.locator('#frame').inputValue(), '30')
  assert.equal(await page.locator('#ease').inputValue(), 'easeOut')
  await page.keyboard.press('Delete')
  assert.equal(await moved.count(), 0)
  await page.locator('#undo').click()
  const project = parseProject((await download(page, '#save', 'hive')).toString('utf8'))
  const tracks = project.boards[0].clips[0].tracks
  assert.deepEqual(tracks.map(track => track.prop).sort(), ['x', 'y'])
  for (const track of tracks) {
    assert.deepEqual(track.keys.map(key => key.frame), [0, 30])
    assert.deepEqual(track.keys[1].easing, { easeOut: {} })
  }
})

test('a freehand path can be drawn, undone and saved with storage disabled', async t => {
  const page = await open(t, { noStorage: true })
  await blank(page)
  await page.locator('[data-tool=pen]').click()
  const { x, y } = await center(page.locator('#scene'))
  await page.mouse.move(x - 50, y)
  await page.mouse.down()
  await page.mouse.move(x, y - 50, { steps: 4 })
  await page.mouse.move(x + 70, y, { steps: 5 })
  await page.mouse.up()
  const paths = page.locator('#scene path[data-layer]')
  assert.equal(await paths.count(), 1)
  await page.locator('#undo').click()
  assert.equal(await paths.count(), 0)
  await page.locator('#redo').click()
  const saved = parseProject((await download(page, '#save', 'hive')).toString('utf8'))
  const [path] = saved.boards[0].layers
  assert.equal(path.type, 'path')
  assert.ok(path.width > 0 && path.height > 0 && path.strokeWidth > 0)
  assert.match(path.d, /^M.*L.*L/)
})

test('corrupt imports leave the active project and unsaved edits intact', async t => {
  const page = await open(t)
  await blank(page)
  await page.locator('[data-add=ellipse]').first().click()
  await page.locator('#upload').setInputFiles({
    name: 'Broken.hive', mimeType: 'application/json', buffer: Buffer.from('{"boards":['),
  })
  await page.waitForFunction(() => /could not|invalid|damaged|cannot/i.test(document.querySelector('#message').innerText))
  assert.equal(await page.locator('#confirm').isVisible(), false)
  assert.equal(await page.locator('#project-name').inputValue(), 'Moonrise')
  assert.equal(await page.locator('#scene ellipse').count(), 1)
  await page.locator('#undo').click()
  assert.equal(await page.locator('#scene [data-layer]').count(), 0)
})

test('project names, layer names and text remain literal after import, edit and save', async t => {
  const page = await open(t)
  const label = '<strong data-probe="true">Hello & 🌙</strong>'
  const doc = createProject(label)
  doc.boards[0].layers.push(createLayer('text', { name: label, text: label, x: 420, y: 300 }))
  await upload(page, Buffer.from(JSON.stringify(doc)), label)
  assert.equal(await page.locator('#scene text').textContent(), label)
  assert.equal(await page.locator('[data-probe]').count(), 0)
  await page.locator('#layer-name').fill('Text layer')
  await page.locator('#layer-name').blur()
  const saved = parseProject((await download(page, '#save', 'hive')).toString('utf8'))
  assert.equal(saved.name, label)
  assert.equal(saved.boards[0].layers[0].name, 'Text layer')
  assert.equal(saved.boards[0].layers[0].text, label)
})

test('an unsaved draft survives cancellation and a fresh page load', async t => {
  const page = await open(t)
  await blank(page)
  await page.locator('#add-rect').click()
  await page.locator('#file').click()
  await page.locator('#sample').click()
  await page.locator('#confirm[open]').waitFor()
  await page.locator('#confirm [data-close]').click()
  assert.equal(await page.locator('#scene rect[data-layer]').count(), 1)
  await page.waitForFunction(() => Object.values(localStorage).some(x => x.includes('Moonrise') && x.includes('"rect"')))
  await page.reload()
  await page.locator('#scene rect[data-layer]').first().waitFor()
  assert.equal(await page.locator('#project-name').inputValue(), 'Moonrise')
  assert.equal(await page.locator('#scene [data-layer]').count(), 1)
})

test('a second tab can save its own work without overwriting another draft', async t => {
  const first = await open(t)
  const second = await first.context().newPage()
  await second.goto(editor)
  await second.locator('#scene [data-layer]').first().waitFor()
  await blank(first, 'First tab')
  await first.locator('#add-rect').click()
  await blank(second, 'Second tab')
  await second.locator('#draft-status.error').waitFor()
  const saved = parseProject((await download(second, '#save', 'hive')).toString('utf8'))
  assert.equal(saved.name, 'Second tab')
  await second.close()
  await first.reload()
  await first.locator('#scene rect[data-layer]').first().waitFor()
  assert.equal(await first.locator('#project-name').inputValue(), 'First tab')
})

// WebKit on macOS uses Option+Tab to include every focusable control.
const tab = engine === 'webkit' && process.platform === 'darwin' ? 'Alt+Tab' : 'Tab'
async function tabTo(page, selector, max = 20) {
  for (let i = 0; i <= max; i++) {
    if (await page.locator(selector + ':focus').count()) return
    await page.keyboard.press(tab)
  }
  assert.fail('Could not tab to ' + selector + ', reached ' + await page.evaluate(() => document.activeElement.outerHTML.slice(0, 100)))
}

test('the keyboard can open and cancel the guide, draw, nudge and undo without a pointer', async t => {
  const page = await open(t)
  await tabTo(page, '#file')
  await page.keyboard.press('Enter')
  await tabTo(page, '#file-menu [data-help]')
  await page.keyboard.press('Enter')
  await page.locator('#guide[open]').waitFor()
  await page.keyboard.press('Escape')
  await page.locator('#guide').waitFor({ state: 'hidden' })
  await page.locator('#file:focus').waitFor()
  await tabTo(page, '#add-rect')
  const count = await page.locator('#scene [data-layer]').count()
  await page.keyboard.press('Enter')
  assert.equal(await page.locator('#scene [data-layer]').count(), count + 1)
  const added = page.locator('#scene [data-layer]').last()
  const start = await center(added)
  await page.keyboard.press('Shift+ArrowRight')
  assert.ok((await center(added)).x > start.x)
  await page.keyboard.press('Control+z')
  assert.deepEqual(await center(added), start)
})

test('a narrow touch screen can add a shape, open panels and play the timeline', async t => {
  const page = await open(t, {
    viewport: { width: 375, height: 740 }, isMobile: engine !== 'firefox', hasTouch: true,
  })
  const count = await page.locator('#scene [data-layer]').count()
  await page.locator('#add-rect').tap()
  assert.equal(await page.locator('#scene [data-layer]').count(), count + 1)
  for (const id of ['show-layers', 'show-properties']) {
    const button = page.locator('#' + id)
    const panel = page.locator('#' + await button.getAttribute('aria-controls'))
    await button.tap()
    await panel.waitFor({ state: 'visible' })
    assert.equal(await button.getAttribute('aria-expanded'), 'true')
    await page.keyboard.press('Escape')
    await panel.waitFor({ state: 'hidden' })
  }
  await page.locator('#play').tap()
  await page.waitForFunction(() => document.querySelector('#frame').valueAsNumber > 0)
  await page.locator('#play').tap()
  assert.equal(await page.locator('#play').getAttribute('aria-pressed'), 'false')
})

test('desktop, tablet and phone keep editing and playback controls on screen', async t => {
  const page = await open(t)
  for (const [width, height] of [[320, 640], [375, 742], [768, 1024], [821, 740], [1024, 768], [1440, 900]]) {
    await page.setViewportSize({ width, height })
    const outside = await page.evaluate(async () => {
      await new Promise(resolve => requestAnimationFrame(() => requestAnimationFrame(resolve)))
      const controls = ['#file', '#project-name', '#undo', '#redo', '#add-rect', '#save', '#export',
        '#scene', '#frame', '#play', '#scrub', '#auto', '#add-key']
      return controls.filter(selector => {
        const box = document.querySelector(selector).getBoundingClientRect()
        return box.left < -1 || box.top < -1 || box.right > innerWidth + 1 || box.bottom > innerHeight + 1 ||
          box.width < 1 || box.height < 1
      })
    })
    assert.deepEqual(outside, [], 'Outside ' + width + ' × ' + height + ': ' + outside.join(', '))
  }
})

test('light appearance persists and follows the OS when requested', async t => {
  const page = await open(t,{ colorScheme:'dark' })
  const toggle = async () => {
    await page.locator('#file').click()
    await page.locator('#theme').click()
  }
  const mode = () => page.locator('html').getAttribute('data-theme')
  await toggle()
  await page.reload()
  assert.equal(await mode(),'light')
  await page.addScriptTag({ path: require.resolve('axe-core/axe.min.js') })
  const errors = await page.evaluate(async () => {
    const {violations} = await axe.run(document,{ runOnly:['color-contrast'] })
    return violations.flatMap(v => v.nodes.map(n => [n.target,n.failureSummary]))
  })
  assert.deepEqual(errors,[])
  await toggle()
  assert.equal(await mode(),'dark')
})

test('automated accessibility checks on the editor and project settings', async t => {
  const page = await open(t)
  await page.addScriptTag({ path: require.resolve('axe-core/axe.min.js') })
  for (const mode of ['editor', 'settings']) {
    if (mode === 'settings') await page.locator('#rate').click()
    const issues = await page.evaluate(async () => {
      const { violations } = await window.axe.run(document, {
        runOnly: { type: 'tag', values: ['wcag2a', 'wcag2aa', 'wcag21a', 'wcag21aa', 'wcag22aa'] },
      })
      return violations.map(v => [v.id, v.nodes.slice(0, 3).map(n => [n.target, n.failureSummary])])
    })
    assert.deepEqual(issues, [], 'Accessibility violations in ' + mode + ': ' + JSON.stringify(issues))
  }
})

test('editing after a download still requires confirmation before replacing the project', async t => {
  const page = await open(t)
  await blank(page)
  await page.locator('#add-rect').click()
  await download(page,'#save','hive')
  assert.equal(await page.locator('body').getAttribute('data-dirty'), 'true')
  await page.locator('#file').click()
  await page.locator('#sample').click()
  await page.locator('#confirm[open]').waitFor()
})

test('the Hive menu lists recent projects, reopens one and keeps it after a reload', async t => {
  const page = await open(t)
  const recent = async () => {
    await page.locator('#file').click()
    await page.locator('#file-menu').waitFor()
    // The list is read from storage after the menu opens.
    await page.waitForFunction(() => document.querySelector('#recent-list').dataset.loaded === 'true')
    const rows = await page.locator('#recent-list button').evaluateAll(buttons => buttons.map(button =>
      [button.querySelector('span').textContent, button.querySelector('small').textContent]))
    const shown = await page.locator('#recent').isVisible()
    await page.keyboard.press('Escape')
    return shown ? rows : null
  }
  // A fresh editor shows the example, which is not a recent project until edited.
  assert.equal(await recent(), null)
  const first = createProject('Harbour', 320, 200, 30, 60)
  first.boards[0].layers.push(createLayer('rect', { name: 'Boat', x: 100, y: 100 }))
  await upload(page, Buffer.from(JSON.stringify(first)), 'Harbour')
  await upload(page, Buffer.from(JSON.stringify(createProject('Lighthouse', 320, 200, 30, 60))), 'Lighthouse')
  assert.deepEqual(await recent(), [['Lighthouse', 'open'], ['Harbour', 'now']])

  await page.locator('#file').click()
  await page.locator('#recent-list button').filter({ hasText: 'Harbour' }).click()
  await page.waitForFunction(() => document.querySelector('#project-name').value === 'Harbour')
  assert.equal(await page.locator('#scene rect[data-layer]').count(), 1)
  // An edit is kept in the entry, so the project reopens as it was left.
  await page.locator('#add-rect').click()
  assert.equal(await page.locator('#scene rect[data-layer]').count(), 2)
  await page.reload()
  await page.locator('body[data-ready=true]').waitFor()
  assert.equal(await page.locator('#project-name').inputValue(), 'Harbour')
  assert.equal(await page.locator('#scene rect[data-layer]').count(), 2)
  assert.deepEqual(await recent(), [['Harbour', 'open'], ['Lighthouse', 'now']])

  // Opening the same file again reuses its entry. The restored draft has edits, so Studio asks first.
  await page.locator('#upload').setInputFiles({ name: 'Harbour.hive', mimeType: 'application/json', buffer: Buffer.from(JSON.stringify(first)) })
  await page.locator('#replace').click()
  await page.waitForFunction(() => document.querySelectorAll('#scene rect[data-layer]').length === 1)
  assert.deepEqual(await recent(), [['Harbour', 'open'], ['Lighthouse', 'now']])

  await page.locator('#file').click()
  await page.locator('#clear-recent').click()
  assert.equal(await recent(), null)
})

test('version history restores an earlier document with unavailable quick-draft storage', async t => {
  const page = await open(t,{noStorage:true})
  await blank(page,'Saved from history')
  await page.locator('#add-rect').click()
  await blank(page,'Second')
  await page.reload()
  await page.locator('#file').click()
  await page.locator('#versions').click()
  await page.locator('#versions-list button').filter({hasText:'Saved from history'}).first().click()
  await page.locator('#recovery').waitFor({state:'hidden'})
  await page.locator('#scene rect[data-layer]').first().waitFor()
  assert.equal(await page.locator('#project-name').inputValue(),'Saved from history')
  assert.equal(await page.locator('body').getAttribute('data-dirty'),'true')
})

test('recovery pruning keeps the latest edit per interval, prunes the oldest copies and supports deletion', async t => {
  const page = await open(t)
  const result = await page.evaluate(async () => {
    const base = document.querySelector('script[type=module]').src
    const {checkpoint,historyList,readCheckpoint,forgetCheckpoint} = await import(new URL('recovery.js',base))
    for (let i=0;i<16;i++) await checkpoint('a','sample','rev'+i,i*30000)
    await checkpoint('a','sample','latest',450001)
    const rows = await historyList()
    const newest = rows.at(-1).key
    const value = await readCheckpoint(newest)
    await forgetCheckpoint(newest)
    return [rows.length,rows[0].time,value,await readCheckpoint(newest) === undefined,(await historyList()).length]
  })
  assert.deepEqual(result,[12,120000,'latest',true,11])
})

test('Windows completion confirms only the matching document revision, with cancellation and retry', {skip:!!hosted}, async t => {
  const context = await browser.newContext()
  t.after(() => context.close())
  const page = await context.newPage()
  const url = 'https://studio.hive.invalid/'
  await page.route(url+'**',async route => {
    const response = await context.request.get(route.request().url().replace(url,editor))
    await route.fulfill({response})
  })
  await page.goto(url)
  await page.locator('#scene [data-layer]').first().waitFor()
  await page.evaluate(() => { HTMLAnchorElement.prototype.click = function () { window.lastFile = this.download } })
  await page.locator('#add-rect').click()
  const data = () => page.evaluate(() => ({...document.body.dataset,file:window.lastFile}))
  const nativeOpen = async (token, json) => {
    const base64 = Buffer.from(json).toString('base64')
    await page.evaluate(detail => window.dispatchEvent(new CustomEvent('hive-open-project',{detail})), {token,base64})
  }
  const openToken = 'f'.repeat(32)
  await nativeOpen(openToken,'not a project')
  await page.waitForFunction(token => document.body.dataset.openResult === token+':error',openToken)
  const copy = JSON.stringify(createProject('Opened via Windows'))
  await nativeOpen(openToken,copy)
  await page.locator('#confirm [data-close]').click()
  await page.waitForFunction(token => document.body.dataset.openResult === token+':cancel',openToken)
  await nativeOpen(openToken,copy)
  await page.locator('#replace').click()
  await page.waitForFunction(token => document.body.dataset.openResult === token+':ok',openToken)
  assert.equal((await data()).openDocumentId,(await data()).documentId)
  assert.equal(await page.locator('#project-name').inputValue(),'Opened via Windows')
  await page.locator('#add-rect').click()
  const reply = (token,ok) => page.evaluate(detail => {
    dispatchEvent(new CustomEvent('hive-save-result',{detail}))
  },{token,ok})
  await page.locator('#save').click()
  const first = await data()
  assert.match(first.saveToken,/^[a-f0-9]{32}$/)
  assert.equal(first.file,'hive-save-'+first.saveToken+'.hive')
  assert.equal(first.saveAs,'false')
  assert.equal(first.dirty,'true')
  await reply('wrong',true)
  assert.equal((await data()).saveToken,first.saveToken)
  await page.locator('#file').click()
  await page.locator('#sample').click()
  assert.equal((await data()).documentId,first.documentId)
  await page.locator('#add-rect').click()
  await reply(first.saveToken,true)
  assert.equal((await data()).dirty,'true')
  await page.locator('#undo').click()
  assert.equal((await data()).dirty,'false')
  await page.locator('#redo').click()
  await page.keyboard.press('Control+Shift+s')
  const second = await data()
  assert.equal(second.saveAs,'true')
  await reply(second.saveToken,false)
  assert.equal((await data()).dirty,'true')
  await page.locator('#save').click()
  const third = await data()
  await reply(second.saveToken,true)
  assert.equal((await data()).dirty,'true')
  await reply(third.saveToken,true)
  assert.equal((await data()).dirty,'false')
})

test('organize boards and timelines, undo a deletion and reopen every authored scene', async t => {
  const page = await open(t)
  await blank(page)
  await page.locator('#add-rect').click()
  await seek(page, 45)
  await page.locator('#add-key').click()
  await page.locator('#manage-clips').click()
  assert.equal(await page.locator('#clip-remove').isDisabled(), true)
  const action = async (id, name) => {
    await page.locator('#' + id).click()
    if (name) await page.locator('#item-name').fill(name)
    await page.locator('#action-accept').click()
    await page.locator('#organizer-main').waitFor()
  }
  await action('clip-duplicate', 'Return')
  await action('board-duplicate', 'Evening')
  await action('board-rename', 'Night <b>sky</b>')
  assert.equal(await page.locator('#art-name').textContent(), 'Night <b>sky</b>')
  assert.equal(await page.locator('#art-name b').count(), 0)
  await page.locator('#clip-switch').selectOption('1')
  await page.locator('#clip-remove').click()
  await page.keyboard.press('Escape')
  assert.equal(await page.locator('#clip-switch option').count(), 2)
  await action('clip-remove')
  assert.equal(await page.locator('#clip-switch option').count(), 1)
  await page.locator('#organizer [data-close]').click()
  await page.locator('#undo').click()
  assert.equal(await page.locator('#clip-name').textContent(), 'Return')
  await page.locator('#add-rect').click()
  const bytes = await download(page, '#save', 'hive')
  const project = parseProject(bytes.toString('utf8'))
  assert.deepEqual(project.boards.map(b => [b.layers.length, b.clips.length]), [[1,2],[2,2]])
  await blank(page, 'Other')
  await upload(page, bytes, project.name)
  await page.locator('#manage-boards').click()
  await page.locator('#board-switch').selectOption('1')
  await page.locator('#clip-switch').selectOption('1')
  await page.locator('#organizer [data-close]').click()
  assert.equal(await page.locator('#scene [data-layer]').count(), 2)
  assert.equal(await page.locator('#clip-name').textContent(), 'Return')
  assert.equal(await page.locator('#rows [data-frame="45"]').count(), 1)
})

test('Bézier handles, exact numeric controls and spring keys round-trip on a selected layer', async t => {
  const page = await open(t)
  await blank(page)
  await page.locator('#add-rect').click()
  await seek(page, 30)
  const x = page.locator('[data-prop="x"]')
  await x.fill('700')
  await x.blur()
  await seek(page, 0)
  await page.locator('#curve').click()
  const handle = await center(page.locator('#motion-handles circle').first())
  await page.mouse.move(handle.x, handle.y)
  await page.mouse.down()
  await page.mouse.move(handle.x - 28, handle.y - 14, { steps: 4 })
  await page.mouse.up()
  assert.ok(Number(await page.locator('#curve-x1').inputValue()) < 0.42)
  await page.locator('#curve-y2').fill('1.27')
  await page.locator('#motion-apply').click()
  assert.equal(await page.locator('#ease').inputValue(), 'cubic')
  await page.locator('#curve').click()
  assert.equal(await page.locator('#curve-y2').inputValue(), '1.27')
  await page.locator('#motion-mode').selectOption('spring')
  await page.locator('#spring-hz').fill('3.25')
  await page.locator('#motion-apply').click()
  assert.equal(await page.locator('#rows [data-frame]').count(), 31)
  await page.locator('#undo').click()
  assert.equal(await page.locator('#rows [data-frame]').count(), 2)
  const cubic = parseProject((await download(page, '#save', 'hive')).toString('utf8'))
  assert.equal(cubic.boards[0].clips[0].tracks[0].keys[0].easing.cubic._3, 1.27)
  await page.locator('#redo').click()
  const baked = parseProject((await download(page, '#save', 'hive')).toString('utf8'))
  const keys = baked.boards[0].clips[0].tracks[0].keys
  assert.equal(keys.length, 31)
  assert.ok(keys.some(key => key.value > 700))
  assert.equal(keys.at(-1).value, 700)
})

test('mobile and keyboard users can switch boards and cancel a new timeline', async t => {
  const page = await open(t, { viewport: { width: 320, height: 650 }, hasTouch: true })
  await page.locator('#file').tap()
  await page.locator('#project-items').tap()
  await page.locator('#board-new').tap()
  await page.locator('#item-name').fill('Second')
  await page.keyboard.press('Enter')
  assert.equal(await page.locator('#board-switch option').count(), 2)
  await page.locator('#clip-new').tap()
  await page.locator('#action-cancel').tap()
  assert.equal(await page.locator('#clip-switch option').count(), 1)
  await page.locator('#board-switch').selectOption('0')
  await page.keyboard.press('Escape')
  await page.locator('#file:focus').waitFor()
  assert.equal(await page.locator('#art-name').textContent(), 'Artboard 1')
})

test('the project manager and both easing modes have accessible controls', async t => {
  const page = await open(t)
  await page.addScriptTag({ path: require.resolve('axe-core/axe.min.js') })
  const check = async () => {
    const issues = await page.evaluate(async () => {
      const { violations } = await window.axe.run(document, {
        runOnly: { type:'tag', values:['wcag2a','wcag2aa','wcag21a','wcag21aa','wcag22aa'] },
      })
      return violations.map(v => [v.id, v.nodes.slice(0, 3).map(n => [n.target, n.failureSummary])])
    })
    assert.deepEqual(issues, [])
  }
  await page.locator('#manage-boards').click()
  await check()
  await page.locator('#board-rename').click()
  await check()
  await page.locator('#action-cancel').click()
  await page.locator('#organizer [data-close]').click()
  await page.locator('#curve').click()
  await check()
  await page.locator('#motion-mode').selectOption('spring')
  await check()
})

test('static SVG is imported as an embedded bitmap, survives saving and renders in PNG', async t => {
  const page = await open(t)
  await blank(page,'Image test')
  const source = '<svg xmlns="http://www.w3.org/2000/svg" width="40" height="40"><rect width="40" height="40" fill="#cf3344"/></svg>'
  await page.locator('#image-input').setInputFiles({name:'Sunset.svg',mimeType:'image/svg+xml',buffer:Buffer.from(source)})
  await page.locator('#scene image').waitFor()
  const saved = await download(page,'#save','hive')
  const layer = parseProject(saved.toString()).boards[0].layers[0]
  assert.equal(layer.type,'image')
  assert.match(layer.imageData,/^iVBOR/)
  await blank(page,'Other')
  await upload(page,saved,'Image test')
  await page.locator('#export').click()
  const bytes = await download(page,'#png','png')
  const px = await page.evaluate(async data => {
    const image = new Image()
    image.src = 'data:image/png;base64,'+data
    await image.decode()
    const canvas = document.createElement('canvas')
    canvas.height = image.height
    canvas.width = image.width
    const ctx = canvas.getContext('2d')
    ctx.drawImage(image,0,0)
    return [...ctx.getImageData(image.width/2,image.height/2,1,1).data]
  },bytes.toString('base64'))
  assert.deepEqual(px,[207,51,68,255])
  await page.locator('#image-input').setInputFiles({name:'bad.svg',mimeType:'image/svg+xml',buffer:Buffer.from(source.replace('<rect','<script>window.bad=1</script><rect'))})
  await page.locator('#message').filter({hasText:'static SVG'}).waitFor()
  assert.equal(await page.locator('#scene image').count(),1)
})

function testWav() {
  const wav = Buffer.alloc(16044)
  wav.write('RIFF'); wav.writeUInt32LE(wav.length-8,4); wav.write('WAVEfmt ',8)
  wav.writeUInt32LE(16,16); wav.writeUInt16LE(1,20); wav.writeUInt16LE(1,22)
  wav.writeUInt32LE(8000,24); wav.writeUInt32LE(16000,28); wav.writeUInt16LE(2,32)
  wav.writeUInt16LE(16,34); wav.write('data',36); wav.writeUInt32LE(wav.length-44,40)
  wav.writeInt16LE(16000,4000)
  return wav
}

test('damaged embedded PNGs cannot replace the current project or its draft', async t => {
  const page = await open(t)
  await blank(page,'Keep edits')
  await page.locator('#add-rect').click()
  const draft = () => page.evaluate(() => localStorage.getItem('hive.studio.draft.v1'))
  const before = await draft()
  const source = new URL('../Tests/HiveTests/Fixtures/StudioMotion.hive',import.meta.url)
  const project = JSON.parse(await readFile(source,'utf8'))
  const layer = project.boards[0].layers[0]
  const png = Buffer.from(layer.imageData,'base64')
  // An intact PNG header and end marker alone do not prove that pixels can decode.
  const empty = Buffer.concat([png.subarray(0,33),Buffer.alloc(20),png.subarray(-12)])
  for (const [data, error] of [[png.subarray(0,24),'Invalid image data'],[empty,'Unreadable embedded PNG']]) {
    layer.imageData = data.toString('base64')
    await page.locator('#upload').setInputFiles({
      name:'broken.hive', mimeType:'application/json', buffer:Buffer.from(JSON.stringify(project)),
    })
    await page.locator('#message').filter({hasText:error}).waitFor()
    assert.equal(await page.locator('#confirm').isVisible(),false)
    assert.equal(await page.locator('#project-name').inputValue(),'Keep edits')
    assert.equal(await draft(),before)
  }
  await page.reload()
  await page.locator('#scene rect[data-layer]').waitFor()
  assert.equal(await page.locator('#project-name').inputValue(),'Keep edits')
})

test('audio is scoped to the active board when two timelines have the same ID', async t => {
  const page = await open(t)
  const project = createProject('Two boards')
  const other = createProject().boards[0]
  other.name = 'Second board'
  other.clips[0].id = project.boards[0].clips[0].id
  project.boards.push(other)
  await upload(page,Buffer.from(JSON.stringify(project)),project.name)
  const movie = async () => {
    await page.locator('#export').click()
    await page.locator('#movie').click()
  }
  await movie()
  await page.locator('#audio-input').setInputFiles({name:'first.wav',mimeType:'audio/wav',buffer:testWav()})
  await page.locator('#waveform').waitFor()
  for (const [index,name] of [['1','No soundtrack'],['0','first.wav']]) {
    await page.locator('#movie-close').click()
    await page.locator('#manage-boards').click()
    await page.locator('#board-switch').selectOption(index)
    await page.locator('#organizer [data-close]').click()
    await movie()
    assert.equal(await page.locator('#audio-name').textContent(),name)
  }
})

test('an unfinished audio replacement blocks export and cannot attach after cancellation', async t => {
  const page = await open(t)
  const movie = async () => {
    await page.locator('#export').click()
    await page.locator('#movie').click()
  }
  await movie()
  const input = page.locator('#audio-input'), submit = page.locator('#movie-submit')
  await input.setInputFiles({name:'first.wav',mimeType:'audio/wav',buffer:testWav()})
  await page.locator('#waveform').waitFor()
  await page.evaluate(() => {
    AudioContext.prototype.decodeAudioData = function() {
      return new Promise(resolve => {
        window.finishDecode = () => {
          delete window.finishDecode
          resolve(this.createBuffer(1,8000,8000))
        }
      })
    }
  })
  for (const action of ['escape','done','complete']) {
    await input.setInputFiles({name:'replacement.wav',mimeType:'audio/wav',buffer:testWav()})
    await page.waitForFunction(() => !!window.finishDecode)
    assert.equal(await submit.isEnabled(),false)
    await page.evaluate(() => document.querySelector('#media-form').requestSubmit())
    assert.equal(await page.locator('#movie-close').textContent(),'Done')
    if (action !== 'complete') {
      if (action === 'escape') await page.keyboard.press('Escape')
      else await page.locator('#movie-close').click()
      await page.locator('#media').waitFor({state:'hidden'})
      await movie()
      assert.equal(await submit.isEnabled(),true)
    }
    await page.evaluate(() => window.finishDecode())
    assert.equal(await submit.isEnabled(),true)
    assert.equal(await page.locator('#audio-name').textContent(),action === 'complete' ? 'replacement.wav' : 'first.wav')
  }
})

test('running audio with a frozen clock falls back to the timeline and resynchronizes after resuming', async t => {
  const page = await open(t)
  await upload(page,Buffer.from(JSON.stringify(createProject('Clock',100,100,30,120))),'Clock')
  await page.evaluate(() => {
    // Chrome reported "running" while currentTime stayed at 0.005333 and
    // the playhead never left the seek frame. Use offline nodes and no device.
    const audio = new OfflineAudioContext(1,8000,8000)
    window.clock = { seconds:0.005333, offsets:[] }
    Object.defineProperties(audio,{
      state:{ value:'running' },
      currentTime:{ get:() => window.clock.seconds },
      resume:{ value:async () => {} },
    })
    const source = audio.createBufferSource.bind(audio)
    audio.createBufferSource = () => {
      const node = source()
      node.start = (_,offset) => window.clock.offsets.push(offset)
      node.stop = () => {}
      return node
    }
    window.AudioContext = function() { return audio }
  })
  await page.locator('#export').click()
  await page.locator('#movie').click()
  await page.locator('#audio-input').setInputFiles({name:'clock.wav',mimeType:'audio/wav',buffer:testWav()})
  await page.locator('#waveform').waitFor()
  await page.locator('#movie-close').click()
  await seek(page,6)
  const result = await page.evaluate(() => {
    const play = document.querySelector('#play'), frame = document.querySelector('#frame')
    // Drive animation callbacks by hand so a slow CI runner sees the same sequence.
    let now = 1000, next = 0
    const pending = new Map()
    performance.now = () => now
    window.requestAnimationFrame = fn => { pending.set(++next,fn); return next }
    window.cancelAnimationFrame = id => pending.delete(id)
    function tick(audioRunning) {
      now += 20
      if (audioRunning) window.clock.seconds += 0.02
      const callbacks = [...pending.values()]
      pending.clear()
      for (const callback of callbacks) callback(now)
      return frame.valueAsNumber
    }
    play.click()
    const frozen = Array.from({length:30},() => tick(false))
    const resumed = Array.from({length:8},() => tick(true))
    play.click()
    return { frozen, resumed, offsets:window.clock.offsets, paused:play.ariaPressed, after:tick(true) }
  })
  const last = result.frozen.at(-1)
  assert.equal(last,24, 'Expected frame 24 after a 600 ms stall from frame 6, got ' + last)
  assert.ok(result.resumed.every(frame => frame >= last), 'Resumed audio rewound the playhead')
  assert.equal(result.resumed.at(-1),28)
  assert.ok(Math.abs(result.offsets.at(-1) - last / 30) < 0.04, 'Audio did not restart at the fallback position')
  assert.equal(result.paused,'false')
  assert.equal(result.after,result.resumed.at(-1))
})

test('video dialog previews a local track and downloads a GIF without mixing in audio', async t => {
  const page = await open(t)
  await upload(page,Buffer.from(JSON.stringify(createProject('Short',100,100,24,12))),'Short')
  await page.locator('#add-rect').click()
  await page.locator('#export').click()
  await page.locator('#movie').click()
  const wav = testWav()
  await page.locator('#audio-input').setInputFiles({name:'click.wav',mimeType:'audio/wav',buffer:wav})
  await page.locator('#waveform').waitFor()
  await page.locator('#audio-trim').fill('0.1')
  await page.locator('#audio-volume').fill('50')
  await page.locator('#movie-close').click()
  await page.locator('#play').click()
  await page.waitForFunction(() => Number(document.getElementById('frame').value)>1)
  await page.locator('#play').click()
  await page.locator('#export').click()
  await page.locator('#movie').click()
  assert.equal(await page.locator('#audio-volume').inputValue(),'50')
  await page.locator('#movie-format').selectOption('gif')
  const gif = await download(page,'#movie-submit','gif')
  assert.equal(gif.subarray(0,4).toString(),'GIF8')
  await page.locator('#media').waitFor({state:'hidden'})
  await blank(page,'Other')
  await page.locator('#export').click()
  await page.locator('#movie').click()
  assert.equal(await page.locator('#audio-settings').isVisible(),false)
})

test('interactions editor builds, previews and reopens a two-state machine', async t => {
  const page = await open(t)
  const project = createProject('Trigger demo',640,360,30,90)
  const board = project.boards[0]
  board.layers.push(createLayer('rect',{x:320,y:180,width:140,height:140}))
  board.clips.push({...board.clips[0],id:'other',name:'Wave',tracks:[]})
  await upload(page,Buffer.from(JSON.stringify(project)),project.name)
  const panel = page.locator('#interactions')
  async function show() {
    await page.locator('#file').click()
    await page.locator('#state-editor').click()
    await panel.waitFor()
  }
  await show()
  for (const title of ['Rest','Wave']) {
    await page.locator('#state-name').fill(title)
    await page.locator('#add-state').click()
  }
  await page.locator('#edge-target').selectOption(board.layers[0].id)
  await page.locator('#edge-trigger').fill('Greet')
  await page.locator('#add-edge').click()
  await page.locator('#edge-event').selectOption('Timeline end')
  await page.locator('#add-edge').click()
  await page.addScriptTag({ path: require.resolve('axe-core/axe.min.js') })
  const issues = await page.evaluate(async () => {
    const { violations } = await window.axe.run(document, {
      runOnly: {type:'tag', values:['wcag2a','wcag2aa','wcag21a','wcag21aa','wcag22aa']},
    })
    return violations.map(v => [v.id,v.nodes.map(node => node.target)])
  })
  assert.deepEqual(issues,[])
  const current = page.locator('#current-state')
  assert.equal(await current.textContent(),'Rest')
  await page.locator('#machine-scene [data-layer]').first().click()
  assert.equal(await current.textContent(),'Wave')
  await page.locator('#machine-reset').click()
  await page.getByRole('button',{name:'Fire Greet'}).click()
  assert.equal(await current.textContent(),'Wave')
  await page.locator('#machine-play').click()
  await page.waitForFunction(() => document.getElementById('current-state').textContent === 'Rest')
  await panel.locator('[data-close]').click()
  const saved = await download(page,'#save','hive')
  const edited = parseProject(saved.toString())
  assert.equal(edited.boards[0].machine.transitions.length,2)
  await blank(page,'Another project')
  await upload(page,saved,project.name)
  await show()
  assert.equal(await page.locator('#edge-list button').count(),2)
})

test('a Mac HivePack survives opening, recovery and a browser save with all timelines intact', async t => {
  const page = await open(t, { noStorage:true })
  const source = new URL('../Tests/HiveTests/Fixtures/StudioMotion.hive', import.meta.url)
  const expected = parseProject(await readFile(source,'utf8'))
  const buffer = await readFile(new URL(source.href + 'pack'))
  await page.locator('#upload').setInputFiles({ name:'Signal.hivepack', mimeType:'application/octet-stream', buffer })
  await page.locator('#scene image').waitFor()
  assert.equal(await page.locator('#project-name').inputValue(),expected.name)
  await blank(page,'Scratch')
  await page.reload()
  await page.locator('#file').click()
  await page.locator('#versions').click()
  await page.locator('#versions-list button').filter({ hasText:expected.name }).first().click()
  await page.locator('#recovery').waitFor({ state:'hidden' })
  await page.locator('#scene image').waitFor()
  assert.equal(await page.locator('body').getAttribute('data-dirty'),'true')
  const copy = await download(page,'#save','hive')
  assert.deepEqual(parseProject(copy.toString('utf8')),expected)
})

test('a rotated parent keeps drag and selection in child coordinates and saves the nested transforms', async t => {
  const page = await open(t)
  await blank(page)
  await page.locator('#add-rect').click()
  await page.locator('#add-layer').click()
  await page.locator('#add-group').click()
  await page.locator('[data-prop=rotation]').fill('90')
  await page.locator('[data-prop=rotation]').blur()
  const shape = page.locator('#scene g[data-layer] rect[data-layer]')
  const from = await center(shape)
  await page.mouse.move(from.x,from.y)
  await page.mouse.down()
  await page.mouse.move(from.x+40,from.y,{ steps:4 })
  await page.mouse.up()
  const to = await center(shape)
  assert.ok(Math.abs(to.x-from.x-40) < 2 && Math.abs(to.y-from.y) < 2)
  const doc = parseProject((await download(page, '#save', 'hive')).toString('utf8'))
  const [parent,child] = doc.boards[0].layers
  assert.equal(parent.type,'group')
  assert.equal(child.parentId,parent.id)
  assert.equal(child.x,0)
  assert.ok(child.y < -10)
  await page.locator('#rig-parent').selectOption('')
  assert.equal(await shape.count(),0)
  await page.locator('#undo').click()
  assert.equal(await shape.count(),1)
})

test('mesh controls move a vertex, bind it to a keyed bone and preserve motion on reopen', async t => {
  const page = await open(t)
  await blank(page)
  await page.locator('#add-rect').click()
  await page.locator('#rig-mesh').click()
  const handle = page.locator('#overlay [data-vertex="1"]')
  const point = await center(handle)
  await page.mouse.move(point.x,point.y)
  await page.mouse.down()
  await page.mouse.move(point.x,point.y-16,{ steps:4 })
  await page.mouse.up()
  assert.ok((await center(handle)).y < point.y-12)
  await page.locator('#add-layer').click()
  await page.locator('#add-bone').click()
  const row = name => page.locator('#layers .row>button:first-child').filter({ hasText:name })
  await row('Rectangle').click()
  await page.locator('#rig-vertex').selectOption('1')
  await page.locator('#rig-bind').click()
  await page.locator('#rig-weight').fill('100')
  await page.locator('#rig-weight').blur()
  await row('Bone').click()
  await seek(page, 24)
  await page.locator('[data-prop=y]').fill('245')
  await page.locator('[data-prop=y]').blur()
  await row('Rectangle').click()
  const moved = await center(handle)
  assert.ok(moved.y < point.y - 36)
  const bytes = await download(page, '#save', 'hive')
  const [art,bone] = parseProject(bytes.toString('utf8')).boards[0].layers
  assert.equal(art.mesh.bindings[0].bone,bone.id)
  assert.equal(art.mesh.bindings[0].weights[1],1)
  assert.ok(art.mesh.offsets[1][1] < 0)
  await blank(page,'Another')
  await upload(page,bytes,'Moonrise')
  await row('Rectangle').click()
  await seek(page,24)
  assert.ok(Math.abs((await center(handle)).y - moved.y) < 1)
})
