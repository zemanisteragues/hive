// node --test Scripts/check-scene.mjs
import assert from 'node:assert/strict'
import { mkdtempSync, readFileSync, rmSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { test } from 'node:test'
import { parseProject } from '../Studio/model.js'
import { linear, mirror, scene } from '../lib/scene.mjs'

const demo = () => scene({ name: 'Demo', width: 400, height: 200, fps: 30, frames: 60 })

test('layers keep their order, parents and defaults', () => {
  const s = demo()
  const stage = s.group('stage', 'Stage')
  const box = s.rect('box', 'Box', { parent: stage, x: 50, y: 40, width: 20, height: 10, fill: '#112233' })
  const label = s.text('label', 'Label', 'Hi', { x: 200, y: 100, fontSize: 24 })
  assert.deepEqual(s.layers.map(layer => layer.id), ['stage', 'box', 'label'])
  assert.equal(stage.fill, 'none')
  assert.equal(stage.parentId, undefined)
  assert.equal(box.parentId, 'stage')
  assert.equal(box.opacity, 1)
  assert.equal(label.text, 'Hi')
  assert.throws(() => s.rect('box', 'Again'), /identifier “box”/)
  assert.throws(() => s.rect('', 'Nameless'), /identifier/)
  assert.throws(() => s.rect('lost', 'Lost', { parent: { id: 'elsewhere' } }), /parent/)
})

test('paths are centred on their outline and pivots use parent coordinates', () => {
  const s = demo()
  const wedge = s.path('wedge', 'Wedge', 'M100 50 L140 50 L120 90 Z', { fill: '#FFCC00', pivot: [120, 90] })
  assert.deepEqual([wedge.x, wedge.y, wedge.width, wedge.height], [120, 70, 40, 40])
  assert.equal(wedge.d, 'M-20 -20 L20 -20 L0 20 Z')
  assert.deepEqual([wedge.pivotX, wedge.pivotY], [0, 20])
  const dot = s.ellipse('dot', 'Dot', { x: 30, y: 30, width: 10, height: 10, pivot: [10, 50] })
  assert.deepEqual([dot.pivotX, dot.pivotY], [-20, 20])
  assert.throws(() => s.path('arc', 'Arc', 'M0 0 A5 5 0 0 1 10 10'), /M, L, C, Q and Z/)
  assert.throws(() => s.path('odd', 'Odd', 'M0 0 L5'), /pairs/)
  assert.equal(mirror('M10 5 L30 8', 100), 'M190 5 L170 8')
})

test('keys are ordered, named and eased', () => {
  const s = demo()
  const box = s.rect('box', 'Box')
  s.keys(box, 'x', [[0, 10, 'linear'], [30, 50.126, [0.2, 0, 0.1, 1.4]], [60, 10]])
  const track = s.project().boards[0].clips[0].tracks[0]
  assert.deepEqual(track, { id: 'box.x', layerId: 'box', prop: 'x', keys: [
    { id: 'box.x.0', frame: 0, value: 10, easing: { linear: {} } },
    { id: 'box.x.30', frame: 30, value: 50.13, easing: { cubic: { _0: 0.2, _1: 0, _2: 0.1, _3: 1.4 } } },
    { id: 'box.x.60', frame: 60, value: 10, easing: { easeInOut: {} } },
  ] })
  assert.throws(() => s.keys(box, 'x', [[0, 1]]), /already has keys for x/)
  assert.throws(() => s.keys(box, 'y', [[0, 1], [61, 2]]), /frame 61 is outside 0–60/)
  assert.throws(() => s.keys(box, 'y', [[20, 1], [20, 2]]), /does not come after frame 20/)
  assert.throws(() => s.keys(box, 'y', [[0, 1, 'bouncy']]), /Unknown easing “bouncy”/)
  assert.throws(() => s.keys({ id: 'stranger' }, 'y', [[0, 1]]), /not a layer/)
})

test('shots cut between blocks and show holds opacity', () => {
  const s = demo()
  const box = s.rect('box', 'Box', { x: 5 })
  s.shots(box, 'x', { 20: [[0, 100, 'linear'], [10, 140]], 40: [[0, 300]] }, value => value + 1)
  s.show(box, 20, 50)
  const [x, opacity] = s.project().boards[0].clips[0].tracks
  assert.deepEqual(x.keys.map(key => [key.frame, key.value, Object.keys(key.easing)[0]]),
    [[0, 5, 'hold'], [20, 101, 'linear'], [30, 141, 'hold'], [40, 301, 'hold']])
  assert.deepEqual(opacity.keys.map(key => [key.frame, key.value, Object.keys(key.easing)[0]]),
    [[0, 0, 'hold'], [20, 1, 'hold'], [50, 0, 'hold']])
  const always = s.rect('always', 'Always')
  s.show(always, 0)
  assert.deepEqual(s.project().boards[0].clips[0].tracks[2].keys.map(key => [key.frame, key.value]), [[0, 1]])
})

test('a camera group centres a point at a zoom', () => {
  const s = demo()
  const view = s.group('view', 'Camera')
  s.camera(view, { 0: [[0, 200, 100, 1], [29, 100, 50, 2]], 30: [[0, 300, 150, 4]] })
  const tracks = Object.fromEntries(s.project().boards[0].clips[0].tracks.map(track =>
    [track.prop, track.keys.map(key => [key.frame, key.value, Object.keys(key.easing)[0]])]))
  // The point (cx, cy) lands on the middle of the 400 × 200 artboard.
  assert.deepEqual(tracks.x, [[0, 0, 'easeInOut'], [29, 0, 'hold'], [30, -1000, 'hold']])
  assert.deepEqual(tracks.y, [[0, 0, 'easeInOut'], [29, 0, 'hold'], [30, -500, 'hold']])
  assert.deepEqual(tracks.scaleX, [[0, 1, 'easeInOut'], [29, 2, 'hold'], [30, 4, 'hold']])
  assert.deepEqual(tracks.scaleY, tracks.scaleX)
})

test('a saved scene opens in Studio and errors name the layer', () => {
  const folder = mkdtempSync(join(tmpdir(), 'hive-scene-'))
  try {
    const s = scene({ name: 'Saved', width: 320, height: 180, fps: 24, frames: 48, background: '#101820',
      artboard: 'Card', timeline: 'Pulse', loop: 'pingpong' })
    const sky = s.rect('sky', 'Sky', { x: 160, y: 90, width: 320, height: 180,
      gradient: linear(0.5, 0, 0.5, 1, [[0, '#203040'], [1, '#6080A0']]) })
    s.keys(sky, 'opacity', [[0, 0.4], [48, 1]])
    const file = join(folder, 'Saved.hive')
    assert.equal(s.save(file), '1 layers, 1 tracks, 2 keys, 1 KiB')
    const project = parseProject(readFileSync(file, 'utf8'))
    const board = project.boards[0]
    assert.deepEqual([project.name, board.name, board.width, board.height, board.background], ['Saved', 'Card', 320, 180, '#101820'])
    assert.deepEqual([board.clips[0].name, board.clips[0].fps, board.clips[0].duration, board.clips[0].loop], ['Pulse', 24, 48, 'pingpong'])
    assert.equal(board.layers[0].gradient.stops.length, 2)
  } finally {
    rmSync(folder, { recursive: true, force: true })
  }
  const bad = demo()
  bad.rect('box', 'Crate', { opacity: 1.5 })
  assert.throws(() => bad.project(), /Layer “Crate”: Invalid layer size, opacity or shape settings\./)
  const late = demo()
  late.rect('box', 'Crate', { x: Infinity })
  assert.throws(() => late.project(), /Layer “Crate”: Invalid layer geometry: x must be a finite number\./)
})
