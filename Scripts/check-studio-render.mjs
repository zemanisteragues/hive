// npm ci --prefix Examples/Piplo
// HIVE_BROWSER=chrome|webkit|firefox node --test Scripts/check-studio-render.mjs
import assert from 'node:assert/strict'
import { readFile } from 'node:fs/promises'
import { createRequire } from 'node:module'
import { after, before, test } from 'node:test'

const { chromium, firefox, webkit } = createRequire(new URL('../Examples/Piplo/package.json', import.meta.url))('playwright-core')
const engine = process.env.HIVE_BROWSER ?? 'chrome'
const driver = new Map([['chrome', chromium], ['firefox', firefox], ['webkit', webkit]]).get(engine)
assert.ok(driver, 'Use chrome, firefox or webkit for HIVE_BROWSER')
let browser
const modules = new Map()
before(async () => {
  for (const file of ['model.js', 'images.js', 'machine.js', 'render.js']) {
    modules.set('/' + file, await readFile(new URL('../Studio/' + file, import.meta.url), 'utf8'))
  }
  browser = await driver.launch(engine === 'chrome' ? { channel: 'chrome' } : {})
  console.log(engine, browser.version())
})
after(async () => { await browser?.close() })

async function fixture(t) {
  const page = await browser.newPage({ viewport: { width: 400, height: 400 } })
  const errors = []
  page.on('pageerror', error => errors.push(error.message))
  t.after(async () => {
    await page.close()
    assert.deepEqual(errors, [])
  })
  await page.route('**/*', route => {
    const url = new URL(route.request().url())
    if (url.origin !== 'https://hive.test') {
      errors.push('Unexpected external request')
      return route.abort()
    }
    if (url.protocol === 'blob:') return route.continue()
    if (modules.has(url.pathname)) return route.fulfill({ contentType: 'text/javascript', body: modules.get(url.pathname) })
    return route.fulfill({ contentType: 'text/html', body: '<!doctype html><body style="margin:0"><svg width="200" height="100"></svg>' })
  })
  await page.goto('https://hive.test/')
  await page.evaluate(async () => {
    Object.assign(window, await import('./model.js'), await import('./render.js'))
    window.stage = document.querySelector('svg')
    window.project = createProject('Test', 200, 100, 30, 60)
    window.board = project.boards[0]
    window.clip = board.clips[0]
    window.openSVG = async () => {
      const blob = await exportSVG(board, clip)
      if (blob.type !== 'image/svg+xml') throw Error('Wrong SVG type')
      const frame = document.createElement('iframe')
      frame.width = 200
      frame.height = 100
      const url = URL.createObjectURL(blob)
      try {
        await new Promise((resolve, reject) => {
          frame.onload = resolve
          frame.onerror = reject
          frame.src = url
          document.body.append(frame)
        })
        const svg = frame.contentDocument.documentElement
        // Let the embedded document initialize its SMIL clock before seeking.
        await new Promise(resolve => frame.contentWindow.requestAnimationFrame(resolve))
        svg.pauseAnimations()
        return svg
      } finally {
        URL.revokeObjectURL(url)
      }
    }
    window.readPNG = async frame => {
      const blob = await exportPNG(board, clip, frame)
      if (blob.type !== 'image/png') throw Error('Wrong PNG type')
      const bitmap = await createImageBitmap(blob)
      const canvas = document.createElement('canvas')
      canvas.width = bitmap.width
      canvas.height = bitmap.height
      const ctx = canvas.getContext('2d')
      ctx.drawImage(bitmap, 0, 0)
      bitmap.close()
      return (x, y) => Array.from(ctx.getImageData(x, y, 1, 1).data)
    }
  })
  return page
}

test('preview reuses shapes, repaints layer order and selects through hidden or locked layers', async t => {
  const page = await fixture(t)
  const result = await page.evaluate(() => {
    const base = createLayer('rect', { id: 'base', x: 50, y: 50 })
    const top = createLayer('ellipse', { id: 'top', x: 50, y: 50 })
    board.layers.push(base, top)
    const hit = () => {
      render(stage, board, clip, 0)
      return document.elementFromPoint(50, 50).getAttribute('data-layer')
    }
    const first = hit()
    const original = stage.querySelector('ellipse')
    top.locked = true
    const through = hit()
    const reused = original === stage.querySelector('ellipse')
    top.locked = false
    top.opacity = 0
    const transparent = hit()
    top.opacity = 1
    top.hidden = true
    const hidden = hit()
    const omitted = !stage.querySelector('ellipse')
    top.hidden = false
    board.layers.reverse()
    const reordered = hit()
    board.layers.pop()
    return [first, through, reused, transparent, hidden, omitted, reordered, hit(), stage.querySelectorAll('[data-layer]').length]
  })
  assert.deepEqual(result, ['top', 'base', true, 'base', 'base', true, 'base', 'top', 1])
})

