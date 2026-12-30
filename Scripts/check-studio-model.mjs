// node --test Scripts/check-studio-model.mjs
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { test } from 'node:test'
import { deflateSync } from 'node:zlib'
import {
  createLayer, createProject, decodeProject, ease, easePoints, limits, moveKeys,
  parseProject, removeKey, retime, sample, sampleLayers, setKey, validateProject,
} from '../Studio/model.js'

function scene(duration = 90) {
  const project = createProject('Orbit 🪐', 800, 480, 30, duration)
  const board = project.boards[0]
  const clip = board.clips[0]
  const layer = createLayer('rect', { x: 100, y: 200, radius: 12 })
  board.layers.push(layer)
  return { project, board, layer, clip }
}

const flatCurve = { cubic: { _0: 0, _1: 1, _2: 0, _3: 1 } }

function gradient() {
  return { type: 'linear', x1: 0.5, y1: 0, x2: 0.5, y2: 1,
    stops: [{ offset: 0, color: '#423A9F' }, { offset: 1, color: '#F4E5FF' }] }
}

// Stable IDs keep the same example reproducible across the Swift and JS tests.
function studioFixture() {
  const { project, board, layer, clip } = scene()
  board.id = 'board'
  clip.id = 'clip'
  layer.id = 'square'
  layer.gradient = gradient()
  setKey(clip, layer.id, 'x', 0, 100, 'ease')
  setKey(clip, layer.id, 'x', 30, 250, 'hold')
  setKey(clip, layer.id, 'x', 90, 400)
  setKey(clip, layer.id, 'rotation', 0, 0, flatCurve)
  setKey(clip, layer.id, 'rotation', 90, 90, 'linear')
  for (const track of clip.tracks) {
    track.id = track.prop
    for (const key of track.keys) key.id = track.id + '-' + key.frame
  }
  return project
}

test('the example decoded in StudioProjectTests.swift is an editor-generated v1 project', () => {
  const text = readFileSync(new URL('../Tests/HiveTests/Fixtures/Studio.hive', import.meta.url), 'utf8')
  const project = parseProject(text)
  assert.deepEqual(project, studioFixture())
  const { layers: [layer], clips: [clip] } = project.boards[0]
  assert.ok(Math.abs(sample(layer, clip, 15).x - 220.3605081377286) < 1e-9)
  assert.ok(Math.abs(sample(layer, clip, 11.25).rotation - 78.75) < 1e-9)
  assert.equal(sample(layer, clip, 89.99).x, 250)
  assert.equal(sample(layer, clip, 90).x, 400)
})

test('new projects are independent and supported layer fields survive JSON round trips', () => {
  const { project, board } = scene()
  for (const type of ['ellipse', 'star', 'polygon', 'path', 'text']) {
    board.layers.push(createLayer(type, { text: 'Hello ℍ <&> 日本語', d: 'M0 0l50 50Z', fill: '#0000FF99' }))
  }
  const other = createProject()
  assert.equal(other.boards[0].layers.length, 0)
  assert.notEqual(other.boards[0].id, board.id)
  assert.deepEqual(parseProject(JSON.stringify(project)), project)
  assert.throws(() => createLayer('image'))
})

test('paths preserve compact commands and reject incomplete segments even after a valid prefix', () => {
  const { project, layer } = scene()
  layer.type = 'path'
  for (const d of ['M0-2L.2.7z', 'm0,0 4.5,-2e-2 4,-5', 'M-5 -5H5V5H-5Z',
    'M4 0C1 1 3 4 5 6S2 4 5 6Q7 8 9 0t1 2', 'M10 20A2 2 30 0110 20z']) {
    layer.d = d
    assert.equal(parseProject(JSON.stringify(project)).boards[0].layers[0].d, d)
  }
  for (const d of ['', 'M', 'L5 6', 'M2,,3', 'M1 0z 1 2', 'M1 2 L4 1e600',
    'M0 0C4 5', 'M0 0A1 2 3 4 5 6 7', 'M1 2L5 6,']) {
    layer.d = d
    assert.throws(() => validateProject(project), /SVG path/)
  }
})

