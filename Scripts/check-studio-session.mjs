import assert from 'node:assert/strict'
import { test } from 'node:test'
import { createProject, parseProject, sample, validateProject } from '../Studio/model.js'
import { Session } from '../Studio/session.js'
import { example } from '../Studio/example.js'
import { previewClock } from '../Studio/media.js'

test('healthy audio stays the master clock for a two-hour preview despite callback jitter', () => {
  const clock = previewClock(1.25,500,4)
  for (let i = 0; i <= 72000; ++i) {
    // A coarse audio clock updates ten times a second. The callback timer
    // runs 100 ppm fast with another 0–6 ms of scheduling jitter.
    const ms = 500 + i * 100.01 + i % 7
    const expected = 1.25 + i/10
    assert.ok(Math.abs(clock.read(ms,4+i/10,true)-expected) < 1e-9)
    assert.ok(Math.abs(clock.read(ms+40,4+i/10,true)-expected) < 1e-9)
    assert.equal(clock.silent,false)
  }
})

test('a stalled, suspended or reset audio clock recovers without rewinding a seek', () => {
  const clock = previewClock(8,100,7)
  assert.equal(clock.read(350,7.25,true),8.25)
  assert.equal(clock.read(450,7.25,true),8.25)
  assert.equal(clock.read(600,7.25,true),8.5)
  assert.equal(clock.silent,true)
  assert.equal(clock.read(850,7.25,true),8.75)
  assert.equal(clock.read(1100,7.26,true),9)
  assert.equal(clock.silent,false)
  assert.equal(clock.read(1350,7.51,true),9.25)
  assert.equal(clock.read(1600,7.51,false),9.5)
  assert.equal(clock.read(1850,0,true),9.75)
  assert.equal(clock.silent,true)
  assert.equal(clock.read(2100,0.01,true),10)
  assert.equal(clock.silent,false)
})

function edit(session, mutate) {
  const before = session.snapshot()
  mutate()
  return session.commit(before)
}

test('example project survives a file round trip with real motion', () => {
  const project = example()
  const copy = parseProject(JSON.stringify(project))
  assert.deepEqual(copy,project)
  const [board] = copy.boards
  const [clip] = board.clips
  const birds = board.layers.find(layer => layer.name === 'Swifts')
  assert.notEqual(sample(birds,clip,0).x,sample(birds,clip,clip.duration / 2).x)
  assert.equal(sample(birds,clip,0).x,sample(birds,clip,clip.duration).x)
})

test('a compound drag has one starting key and one undo snapshot', () => {
  const session = new Session(createProject())
  edit(session, () => session.add('rect'))
  const x = session.pose.x
  session.frame = 45
  edit(session, () => {
    for (let step = 1; step <= 50; step++) session.adjust('x', x + step)
  })
  assert.deepEqual(session.tracks[0].keys.map(k => [k.frame,k.value]),[[0,x],[45,x+50]])
  session.undo()
  assert.equal(session.pose.x,x)
  assert.equal(session.tracks.length,0)
  session.undo(true)
  assert.equal(session.pose.x,x+50)
  assert.equal(session.frame,45)
  session.undo()
  edit(session, () => session.adjust('rotation',27))
  assert.equal(session.future.length,0)
})

test('duplicate creates independent layers and tracks and removal clears references', () => {
  const s = new Session(example())
  const original = s.layer.id, firstKeys = structuredClone(s.tracks)
  edit(s, () => s.arrange('duplicate'))
  assert.notEqual(s.layer.id,original)
  assert.equal(s.tracks.length, firstKeys.length)
  assert.ok(s.tracks.every((track,i) => track.id !== firstKeys[i].id))
  validateProject(s.project)
  const removed = s.layer.id
  edit(s, () => s.arrange('remove'))
  assert.ok(!s.clip.tracks.some(t => t.layerId === removed))
  assert.equal(s.layer.id,original)
  assert.deepEqual(s.tracks,firstKeys)
  s.undo()
  assert.equal(s.layer.id,removed)
})

