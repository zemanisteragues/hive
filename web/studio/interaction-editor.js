import { id } from './model.js'
import { render } from './render.js'
import { events, manual, automatic, addState, connect, describe, removeState, removeTransition, player } from './machine.js'

const $ = name => document.getElementById(name)
function options(select, items, fallback = 0) {
  const previous = select.value
  select.replaceChildren(...items.map(item => new Option(item.name || 'Untitled',item.id)))
  if (items.some(i => i.id === previous)) select.value = previous
  else if (items.length) select.selectedIndex = Math.min(fallback,items.length-1)
}

export function interactionEditor(app, showDialog, busy) {
  const panel = $('interactions'), svg = $('machine-scene'), play = $('machine-play')
  const event = $('edge-event'), target = $('edge-target'), clip = $('state-clip')
  const from = $('edge-from'), to = $('edge-to'), entry = $('state-entry')
  const message = $('interaction-message'), current = $('current-state')
  let runner, animation = null, time, states
  function pause() {
    if (animation !== null) cancelAnimationFrame(animation)
    animation = null
    play.textContent = 'Play preview'
  }
  function draw(dt = 0) {
    const board = app.state.board, pose = runner.step(dt)
    render(svg,board,pose?.clip || app.state.clip,pose?.frame || 0,false)
    const label = states.get(pose?.current) ?? ''
    if (current.textContent !== label) current.textContent = label
  }
  function reset() {
    pause()
    states = new Map(app.state.board.machine.states.map(s => [s.id,s.name]))
    runner = player(app.state.board)
    draw()
  }
  function tick(stamp) {
    draw(stamp-time)
    time = stamp
    animation = requestAnimationFrame(tick)
  }
  play.onclick = () => {
    if (animation !== null) return pause()
    time = performance.now()
    play.textContent = 'Pause preview'
    animation = requestAnimationFrame(tick)
  }
  $('machine-reset').onclick = reset
  panel.addEventListener('close',pause)
  document.addEventListener('visibilitychange',() => { if (document.hidden) pause() })

  function send(kind, layer) {
    runner.event(kind,layer)
    if (animation === null) draw()
  }
  for (const [name, kind] of [['click','Click'],['pointerdown','Pointer down'],['pointerup','Pointer up']]) {
    svg.addEventListener(name,e => send(kind,e.target.closest('[data-layer]')?.dataset.layer))
  }
  for (const [name,kind] of [['pointerenter','Pointer enter'],['pointerleave','Pointer leave']]) {
    svg.addEventListener(name,e => {
      const id = e.target.dataset.boundary ?? e.target.dataset.layer
      if (id && e.target.parentNode.dataset?.boundary === id) return
      if (e.target === svg || id) send(kind,id)
    },true)
  }

  function change(edit) {
    const before = app.state.json
    app.edit(() => edit(app.state.board.machine))
    update()
    message.textContent = before === app.state.json ? $('message').textContent || 'Could not make that change.' : ''
  }
  function row(container, title, onRemove) {
    const item = document.createElement('div'), label = document.createElement('span')
    label.textContent = title
    const remove = document.createElement('button')
    remove.textContent = 'Remove'
    remove.ariaLabel = 'Remove ' + title
    remove.onclick = () => { change(onRemove); $('state-name').focus({preventScroll:true}) }
    item.append(label,remove)
    container.append(item)
  }
  options(event,[...events,manual,automatic].map(name => ({id:name,name})))
  event.onchange = () => {
    $('target-control').hidden = !events.includes(event.value)
    $('trigger-control').hidden = event.value === automatic
  }
  function update() {
    const board = app.state.board, m = board.machine
    const stateName = id => m.states.find(s => s.id === id).name
    options(clip,board.clips)
    options(target,[{id:'',name:'Artboard'},...board.layers])
    options(entry,m.states)
    entry.value = m.entry
    options(from,m.states)
    options(to,m.states,1)
    if (from.value === to.value && m.states.length > 1) to.selectedIndex = from.selectedIndex === 0 ? 1 : 0
    event.onchange()
    $('entry-control').hidden = !m.states.length
    $('edge-form').hidden = m.states.length < 2
    play.disabled = $('machine-reset').disabled = !m.states.length
    $('machine-hint').textContent = !m.states.length ? 'Add a state to start.' : m.states.length < 2 ?
      'Add a second state to connect timelines.' : 'Use the preview or fire a trigger below. Play to test timeline endings.'
    for (const name of ['state-list','edge-list','trigger-list']) $(name).replaceChildren()
    for (const s of m.states) {
      const name = board.clips.find(c => c.id === s.clipId).name
      row($('state-list'),s.name + ' · ' + name,data => removeState(data,s.id))
    }
    for (const edge of m.transitions) {
      const rule = describe(m,edge)
      const layer = board.layers.find(l => l.id === rule.layerId)
      const source = events.includes(rule.event) ? ' · ' + (layer?.name ?? 'Artboard') : ''
      const trigger = rule.input ? ' · ' + rule.input.name : ''
      const label = stateName(edge.from) + ' → ' + stateName(edge.to) + ' · ' + rule.event + source + trigger
      row($('edge-list'),label,data => removeTransition(data,edge.id))
    }
    for (const input of m.inputs) {
      const button = document.createElement('button')
      button.textContent = 'Fire ' + input.name
      button.onclick = () => { runner.trigger(input.id); if (animation === null) draw() }
      $('trigger-list').append(button)
    }
    reset()
  }

  $('state-form').onsubmit = e => {
    e.preventDefault()
    change(m => addState(m,id,app.state.board.clips[clip.selectedIndex],$('state-name').value))
    if (!message.textContent) {
      $('state-name').value = ''
      clip.selectedIndex = (clip.selectedIndex+1) % clip.options.length
    }
  }
  entry.onchange = () => change(m => { m.entry = entry.value })
  $('edge-form').onsubmit = e => {
    e.preventDefault()
    change(m => connect(m,id,from.value,to.value,event.value,target.value,$('edge-trigger').value))
    if (!message.textContent) {
      $('edge-trigger').value = ''
      const previous = from.value
      from.value = to.value
      to.value = previous
    }
  }
  $('state-editor').onclick = e => {
    if (busy()) return
    app.stop()
    message.textContent = ''
    update()
    clip.selectedIndex = app.state.clipIndex
    showDialog(panel,e.currentTarget)
    $('state-name').focus()
  }
}
