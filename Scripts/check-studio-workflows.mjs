// node --test Scripts/check-studio-workflows.mjs
import assert from 'node:assert/strict'
import { describe, test } from 'node:test'
import { addState, automatic, connect, describe as rule, manual, player, removeState, removeTransition } from '../Studio/machine.js'
import { createLayer, createProject, decodeProject, id, parseProject, retime, sample, setKey } from '../Studio/model.js'
import { applySpring } from '../Studio/motion.js'
import { Session } from '../Studio/session.js'

// A button nested inside a panel opens a door on another timeline. The door
// takes half a second to open. Its end transition returns to the first pose.
function scene(event = 'Click', target = 'button') {
  const project = createProject('Entrance',480,320,20,20)
  const board = project.boards[0], graph = board.machine
  const panel = createLayer('group',{ name:'Panel' })
  const button = createLayer('ellipse',{ name:'Button', parentId:panel.id })
  const door = createLayer('rect',{ name:'Door' })
  board.layers.push(panel,button,door)
  const idle = board.clips[0]
  idle.name = 'Idle'
  const open = { ...idle, id:id(), name:'Open', fps:40, tracks:[] }
  board.clips.push(open)
  setKey(open,door.id,'rotation',0,0,'linear')
  setKey(open,door.id,'rotation',20,90,'linear')
  const waiting = addState(graph,id,idle,'Waiting')
  const moving = addState(graph,id,open,'Moving')
  connect(graph,id,waiting,moving,event,{button:button.id,panel:panel.id,board:''}[target],'Enter')
  connect(graph,id,moving,waiting,automatic,'','')
  return new Session(parseProject(JSON.stringify(project)))
}

function edit(session, change) {
  const before = session.snapshot()
  change()
  assert.equal(session.commit(before),true)
}

function duplicate(session) {
  edit(session,() => session.manage('board','duplicate','Second entrance'))
  assert.equal(session.boardIndex,1)
}

async function reopen(session) {
  const bytes = new TextEncoder().encode(session.json)
  const opened = new Session(await decodeProject(bytes))
  assert.deepEqual(opened.project,session.project)
  assert.equal(opened.dirty,false)
  assert.equal(opened.past.length + opened.future.length,0)
  return opened
}

describe('Given an interactive artboard copied into a second scene and reopened', () => {
  for (const event of ['Click','Pointer down','Pointer up','Pointer enter','Pointer leave']) {
    const boundary = event === 'Pointer enter' || event === 'Pointer leave'
    for (const target of ['button','panel','board']) {
      test('when ' + event + ' targets the ' + target + ', only the intended listener drives the copied animation', async () => {
        const session = scene(event,target)
        duplicate(session)
        const [original,copy] = (await reopen(session)).project.boards
        const [panel,button,door] = copy.layers
        assert.equal(button.parentId,panel.id)
        const [idle,open] = copy.clips
        const graph = copy.machine
        const trigger = rule(graph,graph.transitions[0])
        assert.equal(trigger.event,event)
        assert.equal(trigger.layerId,{button:button.id,panel:panel.id,board:''}[target])
        assert.equal(trigger.input.name,'Enter')
        const preview = player(copy)
        // Boundary events belong to the precise crossed node. Other pointer
        // events can also activate a listener on its enclosing group or board.
        preview.event(event === 'Click' ? 'Pointer down' : 'Click',button.id)
        assert.equal(preview.step(0).clip,idle)
        if (target !== 'board' || boundary) {
          preview.event(event, target === 'button' ? panel.id : boundary ? button.id : door.id)
          assert.equal(preview.step(0).clip,idle)
        }
        if (target !== 'board') {
          preview.event(event,original.layers[0].id)
          assert.equal(preview.step(0).clip,idle)
        }
        const hit = boundary ? {button:button.id,panel:panel.id,board:undefined}[target] : button.id
        preview.event(event,hit)
        assert.equal(preview.step(0).clip,open)
        const halfway = preview.step(250)
        assert.equal(halfway.frame,10)
        assert.equal(sample(door,halfway.clip,halfway.frame).rotation,45)
        assert.equal(preview.step(249).clip,open)
        assert.equal(preview.step(1).clip,idle)
        assert.equal(preview.step(0).frame,0)
      })
    }
  }
})