test('PNG preserves transparent background, per-frame colors, gradients and native front layer order', async t => {
  const page = await fixture(t)
  const result = await page.evaluate(async () => {
    board.background = 'none'
    const sky = createLayer('rect', { x: 50, y: 50, gradient: { type: 'linear', x1: 0.5, x2: 0.5, y1: 0, y2: 1,
      stops: [{ offset: 0, color: '#FF0000' }, { offset: 1, color: '0000FF' }] } })
    const dot = createLayer('ellipse', { x: 50, y: 50, width: 20, height: 20, fill: '#00FF00', locked: true })
    const hidden = createLayer('rect', { x: 150, y: 50, hidden: true })
    const path = createLayer('path', { x: 120, y: 12, fill: '#FF000080', d: 'M-5 -5H5V5H-5Z' })
    board.layers.push(sky, dot, hidden, path)
    setKey(clip, dot.id, 'x', 0, 50, 'linear')
    setKey(clip, dot.id, 'x', 60, 150)
    parseProject(JSON.stringify(project))
    const start = await readPNG(0)
    const last = await readPNG(60)
    return [start(50, 50), last(150, 50), start(150, 50), start(120, 12), last(35, 0), last(35, 99)]
  })
  assert.deepEqual(result.slice(0, 4), [[0, 255, 0, 255], [0, 255, 0, 255], [0, 0, 0, 0], [255, 0, 0, 128]])
  assert.ok(result[4][0] > 250 && result[4][2] < 5)
  assert.ok(result[5][2] > 250 && result[5][0] < 5)
})

test('an exported standalone SVG treats project names and text as data, without event handlers or links', async t => {
  const page = await fixture(t)
  const result = await page.evaluate(async () => {
    const text = '🖌 </text><script>throw 1</script><image href="https://example.org/"/> &  ink'
    board.name = text
    board.layers.push(createLayer('text', { x: 80, y: 50, text, fontFamily: 'font" onload="throw 1' }))
    render(stage, board, clip, 0)
    const svg = await openSVG()
    return [svg.querySelector('title').textContent, svg.querySelector('text').textContent, text,
      stage.querySelectorAll('script, image, [onload]').length, svg.querySelectorAll('script, image, [onload], [data-layer]').length]
  })
  assert.equal(result[0], result[2])
  assert.equal(result[1], result[2])
  assert.deepEqual(result.slice(3), [0, 0])
})

for (const loop of ['once', 'loop', 'pingpong']) {
  test('SMIL clocks match independently eased X/Y, pivot, rotation and scale in ' + loop, async t => {
    const page = await fixture(t)
    const checks = await page.evaluate(async loop => {
      const layer = createLayer('ellipse', { x: 10, y: 50, skewX: 8, pivotX: 7 })
      board.layers.push(layer)
      clip.loop = loop
      for (const [prop, first, last, delay, easing] of [
        ['x', 10, 120, 0, 'linear'], ['y', 20, 80, 12, 'easeInOut'], ['rotation', 0, 70, 0, 'easeIn'],
        ['scaleX', 0.9, 1.4, 3, 'easeOut'], ['pivotY', 0, 18, 3, 'linear'],
      ]) {
        setKey(clip, layer.id, prop, delay, first, easing)
        setKey(clip, layer.id, prop, 54, last)
      }
      const svg = await openSVG()
      const motion = svg.querySelector('ellipse')
      const checks = []
      for (const f of [0, 7.5, 24, 39, 57, 66, 90, 105, 129]) {
        const expected = loop === 'loop' ? f % 60 : loop === 'once' ? Math.min(60, f) : 60 - Math.abs(60 - f % 120)
        render(stage, board, clip, expected)
        svg.setCurrentTime(f / 30)
        const a = stage.querySelector('ellipse').getCTM(), b = motion.getCTM()
        checks.push([f, ...['a', 'b', 'c', 'd', 'e', 'f'].map(k => Math.abs(a[k] - b[k]))])
      }
      return checks
    }, loop)
    for (const [frame, ...differences] of checks) {
      assert.ok(Math.max(...differences) < 0.12, 'Frame ' + frame + ' transform error ' + differences.join(', '))
    }
  })
}