test('untracked edits stay static with auto-key off and locked layers reject edits', () => {
  const s = new Session(createProject())
  edit(s, () => s.add('star'))
  s.auto = false
  s.frame = 15
  edit(s, () => s.adjust('x',123))
  assert.equal(s.tracks.length,0)
  assert.equal(s.layer.x,123)
  edit(s, () => s.keyPosition())
  assert.equal(s.tracks.length,2)
  edit(s, () => { s.layer.locked = true })
  assert.equal(edit(s, () => {
    s.adjust('x',400)
    s.arrange('remove')
    s.toggle('width')
    s.keyPosition()
  }),false)
  s.frame = 0
  assert.equal(s.pose.x,123)
})

test('undo stays bounded and saved-state comparison follows undo and redo', () => {
  const s = new Session(createProject())
  edit(s, () => s.add('ellipse'))
  for (let i = 0; i < 140; i++) edit(s, () => s.adjust('y',i))
  assert.equal(s.past.length,100)
  s.baseline = s.json
  assert.equal(s.dirty,false)
  s.undo()
  assert.equal(s.dirty,true)
  s.undo(true)
  assert.equal(s.dirty,false)
})

test('each timeline has independent keys on the same layers, and layer actions affect all timelines', () => {
  const s = new Session(createProject())
  edit(s, () => s.add('rect'))
  const original = s.selected
  s.frame = 20
  edit(s, () => s.adjust('rotation', 70))
  const first = structuredClone(s.clip)
  edit(s, () => s.manage('clip', 'duplicate', 'Return'))
  assert.equal(s.clipIndex, 1)
  assert.equal(s.selected, original)
  assert.notEqual(s.clip.id, first.id)
  assert.notEqual(s.tracks[0].id, first.tracks[0].id)
  assert.notEqual(s.keys[0].id, first.tracks[0].keys[0].id)
  s.frame = 20
  edit(s, () => s.adjust('rotation', 10))
  edit(s, () => s.arrange('duplicate'))
  const copy = s.selected
  assert.notEqual(copy, original)
  for (const clip of s.board.clips) assert.ok(clip.tracks.some(t => t.layerId === copy))
  edit(s, () => s.arrange('remove'))
  for (const clip of s.board.clips) assert.ok(clip.tracks.every(t => t.layerId !== copy))
  assert.equal(s.pose.rotation, 10)
  assert.deepEqual(s.board.clips[0], first)
  edit(s, () => s.manage('clip', 'new', 'Idle'))
  assert.equal(s.pose.rotation, 0)
  assert.equal(s.tracks.length, 0)
  assert.equal(s.board.layers.length, 1)
})

test('artboard copies remap every layer and track, navigation stays outside project history', () => {
  const s = new Session(example())
  edit(s, () => s.manage('clip', 'duplicate', 'Alternate'))
  const source = structuredClone(s.board)
  edit(s, () => s.manage('board', 'duplicate', 'Night'))
  assert.equal(s.boardIndex, 1)
  assert.notEqual(source.id, s.board.id)
  assert.equal(s.board.clips.length, 2)
  for (const clip of s.board.clips) {
    assert.ok(clip.tracks.length)
    for (const track of clip.tracks) {
      assert.ok(s.board.layers.some(l => l.id === track.layerId))
      assert.ok(!source.layers.some(l => l.id === track.layerId))
    }
  }
  edit(s, () => s.manage('clip','rename','Morning'))
  assert.equal(s.clip.name, 'Morning')
  s.baseline = s.json
  s.activate(0, 1)
  assert.deepEqual(s.board, source)
  assert.equal(s.clip.name, 'Alternate')
  assert.equal(s.dirty, false)
  assert.equal(s.past.length, 3)
  s.frame = 44
  edit(s, () => s.manage('board','remove'))
  assert.equal(s.board.name, 'Night')
  assert.equal(s.frame, 0)
  s.undo()
  assert.deepEqual(s.board, source)
  assert.deepEqual([s.boardIndex, s.clipIndex, s.frame], [0, 1, 44])
  s.undo(true)
  assert.equal(s.board.name, 'Night')
  assert.throws(() => s.manage('board','remove'))
  assert.throws(() => s.activate(0, 100))
  s.manage('clip','remove')
  assert.throws(() => s.manage('clip','remove'))
})