test('inserts stay sorted and editing a key preserves its ID and curve unless explicitly changed', () => {
  const { layer, clip } = scene()
  const initial = setKey(clip, layer.id, 'x', 75, 500, 'linear')
  const originalID = initial.id
  setKey(clip, layer.id, 'x', 5, -100)
  setKey(clip, layer.id, 'x', 60, 200)
  const changed = setKey(clip, layer.id, 'x', 75, 700)
  assert.equal(changed.id, originalID)
  assert.deepEqual(changed.easing, { linear: {} })
  assert.deepEqual(clip.tracks[0].keys.map(k => k.frame), [5, 60, 75])
  assert.equal(sample(layer, clip, -10).x, -100)
  assert.equal(sample(layer, clip, 60).x, 200)
  assert.equal(sample(layer, clip, 100).x, 700)
  assert.equal(layer.x, 100)
  assert.deepEqual(setKey(clip, layer.id, 'x', 75, 700, 'hold').easing, { hold: {} })
  const saved = structuredClone(clip)
  for (const frame of [-1, 1.1, NaN, 91]) assert.throws(() => setKey(clip, layer.id, 'y', frame, 1))
  assert.throws(() => setKey(clip, layer.id, 'x', 75, Infinity))
  assert.throws(() => setKey(clip, layer.id, 'x', 75, 300, 'unknown'))
  assert.throws(() => setKey(clip, layer.id, '__proto__', 75, 0))
  assert.deepEqual(clip, saved)
})

test('moving a pose is atomic and deleting the last key removes its track', () => {
  const { clip, layer } = scene()
  setKey(clip, layer.id, 'x', 20, 100)
  setKey(clip, layer.id, 'y', 20, 200)
  setKey(clip, layer.id, 'y', 40, 250)
  setKey(clip, 'peer', 'y', 20, 300)
  const original = structuredClone(clip)
  for (const to of [20, 40, 100, -1]) assert.equal(moveKeys(clip, layer.id, 20, to), false)
  assert.deepEqual(clip, original)
  assert.equal(moveKeys(clip, layer.id, 20, 50), true)
  assert.deepEqual(clip.tracks.map(t => t.keys.map(k => k.frame)), [[50], [40, 50], [20]])
  assert.equal(removeKey(clip, layer.id, 'x', 50), true)
  assert.equal(removeKey(clip, layer.id, 'x', 50), false)
  assert.equal(clip.tracks.length, 2)
  assert.equal(removeKey(clip, layer.id, 'y', 40), true)
  assert.deepEqual(clip.tracks[0].keys.map(k => k.frame), [50])
})

test('changing fps alone preserves frames, shortening rounds ties up and retains later collisions', () => {
  const { clip, layer } = scene(100)
  for (const frame of [100, 25, 70, 0, 30]) setKey(clip, layer.id, 'x', frame, frame)
  const before = structuredClone(clip.tracks)
  retime(clip, 60, 100)
  assert.equal(clip.fps, 60)
  assert.deepEqual(clip.tracks, before)
  assert.throws(() => retime(clip, 24, 0))
  assert.equal(clip.fps, 60)
  retime(clip, 30, 2)
  assert.deepEqual(clip.tracks[0].keys.map(k => [k.frame, k.value]), [[0, 0], [1, 70], [2, 100]])
  retime(clip, 30, 999999)
  assert.deepEqual(clip.tracks[0].keys.map(k => k.frame), [0, 500000, 999999])
})

test('preset and custom Bézier interpolation handle flat tangents without overshooting the endpoints', () => {
  assert.deepEqual(easePoints('linear'), [0, 0, 1, 1])
  assert.equal(easePoints('hold'), null)
  assert.equal(ease('hold', 0.9999), 0)
  assert.equal(ease('hold', 1), 1)
  assert.ok(Math.abs(ease(flatCurve, 1e-12) - (1 - (1 - 1e-4) ** 3)) < 1e-10)
  assert.ok(ease({ cubic: { _0: 0.1, _1: 1.8, _2: 0.3, _3: 1.4 } }, 0.5) > 1)
  for (const mode of ['linear', 'ease', 'easeIn', 'easeOut', 'easeInOut', 'hold']) {
    let last = 0
    assert.equal(ease(mode, 0), 0)
    for (let step = 1; step <= 1000; step++) {
      const current = ease({ [mode]: {} }, step / 1000)
      assert.ok(current >= last && current <= 1, mode)
      last = current
    }
    assert.equal(last, 1)
  }
})

test('deterministic randomized edits agree with a reference linear interpolator at subframe times', () => {
  let seed = 4731
  function random() {
    seed = (Math.imul(seed, 1664525) + 1013904223) >>> 0
    return seed / 2 ** 32
  }
  const { project, board, clip } = scene(1000)
  for (let i = 0; i < 15; i++) board.layers.push(createLayer('ellipse'))
  for (const layer of board.layers) {
    for (let n = 0; n < 80; n++) {
      setKey(clip, layer.id, 'x', Math.floor(random() * 1001), random() * 200 - 100, 'linear')
    }
  }
  validateProject(project)
  for (let i = 0; i < 100; i++) {
    const frame = random() * 1000
    const rendered = sampleLayers(board.layers, clip, frame)
    for (const [j, layer] of board.layers.entries()) {
      const keys = clip.tracks[j].keys
      const a = keys.findLast(k => k.frame <= frame) ?? keys[0]
      const b = keys.find(k => k.frame >= frame) ?? keys.at(-1)
      const expected = a === b ? a.value : ((b.frame - frame) * a.value + (frame - a.frame) * b.value) / (b.frame - a.frame)
      assert.ok(Math.abs(rendered[j].x - expected) < 1e-10)
      assert.deepEqual(sample(layer, clip, frame), rendered[j])
    }
  }
})

