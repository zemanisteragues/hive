// Run with node --test Scripts/check-studio-compat.mjs and swift test --filter StudioCompatibilityTests.
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { test } from 'node:test'
import { createProject, decodeProject, parseProject, sample, setKey } from '../Studio/model.js'
import { applySpring } from '../Studio/motion.js'
import { Session } from '../Studio/session.js'

const fixture = name => readFileSync(new URL('../Tests/HiveTests/Fixtures/' + name, import.meta.url))

// A 4 × 3 purple SVG passed through imageLayer in Chrome. Freeze its PNG bytes
// because browser PNG compression is implementation-specific.
const png = 'iVBORw0KGgoAAAANSUhEUgAAAAQAAAADCAYAAAC09K7GAAAAIklEQVR4AWTIMQ0AAAwCwQaJlVo7FQMrgU9+Odw+fUxUIAAAAP//gCDh6gAAAAZJREFUAwDlmgt/hAlSJAAAAABJRU5ErkJggg=='

function author() {
  const session = new Session(createProject('Signal / 虹',512,256,24,12))
  const initial = session.snapshot()
  session.manage('board','rename','Badge')
  session.manage('clip','rename','Drift')
  session.add('image',{ name:'badge.svg', width:4, height:3, x:256, y:128, fill:'none', imageData:png })
  session.layer.id = session.selected = 'badge'
  setKey(session.clip, 'badge', 'x', 0, 24, { cubic: { _0:0.25, _1:-0.15, _2:0.6, _3:1.25 } })
  setKey(session.clip, 'badge', 'x', 12, 388)
  session.manage('clip','new','Bounce')
  session.clip.loop = 'pingpong'
  setKey(session.clip, 'badge', 'y', 0, 16)
  setKey(session.clip, 'badge', 'y', 12, 176)
  applySpring(session, 2.5, 0.25)
  session.manage('board','new','Label')
  session.add('text',{ x:100, y:40 })
  session.layer.id = session.selected = 'caption'
  session.layer.text = '夜空 🌒'
  session.clip.loop = 'once'
  session.clip.fps = 60
  setKey(session.clip, 'caption', 'opacity', 0, 0, 'hold')
  setKey(session.clip, 'caption', 'opacity', 12, 1)
  // Stable identifiers let the same file serve as a readable migration fixture.
  for (const [i, board] of session.project.boards.entries()) {
    board.id = 'board-' + i
    for (const [j, clip] of board.clips.entries()) {
      clip.id = board.id + '-clip-' + j
      for (const track of clip.tracks) {
        track.id = clip.id + '-' + track.prop
        for (const key of track.keys) key.id = track.id + '-' + key.frame
      }
    }
  }
  session.commit(initial)
  return session
}

test('Mac JSON and packed archives preserve Studio edits on every board and timeline', async () => {
  const studio = author()
  const json = parseProject(fixture('StudioMotion.hive').toString())
  const archive = await decodeProject(fixture('StudioMotion.hivepack'))
  assert.deepEqual(json, studio.project)
  assert.deepEqual(archive, json)
  const [badge, label] = json.boards
  const [drift, bounce] = badge.clips
  assert.ok(Math.abs(sample(badge.layers[0],drift,3).x - 95.3636110844207) < 1e-8)
  assert.ok(Math.abs(sample(badge.layers[0],bounce,4.5).y - 243.11490545016704) < 1e-8)
  assert.equal(sample(label.layers[0],label.clips[0],11.99).opacity,0)
  assert.equal(sample(label.layers[0],label.clips[0],12).opacity,1)
  studio.undo()
  assert.equal(studio.board.layers.length,0)
  studio.undo(true)
  assert.deepEqual(parseProject(studio.json),json)
})

test('legacy single-board projects without machine bindings survive an edit, save and reload', () => {
  const legacy = JSON.parse(fixture('Projects/Legacy.hive'))
  assert.equal(legacy.boards[0].machine.bindings,undefined)
  const session = new Session(parseProject(JSON.stringify(legacy)))
  session.frame = 45
  const before = session.snapshot()
  session.add('rect')
  session.adjust('opacity',0.75)
  session.commit(before)
  const edited = new Session(parseProject(session.json))
  edited.frame = 45
  assert.equal(edited.pose.opacity,0.75)
  assert.deepEqual(edited.board.machine,legacy.boards[0].machine)
  assert.equal(edited.board.machine.states[0].clipId,edited.clip.id)
  session.undo()
  assert.deepEqual(parseProject(session.json),legacy)
})

test('a damaged timeline or truncated Mac archive cannot replace recovered Studio data', async () => {
  const session = author()
  const latest = session.json
  const damaged = JSON.parse(latest)
  damaged.boards[0].clips[1].tracks[0].layerId = 'missing'
  assert.throws(() => parseProject(JSON.stringify(damaged)),/track/i)
  await assert.rejects(decodeProject(fixture('StudioMotion.hivepack').subarray(0,-1)))
  assert.deepEqual(parseProject(latest),session.project)
})

// These immutable projects were authored with the indicated Studio version.
// An edit/save/undo round trip must preserve all original feature data.
const versions = [
  ['0.4.1','ellipse'],['0.5.0','star'],['0.6.0','image'],['0.7.0','rect'],['0.8.0','group'],
]
for (const [version,type] of versions) test('open, edit, save and undo Studio '+version, async () => {
  const bytes = fixture(version === '0.6.0' ? 'StudioMotion.hive' : 'Studio/'+version+'.hive')
  const original = await decodeProject(bytes)
  const state = new Session(structuredClone(original))
  assert.equal(state.board.layers[0].type,type)
  const before = state.snapshot()
  state.project.name += ' copy'
  state.commit(before)
  const decoded = parseProject(state.json)
  assert.equal(decoded.name, original.name+' copy')
  assert.deepEqual(decoded.boards,original.boards)
  state.undo()
  assert.deepEqual(state.project,original)
  assert.equal(state.dirty,false)
  state.undo(true)
  assert.deepEqual(state.project,decoded)
})