test('import preserves board order, sorts all timelines and rejects invalid inactive boards', () => {
  const s = new Session(createProject())
  s.manage('board', 'new', 'Second')
  s.manage('clip', 'new', 'Motion')
  s.add('rect')
  s.frame = 18
  s.adjust('x', 255)
  const expected = structuredClone(s.project)
  s.clip.tracks[0].keys.reverse()
  assert.deepEqual(parseProject(JSON.stringify(s.project)), expected)
  for (const invalidate of [
    p => { p.boards[1].id = p.boards[0].id },
    p => { p.boards[1].clips[1].id = p.boards[1].clips[0].id },
    p => { p.boards[1].clips[1].tracks[0].layerId = 'gone' },
    p => { p.boards[1].clips[1].tracks[0].keys[0].easing = { spring: {} } },
    p => { p.boards[1].machine.states.push({}) },
  ]) {
    const invalid = structuredClone(expected)
    invalidate(invalid)
    assert.throws(() => parseProject(JSON.stringify(invalid)))
  }
})

test('spring follows underdamped, critical and overdamped unit responses at physical times', async () => {
  const { spring, springSamples } = await import('../Studio/motion.js')
  assert.equal(spring(0, 2, 0.2), 0)
  assert.equal(spring(0.25, 2, 0), 2)
  assert.ok(Math.abs(spring(1 / (2 * Math.PI), 1, 1) - (1 - 2 / Math.E)) < 1e-13)
  assert.ok(spring(0.25, 2, 0.25) > 1)
  assert.ok(spring(0.25, 2, 1) > spring(0.25, 2, 1.5))
  for (const damping of [0, 0.001, 0.998, 1, 1.001, 4.5]) {
    const slow = springSamples(75, 30, 2.1, damping)
    const fast = springSamples(150, 60, 2.1, damping)
    for (let i = 0; i < slow.length; i++) {
      assert.ok(Number.isFinite(slow[i]))
      assert.equal(slow[i], fast[i*2+1])
    }
  }
  assert.throws(() => springSamples(1_000_000, 60, 3, 0.5))
  assert.throws(() => springSamples(40, 60, 0, 0.5))
})

test('spring keys preserve all authored endpoints, later intervals and undo as one edit', async () => {
  const { applySpring } = await import('../Studio/motion.js')
  const s = new Session(createProject())
  edit(s, () => s.add('ellipse'))
  s.frame = 19
  edit(s, () => s.adjust('x', 600))
  s.frame = 40
  edit(s, () => { s.adjust('x', 800); s.adjust('y', 350) })
  const original = structuredClone(s.tracks)
  s.frame = 0
  edit(s, () => applySpring(s, 3, 0.3))
  assert.equal(s.tracks[0].keys.length, 21)
  assert.equal(s.tracks[1].keys.length, 41)
  assert.deepEqual(s.tracks[0].keys.slice(-2), original[0].keys.slice(-2))
  assert.ok(s.tracks[0].keys.slice(0, 19).some(k => k.value > 600))
  assert.deepEqual(parseProject(s.json), s.project)
  s.undo()
  assert.deepEqual(s.tracks, original)
  s.layer.locked = true
  assert.throws(() => applySpring(s, 3, 0.3))
})

test('hierarchy world matrices compose pivot, skew, rotation, reflection and child-first source order', async () => {
  const { Rig, inverse, mapPoint } = await import('../Studio/rig.js')
  const s = new Session(createProject())
  s.add('rect', { x:10, y:5 })
  const child = s.layer
  s.add('group')
  Object.assign(child,{x:10,y:5})
  Object.assign(s.layer, { x:20, y:30, rotation:90, pivotX:2, pivotY:1, scaleX:2, scaleY:-0.5, skewX:45 })
  s.board.layers.reverse()
  const rig = new Rig(s.board.layers)
  assert.deepEqual(rig.ordered.map(l => l.type), ['group','rect'])
  const world = rig.world(child.id)
  const [x,y] = mapPoint(world,[0,0])
  assert.ok(Math.abs(x-24) < 1e-9 && Math.abs(y-45) < 1e-9)
  const original = mapPoint(inverse(world), mapPoint(world, [21,-7]))
  assert.ok(Math.abs(original[0]-21) < 1e-9 && Math.abs(original[1]+7) < 1e-9)
  assert.deepEqual(parseProject(JSON.stringify(s.project)), s.project)
  s.layer.parentId = child.id
  assert.throws(() => validateProject(s.project), /Circular/)
  s.layer.parentId = 'missing'
  assert.throws(() => validateProject(s.project), /parent/)
})