describe('Given simultaneous triggers and end transitions', () => {
  for (const first of ['Timeline end','Trigger']) {
    test('when both match, the first saved rule wins (' + first + ') and the losing trigger expires', async () => {
      const session = scene(manual)
      const graph = session.board.machine
      const [idle,moving] = graph.states
      edit(session,() => {
        const done = addState(graph,id,session.board.clips[1],'Finished')
        connect(graph,id,moving.id,done,manual,'','Finish')
        if (first === manual) graph.transitions.reverse()
      })
      const board = (await reopen(session)).board
      const runner = player(board)
      runner.trigger(graph.inputs[0].id)
      assert.equal(runner.step(0).current,moving.id)
      runner.trigger(graph.inputs[1].id)
      runner.trigger(graph.inputs[0].id)
      const expected = first === manual ? graph.states[2].id : idle.id
      assert.equal(runner.step(500).current,expected)
      assert.equal(runner.step(0).current,expected)
    })
  }

  for (const [mode,expected] of [['once',20],['loop',5],['pingpong',15]]) {
    test('when the return rule is deleted, playback follows ' + mode + ' and undo restores the return', async () => {
      const session = scene(manual)
      const graph = session.board.machine
      if (session.board.clips[1].loop !== mode) edit(session,() => { session.board.clips[1].loop = mode })
      edit(session,() => removeTransition(graph,graph.transitions[1].id))
      const board = (await reopen(session)).board
      const runner = player(board)
      runner.trigger(graph.inputs[0].id)
      runner.step(0)
      const pose = runner.step(625)
      assert.equal(pose.clip,board.clips[1])
      assert.equal(pose.frame,expected)
      assert.equal(sample(board.layers[2],pose.clip,pose.frame).rotation,expected * 4.5)
      session.undo()
      const restored = player(session.board)
      restored.trigger(graph.inputs[0].id)
      restored.step(0)
      assert.equal(restored.step(500).current,graph.entry)
    })
  }
})

describe('Given a selected layer in the second timeline of a copied artboard', () => {
  const commands = [
    ['rename the board', s => s.manage('board','rename','夜空 🌒'), s => assert.equal(s.board.name,'夜空 🌒')],
    ['rename the timeline', s => s.manage('clip','rename','Arrival'), s => assert.equal(s.clip.name,'Arrival')],
    ['duplicate the timeline', s => s.manage('clip','duplicate','Alternative'), s => {
      assert.equal(s.board.clips.length,3)
      assert.notEqual(s.tracks[0].keys[0].id,s.board.clips[1].tracks[0].keys[0].id)
      assert.equal(s.board.machine.states[1].clipId,s.board.clips[1].id)
    }],
    ['insert a blank timeline', s => s.manage('clip','new','Still'), s => {
      assert.equal(s.clip.fps,40)
      assert.deepEqual(s.clip.tracks,[])
      assert.equal(s.board.layers.length,3)
    }],
    ['insert a blank board', s => s.manage('board','new','Lobby'), s => {
      assert.equal(s.board.width,480)
      assert.equal(s.board.clips.length,1)
      assert.equal(s.selected,null)
    }],
    ['delete the second board', s => s.manage('board','remove'), s => assert.equal(s.project.boards.length,1)],
    ['duplicate the animated door', s => s.arrange('duplicate'), s => {
      assert.equal(s.board.layers.length,4)
      assert.equal(s.tracks[0].layerId,s.selected)
      assert.ok(Math.abs(s.pose.rotation - 31.5) < 1e-10)
    }],
    ['delete the animated door', s => s.arrange('remove'), s => {
      assert.equal(s.clip.tracks.length,0)
      assert.equal(s.board.layers.length,2)
    }],
    ['group the animated door', s => s.add('group'), s => {
      assert.equal(s.layer.type,'group')
      assert.equal(s.board.layers.at(-1).parentId,s.selected)
    }],
    ['change a keyed pose', s => s.adjust('rotation',120), s => assert.equal(s.pose.rotation,120)],
    ['key both axes', s => s.keyPosition(), s => assert.deepEqual(s.tracks.map(t => t.prop),['rotation','x','y'])],
    ['change the default state', s => { s.board.machine.entry = s.board.machine.states[1].id },
      s => assert.equal(player(s.board).step(0).clip,s.board.clips[1])],
    ['retime the animation', s => retime(s.clip,24,48), s => {
      assert.equal(s.tracks[0].keys.at(-1).frame,48)
      const runner = player(s.board)
      runner.event('Click',s.board.layers[1].id)
      runner.step(0)
      assert.equal(runner.step(1999).clip,s.clip)
      assert.equal(runner.step(1).clip,s.board.clips[0])
    }],
  ]
  for (const [name,change,verify] of commands) {
    test('when I ' + name + ', undo and redo recover the active scene and save all boards', async () => {
      const initial = scene()
      duplicate(initial)
      const s = await reopen(initial)
      s.activate(1,1)
      s.selected = s.board.layers[2].id
      s.frame = 7
      const before = s.snapshot()
      const original = structuredClone(s.project.boards[0])
      edit(s,() => change(s))
      const after = s.snapshot()
      verify(s)
      assert.ok(s.dirty)
      s.undo()
      assert.deepEqual(s.snapshot(),before)
      assert.equal(s.dirty,false)
      s.undo(true)
      assert.deepEqual(s.snapshot(),after)
      verify(s)
      const saved = await reopen(s)
      assert.deepEqual(saved.project.boards[0],original)
      saved.activate(after.boardIndex,after.clipIndex)
      saved.frame = after.frame
      saved.selected = after.selected
      verify(saved)
    })
  }
})

