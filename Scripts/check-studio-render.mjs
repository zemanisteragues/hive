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
  for (const file of ['model.js', 'images.js', 'machine.js', 'render.js', 'rig.js', 'warp.js']) {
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
      // Read back once, including when a reference checks every pixel.
      const pixels = ctx.getImageData(0, 0, canvas.width, canvas.height)
      return (x, y) => {
        const start = 4 * (y * pixels.width + x)
        return Array.from(pixels.data.subarray(start, start + 4))
      }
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

test('SVG preview drops only the overflowing subtree and recovers when the easing overshoot ends', async t => {
  const page = await fixture(t)
  const states = await page.evaluate(() => {
    // The ancestors compose to 1e306. Both endpoint poses fit, but the
    // interpolated scale at frame 30 exceeds the finite transform range.
    for (let i = 0; i < 102; i++) {
      board.layers.push(createLayer('group', { id:String(i), parentId:i ? String(i-1) : null, scaleX:1000 }))
    }
    board.layers.push(createLayer('group', { id:'branch', parentId:'101' }),
      createLayer('rect', { id:'leaf', parentId:'branch' }), createLayer('ellipse', { id:'safe' }))
    setKey(clip,'branch','scaleX',0,1,{ cubic:{ _0:0.25, _1:1000, _2:0.75, _3:1000 } })
    setKey(clip,'branch','scaleX',60,2)
    const doc = parseProject(JSON.stringify(project)).boards[0]
    let sibling
    return [0,30,60].map(frame => {
      render(stage,doc,doc.clips[0],frame)
      sibling ??= stage.querySelector('[data-layer=safe]')
      return {
        branch: !!stage.querySelector('[data-layer=branch]'),
        leaf: !!stage.querySelector('[data-layer=leaf]'),
        sibling: !!sibling && sibling === stage.querySelector('[data-layer=safe]'),
        finite: !/NaN|Infinity/.test(stage.outerHTML),
      }
    })
  })
  const visible = { branch:true, leaf:true, sibling:true, finite:true }
  assert.deepEqual(states, [visible, { ...visible, branch:false, leaf:false }, visible])
})

test('PNG matches a full pixel reference for a moving, rotated clip and nested artwork', async t => {
  const page = await fixture(t)
  const mismatches = await page.evaluate(async () => {
    board.background = '#112233'
    const root = createLayer('group',{ y:50, rotation:90 })
    const mask = createLayer('group',{ parentId:root.id, x:6, y:-8, width:44, height:24, clip:true })
    const base = createLayer('rect',{ parentId:mask.id, width:100, height:80, fill:'#FF6600' })
    const stripe = createLayer('rect',{ parentId:mask.id, y:3, width:20, height:16, fill:'#00FFDD' })
    board.layers.push(root,mask,base,stripe)
    setKey(clip,root.id,'x',0,40,'linear')
    setKey(clip,root.id,'x',60,160)
    setKey(clip,stripe.id,'x',0,-20,'linear')
    setKey(clip,stripe.id,'x',60,20)
    // A quarter turn maps local (x,y) to (-y,x). The clip becomes 24 by
    // 44, centered at (rootX+8,56). The stripe clips at opposite ends.
    const background = [17,34,51,255], orange = [255,102,0,255], aqua = [0,255,221,255]
    const errors = []
    for (const [frame,rootX,top,bottom] of [[0,40,34,46],[30,100,46,66],[60,160,66,78]]) {
      const pixel = await readPNG(frame)
      for (let y = 0; y < 100; y++) for (let x = 0; x < 200; x++) {
        const inside = x >= rootX-4 && x < rootX+20 && y >= 34 && y < 78
        const front = x >= rootX-3 && x < rootX+13 && y >= top && y < bottom
        const expected = front ? aqua : inside ? orange : background
        const actual = pixel(x,y)
        if (!expected.every((v,i) => Math.abs(v-actual[i]) <= 1)) {
          errors.push({frame,x,y,expected,actual})
          if (errors.length === 5) return errors
        }
      }
    }
    return errors
  })
  assert.deepEqual(mismatches,[])
})

test('nested transforms and bone-weighted mesh points reach PNG and animated SVG without visible bones', async t => {
  const page = await fixture(t)
  const result = await page.evaluate(async () => {
    const { Rig, newMesh, bindBone, setWeight } = await import('./rig.js')
    board.background = 'none'
    const group = createLayer('group',{ x:25,y:10 })
    const bone = createLayer('bone',{ x:20,y:0, width:50, fill:'#00FF00' })
    const shape = createLayer('rect',{ width:40,height:40,x:25,y:40,parentId:group.id,fill:'#FF0000' })
    board.layers.push(shape,group,bone)
    shape.mesh = newMesh()
    bindBone(new Rig(board.layers), shape, bone.id)
    setWeight(shape.mesh, bone.id, 1, 1)
    setKey(clip, bone.id, 'y', 0, 0, 'linear')
    setKey(clip, bone.id, 'y', 30, -20, 'linear')
    setKey(clip, group.id, 'x', 0, 25, 'linear')
    setKey(clip, group.id, 'x', 30, 35, 'linear')
    const before = await readPNG(0), after = await readPNG(30)
    const svg = await openSVG()
    const warped = svg.querySelector('path')
    svg.setCurrentTime(1.025)
    await new Promise(resolve => requestAnimationFrame(() => requestAnimationFrame(resolve)))
    const bounds = warped.getBBox(), matrix = warped.getCTM()
    return {
      before:before(50,18), after:after(50,18), bone:before(20,1),
      paths:svg.querySelectorAll('path').length, globalY:bounds.y+matrix.f, x:matrix.e,
      hasCurve:!!warped.querySelector('animate[attributeName=d]'),
    }
  })
  assert.equal(result.before[3],0)
  assert.deepEqual(result.after,[255,0,0,255])
  assert.equal(result.bone[3],0)
  assert.equal(result.paths,1)
  assert.ok(result.hasCurve)
  assert.ok(Math.abs(result.globalY-10)<1, JSON.stringify(result))
  assert.ok(Math.abs(result.x-60)<1, JSON.stringify(result))
})

test('an articulated image mesh deforms its pixels in SVG and PNG without duplicating embedded bytes', async t => {
  const page = await fixture(t)
  const value = await page.evaluate(async () => {
    const { Rig, newMesh, bindBone, setWeight } = await import('./rig.js')
    const canvas = document.createElement('canvas')
    canvas.width = canvas.height = 24
    const ctx = canvas.getContext('2d')
    ctx.fillStyle = '#F00000'
    ctx.fillRect(0,0,24,24)
    const imageData = canvas.toDataURL().split(',')[1]
    const image = createLayer('image',{ x:50,y:50,width:50,height:50,imageData,mesh:newMesh() })
    const bone = createLayer('bone',{ x:0,y:0 })
    board.background = 'none'
    board.layers.push(image,bone)
    bindBone(new Rig(board.layers),image,bone.id)
    for (let i = 0; i < 9; i++) setWeight(image.mesh,bone.id,i,1)
    setKey(clip,bone.id,'x',0,0,'linear')
    setKey(clip,bone.id,'x',30,100,'linear')
    const before = await readPNG(0)
    const after = await readPNG(30)
    const svg = await openSVG()
    const group = svg.querySelector('use').parentElement
    svg.setCurrentTime(0)
    await new Promise(resolve => requestAnimationFrame(() => requestAnimationFrame(resolve)))
    const from = group.getCTM().e
    svg.setCurrentTime(1.07)
    await new Promise(resolve => requestAnimationFrame(() => requestAnimationFrame(resolve)))
    return { images:svg.querySelectorAll('image').length, from, to:group.getCTM().e,
      first:before(34,38), second:after(134,38), empty:after(34,38) }
  })
  assert.equal(value.images,1)
  assert.deepEqual(value.first,[240,0,0,255])
  assert.deepEqual(value.second,[240,0,0,255])
  assert.equal(value.empty[3],0)
  assert.ok(Math.abs(value.to - value.from - 100) < 1, JSON.stringify(value))
})

test('native rectangular clip masks, animated glow and blend mode survive preview and export', async t => {
  const page = await fixture(t)
  const value = await page.evaluate(async () => {
    const parent = createLayer('group',{ x:100,y:50,width:40,height:40,clip:true })
    const art = createLayer('rect',{ width:100,height:100,parentId:parent.id,fill:'#FEAC22',blend:'Multiply',blur:8 })
    board.background = 'none'
    board.layers.push(parent,art)
    setKey(clip,art.id,'blur',0,8,'linear')
    setKey(clip,art.id,'blur',60,20,'linear')
    const png = await readPNG(30)
    const svg = await openSVG()
    return { center:png(100,50),outside:png(130,50), blend:svg.querySelector('[filter]').style.mixBlendMode,
      blur:svg.querySelector('feDropShadow animate')?.getAttribute('values') }
  })
  assert.deepEqual(value.center,[254,172,34,255])
  assert.equal(value.outside[3],0)
  assert.equal(value.blend,'multiply')
  assert.equal(value.blur,'4;10')
})