test('group duplication remaps children, clips and skeleton references without changing the original', async () => {
  const { Rig, newMesh, bindBone, setWeight } = await import('../Studio/rig.js')
  const s = new Session(createProject())
  s.add('rect')
  const art = s.layer
  s.add('group')
  const group = s.layer
  s.add('bone')
  const bone = s.layer
  bone.parentId = group.id
  art.mesh = newMesh()
  bindBone(new Rig(s.board.layers), art, bone.id)
  setWeight(art.mesh, bone.id, 0, 0.8)
  s.frame = 10
  s.adjust('rotation', 45)
  s.manage('clip','duplicate','Back')
  s.selected = group.id
  const before = structuredClone(s.project)
  s.commit(s.snapshot())
  edit(s, () => s.arrange('duplicate'))
  const children = s.board.layers.filter(l => l.parentId === s.selected)
  const duplicate = children.find(l => l.type === 'bone')
  const copy = children.find(l => l.type === 'rect')
  assert.notEqual(duplicate.id,bone.id)
  assert.equal(copy.mesh.bindings[0].bone,duplicate.id)
  assert.equal(art.mesh.bindings[0].bone,bone.id)
  assert.ok(s.board.clips.every(c => c.tracks.some(t => t.layerId === duplicate.id)))
  edit(s, () => s.arrange('remove'))
  assert.deepEqual(s.project,before)
  edit(s, () => s.manage('board','duplicate','A second board'))
  assert.deepEqual(parseProject(s.json),s.project)
  const clonedBone = s.board.layers.find(l => l.type === 'bone')
  s.selected = clonedBone.id
  assert.throws(() => s.arrange('remove'), /Unbind/)
  assert.notEqual(clonedBone.id,bone.id)
})

test('mesh solver blends independent bone transforms and rejects unbound or invalid data', async () => {
  const { Rig, newMesh, bindBone, setWeight, vertices } = await import('../Studio/rig.js')
  const { warpPoint, meshPath } = await import('../Studio/warp.js')
  const s = new Session(createProject())
  s.add('rect', { x:100, y:200, width:100, height:100 })
  const art = s.layer
  art.radius = 0
  art.mesh = newMesh(2,2)
  s.add('bone')
  const a = s.layer
  s.add('bone')
  const b = s.layer
  const rest = new Rig(s.board.layers)
  bindBone(rest, art, a.id)
  bindBone(rest, art, b.id)
  setWeight(art.mesh,a.id,1,0.8)
  setWeight(art.mesh,b.id,1,0.5)
  assert.deepEqual(art.mesh.bindings.map(b => b.weights[1]), [0.5,0.5])
  a.x += 20
  b.y -= 40
  const rig = new Rig(s.board.layers)
  const points = vertices(rig, art).map(v => v.point)
  assert.deepEqual(points[1],[10,-70])
  assert.deepEqual(warpPoint(art.mesh,points,0.5,0),[-20,-60])
  assert.match(meshPath(rig,art), /L10 -70/)
  assert.deepEqual(parseProject(JSON.stringify(s.project)),s.project)
  for (const bad of [
    m => { m.rows = 9 }, m => { m.offsets.pop() }, m => { m.bindings[0].bone = 'absent' },
    m => { m.bindings[0].weights[1] = 1 }, m => { m.bindings[0].weights.pop() },
    m => { m.bindings[0].layerToBone = [0,0,0,0,0,0] }, m => { m.bindings.push(m.bindings[0]) },
  ]) {
    const p = structuredClone(s.project)
    bad(p.boards[0].layers[0].mesh)
    assert.throws(() => validateProject(p))
  }
})