describe('Given an editor with a pending redo', () => {
  const blocked = [
    ['remove a timeline used by a state', s => s.manage('clip','remove'), /associated state/],
    ['delete a group containing a listener', s => s.arrange('remove'), /associated transition/],
    ['remove a connected entry state', (_,m) => removeState(m,m.entry), /connected transitions/],
    ['duplicate a state name', (s,m) => addState(m,id,s.clip,' Waiting '), /name is already/],
    ['reuse a trigger name', (_,m) => connect(m,id,m.entry,m.states[1].id,manual,'','Enter'), /name is already/],
    ['connect a state to itself', (_,m) => connect(m,id,m.entry,m.entry,manual,'','Self'), /two different/],
    ['assign two actions to one click', (s,m) => connect(m,id,m.entry,m.states[1].id,'Click',s.board.layers[1].id,'Again'), /existing transition/],
    ['remove the last board', s => s.manage('board','remove'), /at least one/],
    ['rename a board to whitespace', s => s.manage('board','rename','  '), /Enter a name/],
    ['switch to a missing timeline', s => s.activate(0,3), /valid artboard/],
  ]
  for (const [name,attempt,reason] of blocked) {
    test('when I try to ' + name + ', the command is refused and redo still works', () => {
      const s = scene()
      s.selected = s.board.layers[0].id
      const before = s.snapshot()
      edit(s,() => s.manage('board','rename','Allowed'))
      const edited = s.snapshot()
      s.undo()
      assert.throws(() => attempt(s,s.board.machine),reason)
      assert.deepEqual(s.snapshot(),before)
      assert.deepEqual(s.project,JSON.parse(before.json))
      s.undo(true)
      assert.deepEqual(s.snapshot(),edited)
    })
  }
})

describe('Given artwork nested inside a locked group', () => {
  function nested(innerLocked = false) {
    const project = createProject('Protected artwork')
    const board = project.boards[0]
    const root = createLayer('group')
    const guard = createLayer('group',{ parentId:root.id, locked:true })
    const inner = createLayer('group',{ parentId:guard.id, locked:innerLocked })
    const leaf = createLayer('rect',{ parentId:inner.id })
    const peer = createLayer('ellipse',{ parentId:inner.id })
    const sibling = createLayer('star',{ parentId:root.id })
    // Native projects can list a descendant before its parent.
    board.layers.push(leaf,peer,inner,guard,root,sibling)
    setKey(board.clips[0],leaf.id,'x',0,10,'linear')
    setKey(board.clips[0],leaf.id,'x',20,90,'linear')
    const session = new Session(project)
    session.selected = leaf.id
    return { session, leaf, guard, inner, sibling }
  }

  const changes = [
    ['change a base property', s => s.adjust('width',125)],
    ['auto-key a new position', s => s.adjust('x',80), 10],
    ['remove an existing key', s => s.toggle('x')],
    ['add position keys', s => s.keyPosition(), 10],
    ['raise the layer above its peer', s => s.arrange('up')],
    ['duplicate the layer', s => s.arrange('duplicate')],
    ['delete the layer and its keys', s => s.arrange('remove')],
    ['bake a spring', s => assert.throws(() => applySpring(s,3,0.5),/unlocked layer/)],
  ]
  for (const [name,change,frame = 0] of changes) {
    test('when I try to ' + name + ', the artwork and history remain unchanged', () => {
      const { session:s } = nested()
      s.frame = frame
      const before = s.snapshot()
      change(s)
      assert.equal(s.commit(before),false)
      assert.deepEqual(s.snapshot(),before)
      assert.deepEqual(s.project,JSON.parse(before.json))
      assert.equal(s.past.length,0)
      assert.equal(s.dirty,false)
    })
  }

  test('adding a group leaves the locked selection and its animation in their original coordinates', () => {
    const { session:s } = nested()
    const original = structuredClone(s.board)
    edit(s,() => s.add('group'))
    assert.equal(s.layer.type,'group')
    assert.equal(s.layer.parentId,undefined)
    assert.deepEqual(s.board.layers.slice(0,-1),original.layers)
    assert.deepEqual(s.board.clips,original.clips)
  })

  test('an unlocked sibling remains editable after reopening and undoing a sibling edit', async () => {
    const { session, leaf, sibling } = nested()
    const s = await reopen(session)
    s.frame = 10
    s.selected = sibling.id
    edit(s,() => s.adjust('x',125))
    assert.equal(s.pose.x,125)
    s.undo()
    assert.equal(s.pose.x,sibling.x)
    s.selected = leaf.id
    const before = s.snapshot()
    s.adjust('x',75)
    assert.equal(s.commit(before),false)
    assert.equal(s.pose.x,50)
    s.undo(true)
    assert.equal(s.selected,sibling.id)
    assert.equal(s.pose.x,125)
  })

  test('unlocking an ancestor allows edits until undo restores the lock', () => {
    const { session:s, guard } = nested()
    edit(s,() => { guard.locked = false })
    edit(s,() => s.adjust('x',23))
    assert.equal(s.pose.x,23)
    s.undo()
    s.undo()
    const before = s.snapshot()
    s.adjust('x',42)
    assert.equal(s.commit(before),false)
    assert.equal(s.pose.x,10)
    s.undo(true)
    s.undo(true)
    assert.equal(s.pose.x,23)
  })

  test('when two groups are locked, unlocking the outer group leaves the inner lock intact', async () => {
    const { session, guard, inner, leaf } = nested(true)
    edit(session,() => { guard.locked = false })
    const s = await reopen(session)
    s.selected = leaf.id
    const before = s.snapshot()
    s.adjust('x',75)
    assert.equal(s.commit(before),false)
    assert.equal(s.pose.x,10)
    const group = s.board.layers.find(layer => layer.id === inner.id)
    assert.equal(group.locked,true)
    edit(s,() => { group.locked = false })
    edit(s,() => s.adjust('x',75))
    assert.equal(s.pose.x,75)
  })
})

