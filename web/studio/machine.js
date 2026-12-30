// Supported subset of Sources/Hive/MachineRuntime.swift. A trigger lasts one
// step, transitions are ordered and at most one transition can fire per tick.
export const events = ['Click','Pointer down','Pointer up','Pointer enter','Pointer leave']
export const automatic = 'Timeline end'
export const manual = 'Trigger'

export function validateMachine(m, clips, layers, {checkFields, checkId, validText, coordinate}) {
  const fail = () => { throw Error('Invalid or advanced state machine. Open the original in Hive for Mac.') }
  const lists = ['states','inputs','transitions','listeners']
  checkFields(m, ['entry','bindings',...lists], 'state machine')
  if (m.bindings != null && (!Array.isArray(m.bindings) || m.bindings.length)) fail()
  for (const key of lists) if (!Array.isArray(m[key]) || m[key].length > 512) fail()
  const states = new Set(), inputs = new Set(), edges = new Set(), listeners = new Set(), linked = new Set()
  for (const s of m.states) {
    checkFields(s, ['id','name','clipId','x','y'], 'state')
    checkId(s.id,states)
    if (!validText(s.name) || !clips.has(s.clipId) || !coordinate(s.x) || !coordinate(s.y)) fail()
  }
  if (states.size ? !states.has(m.entry) : m.entry !== '') fail()
  for (const input of m.inputs) {
    checkFields(input, ['id','name','type','initial'], 'machine input')
    checkId(input.id,inputs)
    if (!validText(input.name) || input.type !== manual || input.initial !== 0) fail()
  }
  for (const listener of m.listeners) {
    checkFields(listener, ['id','event','inputId','layerId','value','toggle'], 'listener')
    checkId(listener.id,listeners)
    if (!events.includes(listener.event) || !inputs.has(listener.inputId) ||
        (listener.layerId != null && !layers.has(listener.layerId)) ||
        listener.value !== 1 || listener.toggle !== false || linked.has(listener.inputId)) fail()
    linked.add(listener.inputId)
  }
  const used = new Set()
  for (const edge of m.transitions) {
    checkFields(edge, ['id','from','to','conditions','duration','exit'], 'transition')
    checkId(edge.id,edges)
    if (!states.has(edge.from) || !states.has(edge.to) || edge.duration !== 0 ||
        !Array.isArray(edge.conditions) || edge.conditions.length > 1) fail()
    if (!edge.conditions.length) {
      if (edge.exit !== 1) fail()
      continue
    }
    const [condition] = edge.conditions
    checkFields(condition,['id','inputId','comparison','value'],'transition condition')
    checkId(condition.id)
    if (condition.comparison !== '=' || condition.value !== 1 || !inputs.has(condition.inputId) || edge.exit !== 0) fail()
    used.add(condition.inputId)
  }
  if (used.size !== inputs.size) fail()
}

function uniqueName(items, entered, fallback) {
  const names = new Set(items.map(item => item.name))
  if (entered.trim()) {
    if (names.has(entered.trim())) throw Error('This name is already in use.')
    return entered.trim()
  }
  const base = Array.from(fallback).slice(0,120).join('')
  let name = base
  for (let i = 2; names.has(name); i++) name = base + ' ' + i
  return name
}

export function addState(m, id, clip, title) {
  const name = uniqueName(m.states,title,clip.name || 'State')
  const s = {id:id(),name,clipId:clip.id,x:(m.states.length%4)*296,y:Math.floor(m.states.length/4)*148}
  m.states.push(s)
  if (!m.entry) m.entry = s.id
  return s.id
}

export function describe(m, edge) {
  const inputId = edge.conditions[0]?.inputId
  const listener = m.listeners.find(l => l.inputId === inputId)
  const input = m.inputs.find(i => i.id === inputId)
  return {event:listener?.event ?? (input ? manual : automatic), layerId:listener?.layerId ?? '', input}
}

export function connect(m, id, from, to, event, layerId, name) {
  if (from === to) throw Error('Choose two different states.')
  if (event === automatic || event === manual) layerId = ''
  if (event !== manual && m.transitions.some(edge => {
    const rule = describe(m,edge)
    return edge.from === from && rule.event === event && rule.layerId === layerId
  })) throw Error('Remove the existing transition for this event first.')
  const conditions = []
  if (event !== automatic) {
    const inputId = id()
    m.inputs.push({id:inputId,name:uniqueName(m.inputs,name,'Trigger'),type:manual,initial:0})
    conditions.push({id:id(),inputId,comparison:'=',value:1})
    if (event !== manual) {
      const listener = {id:id(),event,inputId,value:1,toggle:false}
      if (layerId) listener.layerId = layerId
      m.listeners.push(listener)
    }
  }
  m.transitions.push({id:id(),from,to,conditions,exit:event === automatic ? 1 : 0,duration:0})
}

export function removeTransition(m, edgeId) {
  m.transitions = m.transitions.filter(edge => edge.id !== edgeId)
  const used = new Set(m.transitions.flatMap(edge => edge.conditions.map(c => c.inputId)))
  m.inputs = m.inputs.filter(input => used.has(input.id))
  m.listeners = m.listeners.filter(l => used.has(l.inputId))
}

export function removeState(m, stateId) {
  if (m.transitions.some(t => t.from === stateId || t.to === stateId)) throw Error('Remove connected transitions first.')
  m.states = m.states.filter(s => s.id !== stateId)
  if (m.entry === stateId) m.entry = m.states[0]?.id ?? ''
}

export function player(board) {
  const m = board.machine, inputs = new Set()
  let current = m.entry, elapsed = 0
  const parents = new Map(board.layers.map(layer => [layer.id,layer.parentId]))
  function event(kind, layerId) {
    // Match sendMachineEvent in MachineRuntime.swift. Click/down/up also
    // reach ancestors. Enter and leave originate at each crossed boundary.
    const boundary = kind === 'Pointer enter' || kind === 'Pointer leave'
    const targets = new Set()
    let next = layerId
    while (next != null && !targets.has(next)) {
      targets.add(next)
      next = boundary ? null : parents.get(next)
    }
    for (const l of m.listeners) {
      if (l.event !== kind) continue
      if (l.layerId != null ? !targets.has(l.layerId) : layerId && boundary) continue
      inputs.add(l.inputId)
    }
  }
  const clips = new Map(board.clips.map(c => [c.id,c]))
  const states = new Map(m.states.map(s => [s.id,clips.get(s.clipId)]))
  const clip = () => states.get(current)
  function step(deltaMs) {
    const source = clip()
    if (!source) return null
    elapsed += Number.isFinite(deltaMs) ? Math.max(0,deltaMs) : 0
    const cycles = elapsed * source.fps / (1000 * source.duration)
    const edge = m.transitions.find(t => t.from === current && cycles + 1e-9 >= t.exit &&
      t.conditions.every(condition => inputs.has(condition.inputId)))
    inputs.clear()
    if (edge) { current = edge.to; elapsed = 0 }
    const target = edge ? clip() : source
    const time = elapsed * target.fps / 1000, end = target.duration
    const frame = target.loop === 'once' ? Math.min(time,end) : target.loop === 'pingpong'
      ? end - Math.abs(end - time % (2*end)) : time % end
    return {current,clip:target,frame}
  }
  return {event,step,trigger:inputId => inputs.add(inputId)}
}
