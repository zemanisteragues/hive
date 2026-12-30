import assert from 'node:assert/strict'
import test from 'node:test'
import { createProject, createLayer, id, setKey, parseProject, validateProject } from '../Studio/model.js'
import { addState, connect, events, manual, automatic, player, removeTransition, removeState } from '../Studio/machine.js'
import { Session } from '../Studio/session.js'

function fixture(kind = 'Click', target = true) {
  const project = createProject('States',640,360,30,30)
  const board = project.boards[0], m = board.machine
  const layer = createLayer('rect', {x:180,y:150})
  board.layers.push(layer)
  board.clips[0].name = 'Idle'
  board.clips.push({...board.clips[0],id:id(),name:'Wave',tracks:[]})
  setKey(board.clips[1],layer.id,'rotation',0,30)
  setKey(board.clips[1],layer.id,'rotation',30,90)
  const idle = addState(m,id,board.clips[0],'Idle')
  const wave = addState(m,id,board.clips[1],'Wave')
  connect(m,id,idle,wave,kind,target ? layer.id : '','Start')
  connect(m,id,wave,idle,automatic,'','')
  return {project,board,m,idle,wave,layer}
}

test('native trigger, listener and timeline-end transitions survive a v1 save round trip', () => {
  const {project,board,m,idle,wave,layer} = fixture()
  assert.deepEqual(parseProject(JSON.stringify(project)),project)
  assert.equal(m.entry,idle)
  const sim = player(board)
  sim.event('Click','other')
  assert.equal(sim.step(0).current,idle)
  sim.event('Click',layer.id)
  assert.equal(sim.step(0).current,wave)
  assert.equal(sim.step(500).frame,15)
  assert.equal(sim.step(500).current,idle)
  assert.equal(sim.step(0).current,idle)
  sim.trigger(m.inputs[0].id)
  assert.equal(sim.step(0).current,wave)
})

for (const kind of events) {
  test(kind + ' distinguishes artboard boundaries and targeted layers', () => {
    for (const target of [true,false]) {
      const {board,idle,wave,layer} = fixture(kind,target)
      const sim = player(board)
      const boundary = kind.endsWith('enter') || kind.endsWith('leave')
      if (target || boundary) {
        sim.event(kind,target ? undefined : layer.id)
        assert.equal(sim.step(0).current,idle)
      }
      sim.event(kind,target || !boundary ? layer.id : undefined)
      assert.equal(sim.step(0).current,wave)
    }
  })
}

test('ordered transitions and one-shot triggers do not chain through a cycle', () => {
  const {board,m,idle,wave} = fixture(manual)
  connect(m,id,wave,idle,manual,'','Back')
  const sim = player(board)
  for (const input of m.inputs) sim.trigger(input.id)
  assert.equal(sim.step(Number.NaN).current,wave)
  assert.equal(sim.step(-1).current,wave)
  sim.trigger(m.inputs[1].id)
  assert.equal(sim.step(0).current,idle)
})

test('reject broken references, advanced blending, bindings and unknown fields', () => {
  for (const mutate of [
    m => m.entry = 'missing',
    m => m.states[1].clipId = 'missing',
    m => m.states[1].x = Infinity,
    m => m.states[1].id = m.states[0].id,
    m => m.inputs[0].type = 'Boolean',
    m => m.listeners[0].layerId = 'missing',
    m => m.listeners[0].toggle = true,
    m => m.transitions[0].duration = 120,
    m => m.transitions[0].to = 'missing',
    m => m.transitions[0].conditions[0].inputId = 'missing',
    m => m.transitions[1].exit = 0,
    m => m.bindings.push({}),
    m => m.custom = 'unsupported',
  ]) {
    const {project,m} = fixture()
    mutate(m)
    assert.throws(() => validateProject(project),Error,String(mutate))
  }
})

test('duplicate artboards remap referenced clips and layers and protect deletion', () => {
  const session = new Session(fixture().project)
  const before = session.snapshot()
  session.manage('board','duplicate','Copy')
  assert.ok(session.commit(before))
  const b = session.board
  assert.equal(b.machine.listeners[0].layerId,b.layers[0].id)
  assert.equal(b.machine.states[1].clipId,b.clips[1].id)
  assert.throws(() => session.manage('clip','remove'),/Interactions/)
  assert.throws(() => session.arrange('remove'),/Interactions/)
  session.undo()
  assert.equal(session.project.boards.length,1)
})

test('linked states require explicit disconnection and removing an edge cleans up its listener', () => {
  const {project,m,idle,wave} = fixture()
  assert.throws(() => removeState(m,idle))
  assert.throws(() => connect(m,id,idle,wave,'Click',m.listeners[0].layerId,'Duplicate'))
  for (const edge of [...m.transitions]) removeTransition(m,edge.id)
  assert.equal(m.listeners.length + m.inputs.length,0)
  removeState(m,idle)
  assert.equal(m.entry,wave)
  removeState(m,wave)
  validateProject(project)
})

test('clicks reach parent listeners and boundary events only target the crossed layer', () => {
  for (const kind of events) {
    const {board,idle,wave,layer} = fixture(kind)
    const child = createLayer('rect',{parentId:layer.id})
    const grandchild = createLayer('ellipse',{parentId:child.id})
    board.layers.push(grandchild,child)
    const runner = player(board)
    runner.event(kind,grandchild.id)
    const boundary = kind === 'Pointer enter' || kind === 'Pointer leave'
    assert.equal(runner.step(0).current,boundary ? idle : wave)
  }
})