describe('Given an inactive board with a damaged reference', () => {
  const cases = [
    ['the button points to a parent on another board', (b,a) => { b.layers[1].parentId = a.layers[0].id }, /parent layer/],
    ['a group owns itself', b => { b.layers[0].parentId = b.layers[0].id }, /Circular parent/],
    ['a state opens a foreign clip', (b,a) => { b.machine.states[1].clipId = a.clips[1].id }, /state machine/],
    ['a listener targets the original button', (b,a) => { b.machine.listeners[0].layerId = a.layers[1].id }, /state machine/],
    ['a track animates the original door', (b,a) => { b.clips[1].tracks[0].layerId = a.layers[2].id }, /missing layer/],
    ['a listener references a deleted trigger', b => { b.machine.inputs = [] }, /state machine/],
    ['an edge references a deleted state', b => { b.machine.states.pop() }, /state machine/],
    ['a timeline has conflicting keys', b => { b.clips[1].tracks[0].keys[1].frame = 0 }, /duplicate keyframe/],
    ['a track ends beyond its timeline', b => { b.clips[1].duration = 1 }, /keyframe/],
    ['a state attempts an unsupported blend', b => { b.machine.transitions[0].duration = 80 }, /state machine/],
    ['a board reuses the original identity', (b,a) => { b.id = a.id }, /duplicate identifier/],
    ['a clip reuses its sibling identity', b => { b.clips[1].id = b.clips[0].id }, /duplicate identifier/],
    ['a layer reuses its sibling identity', b => { b.layers[1].id = b.layers[0].id }, /duplicate identifier/],
  ]
  for (const [name,damage,reason] of cases) {
    test('when ' + name + ', neither import nor commit accepts the broken project', async () => {
      const s = scene()
      duplicate(s)
      s.activate(0)
      const before = s.snapshot()
      const [first,second] = s.project.boards
      damage(second,first)
      await assert.rejects(decodeProject(new TextEncoder().encode(JSON.stringify(s.project))),reason)
      assert.throws(() => s.commit(before),reason)
      // The editor restores the pre-command snapshot when validation fails.
      s.restore(before)
      assert.deepEqual(s.snapshot(),before)
      const recovered = await reopen(s)
      recovered.activate(1)
      const runner = player(recovered.board)
      runner.event('Click',recovered.board.layers[1].id)
      assert.equal(runner.step(0).clip,recovered.board.clips[1])
      s.undo()
      assert.equal(s.project.boards.length,1)
    })
  }
})
