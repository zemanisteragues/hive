import assert from 'node:assert/strict'
import { test } from 'node:test'
import { createProject, parseProject, sample, validateProject } from '../Studio/model.js'
import { Session } from '../Studio/session.js'
import { example } from '../Studio/example.js'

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