test('SVG keeps held keys static then follows an overshooting curve and centered shape dimensions', async t => {
  const page = await fixture(t)
  const checks = await page.evaluate(async () => {
    const layer = createLayer('rect', { x: 100, y: 50, radius: 3, stroke: '#000000' })
    board.layers.push(layer)
    clip.loop = 'once'
    setKey(clip, layer.id, 'width', 0, 20, 'hold')
    setKey(clip, layer.id, 'width', 24, 40, { cubic: { _0: 0.2, _1: 1.4, _2: 0.8, _3: 1.3 } })
    setKey(clip, layer.id, 'width', 60, 120)
    const svg = await openSVG()
    const rect = svg.querySelector('rect[rx]')
    return [0, 18, 23, 25, 42, 54, 60].map(frame => {
      svg.setCurrentTime(frame / clip.fps)
      const { x, width } = rect.getBBox()
      // Firefox rounds SMIL seeks to milliseconds. Sample the time the
      // browser actually reached on the steep side of the overshoot.
      const actualFrame = svg.getCurrentTime() * clip.fps
      return [frame, sample(layer, clip, actualFrame).width, x, width]
    })
  })
  assert.ok(checks[5][1] > 120)
  for (const [frame, expected, x, width] of checks) {
    assert.ok(Math.abs(expected - width) < 0.1, 'Width at ' + frame + ' is ' + width + ', expected ' + expected)
    assert.ok(Math.abs(x + width / 2) < 0.01)
  }
})

test('polygon and star points animate both size axes and preserve exact topology', async t => {
  const page = await fixture(t)
  const checks = await page.evaluate(async () => {
    for (const type of ['polygon', 'star']) {
      const layer = createLayer(type, { sides: 4, width: 40, height: 40 })
      board.layers.push(layer)
      for (const [prop, start, end] of [['width', 40, 100], ['height', 40, 60]]) {
        setKey(clip, layer.id, prop, prop === 'width' ? 0 : 10, start, 'linear')
        setKey(clip, layer.id, prop, 60, end)
      }
    }
    const svg = await openSVG()
    svg.setCurrentTime(1)
    return Array.from(svg.querySelectorAll('polygon'), p => {
      const box = p.getBBox()
      return [p.points.numberOfItems, box.width, box.height]
    })
  })
  for (const [i, [count, width, height]] of checks.entries()) {
    assert.equal(count, i ? 8 : 4)
    assert.ok(Math.abs(width - 70) < 0.1)
    assert.ok(Math.abs(height - 48) < 0.1)
  }
  assert.equal(checks.length, 2)
})

test('independent previews do not share gradient IDs, stale stops or cached geometry', async t => {
  const page = await fixture(t)
  const result = await page.evaluate(() => {
    const layer = createLayer('star', { x: 100, y: 50, gradient: { type: 'linear', x1: 0, y1: 0, x2: 1, y2: 1,
      stops: [{ offset: 0, color: '#112233' }, { offset: 0.5, color: '#445566' }, { offset: 1, color: '#778899' }] } })
    board.layers.push(layer)
    const other = stage.cloneNode(false)
    document.body.append(other)
    render(stage, board, clip, 0)
    render(other, board, clip, 0)
    const different = stage.querySelector('linearGradient').id !== other.querySelector('linearGradient').id
    layer.sides = 9
    layer.gradient.stops.splice(1, 1)
    render(stage, board, clip, 0)
    const targets = [stage, other].map(node => [
      node.querySelectorAll('stop').length, node.querySelector('polygon').points.numberOfItems,
    ])
    delete layer.gradient
    render(stage, board, clip, 0)
    return [different, targets, stage.querySelectorAll('stop').length, stage.querySelector('polygon').getAttribute('fill')]
  })
  assert.deepEqual(result, [true, [[2, 18], [3, 10]], 0, '#A78BFA'])
})

test('sparse million-frame animation cannot allocate an unbounded polygon sequence', async t => {
  const page = await fixture(t)
  const error = await page.evaluate(async () => {
    clip.duration = 1_000_000
    const star = createLayer('star', { sides: 256 })
    board.layers.push(star)
    for (const prop of ['width', 'height']) {
      setKey(clip, star.id, prop, 0, 20, prop === 'width' ? 'linear' : 'easeIn')
      setKey(clip, star.id, prop, clip.duration, 60)
    }
    try { await exportSVG(board, clip) }
    catch (error) { return error.message }
    return ''
  })
  assert.match(error, /sides or duration/)
})