test('reject malformed or unsupported documents before replacing an open project', () => {
  for (const text of ['', '{', 'true', 'null', '{"__proto__":{}}', '{"version":1,"boards":[null]}']) {
    assert.throws(() => parseProject(text), Error)
  }
  const malformed = [
    p => { p.version++ }, p => { p.name = '\ud800' }, p => { p.boards.push(p.boards[0]) },
    (_, b) => { b.width = 0 }, (_, b) => { b.height = limits.dimension + 1 },
    (_, b) => { b.machine.inputs.push({}) }, (_, b) => { b.clips.length = 0 },
    (_, b) => { b.layers.push(b.layers[0]) }, (_, b) => { b.layers = Array(limits.layers + 1).fill({}) },
    (p, b, l) => { l.type = 'unknown' }, (p, b, l) => { l.type = ['rect'] },
    (p, b, l) => { l.script = 'x = 10' }, (p, b, l) => { l.parentId = 'hidden' },
    (p, b, l) => { l.fill = 'url(data:)' }, (p, b, l) => { l.opacity = 1.1 },
    (p, b, l) => { l.hidden = 0 }, (p, b, l) => { l.text = 'bad\0text' },
    (p, b, l) => { l.gradient.stops.reverse() }, (p, b, l) => { l.gradient.type = 'radial' },
    (p, b, l) => { l.gradient.stops.length = 1 }, (p, b, l) => { l.sides = 2.5 },
    (p, b, l) => { l.type = 'path'; l.d = '<script>' }, (p, b, l) => { l.unrecognized = 1 },
    (p, b, l, c) => { c.duration = 0 }, (p, b, l, c) => { c.fps = 241 },
    (p, b, l, c, t) => { t.layerId = 'absent' }, (p, b, l, c, t) => { t.prop = 'constructor' },
    (p, b, l, c, t) => { t.keys[0].frame = 0.5 }, (p, b, l, c, t) => { t.keys[1].frame = 0 },
    (p, b, l, c, t) => { t.keys[0].easing = { cubic: { _0: 2, _1: 1, _2: 1, _3: 1 } } },
    (p, b, l, c, t) => { t.keys[0].easing = { linear: {}, hold: {} } },
    (p, b, l, c, t) => { t.keys[0].value = 2e9 },
    (p, b, l, c, t) => { c.tracks.push({ ...t, id: 'copy' }) },
  ]
  for (const change of malformed) {
    const p = studioFixture(), b = p.boards[0], c = b.clips[0]
    change(p, b, b.layers[0], c, c.tracks[0])
    assert.throws(() => parseProject(JSON.stringify(p)), Error, String(change))
  }
  const unsupported = readFileSync(new URL('../web/samples/Pip.hive', import.meta.url), 'utf8')
  assert.throws(() => parseProject(unsupported), /Hive for Mac/)
})

function packed(bytes, size = bytes.length) {
  const header = Buffer.alloc(12)
  header.write('HIVEPK')
  header.writeUInt16BE(1, 6)
  header.writeUInt32BE(size, 8)
  return Buffer.concat([header, deflateSync(bytes)])
}

test('reads v1 JSON and HivePack from offset views and normalizes native key order', async () => {
  const project = studioFixture()
  project.boards[0].clips[0].tracks[0].keys.reverse()
  delete project.boards[0].machine.bindings
  const bytes = Buffer.from(JSON.stringify(project))
  const offset = Buffer.concat([Buffer.alloc(7), packed(bytes)]).subarray(7)
  const expected = studioFixture()
  delete expected.boards[0].machine.bindings
  assert.deepEqual(await decodeProject(offset), expected)
  assert.deepEqual(await decodeProject(bytes), expected)
})

test('rejects corrupt and oversized files, including expansion beyond the declared length', async () => {
  const bytes = Buffer.from(JSON.stringify(studioFixture()))
  const archive = packed(bytes)
  const wrong = Buffer.from(archive)
  wrong[7] = 2
  const corrupt = Buffer.from(archive)
  corrupt[corrupt.length - 1] ^= 1
  for (const file of [
    wrong, corrupt, packed(bytes, 0), packed(bytes, limits.bytes + 1), packed(bytes, bytes.length + 1),
    packed(bytes, bytes.length - 1), packed(Buffer.alloc(4 * 1024 * 1024), 100),
    archive.subarray(0, 8), archive.subarray(0, archive.length - 1), Buffer.concat([archive, Buffer.of(0)]),
    Buffer.of(0xff), new Uint8Array(limits.fileBytes + 1),
  ]) await assert.rejects(() => decodeProject(file), Error)
})
