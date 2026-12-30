import { sampleLayers } from './model.js'
import { Rig, bindBone, newMesh, setWeight, supportsMesh } from './rig.js'

// The geometry inspector is regenerated after each committed command. Vertex
// selection and the current bone are temporary UI state, never project fields.
export function rigControls(root, state, edit, paint) {
  const { layer, board } = state
  const rig = new Rig(board.layers), subtree = rig.subtree(layer.id)
  const locked = rig.locked.has(layer.id)
  const block = document.createElement('div')
  block.className = 'block rig-controls'
  root.append(block)
  function add(tag, text, parent = block) {
    const el = document.createElement(tag)
    if (text) el.textContent = text
    parent.append(el)
    return el
  }
  function field(key, text, tag, parent) {
    const label = add('label', text, parent)
    const input = add(tag, '', label)
    input.id = 'rig-' + key
    input.disabled = locked
    return input
  }
  function number(key, text, value, min, max, parent, step = 'any') {
    const element = field(key,text,'input',parent)
    Object.assign(element, { type:'number', value, min, max, step, required:true })
    return element
  }
  function pair() {
    const group = add('div')
    group.className = 'pair'
    return group
  }
  function action(key, label, change, parent) {
    const button = add('button', label, parent)
    button.id = 'rig-' + key
    button.className = 'wide'
    button.disabled = locked
    button.onclick = () => edit(change)
    return button
  }
  function option(select, l) { select.add(new Option(l.name || l.type, l.id)) }

  add('h3', 'Hierarchy')
  const parent = field('parent', 'Parent', 'select')
  parent.add(new Option('Artboard', ''))
  for (const candidate of rig.ordered) if (!subtree.has(candidate.id)) option(parent, candidate)
  parent.value = layer.parentId ?? ''
  parent.onchange = () => edit(() => {
    if (parent.value) layer.parentId = parent.value
    else delete layer.parentId
  })
  add('p', 'Position and keyframes use the parent’s coordinates.')
  const blend = field('blend', 'Blend mode', 'select')
  for (const mode of ['Normal','Multiply','Screen','Overlay','Add']) blend.add(new Option(mode, mode))
  blend.value = layer.blend
  blend.onchange = () => edit(() => { layer.blend = blend.value })
  const clip = field('clip', 'Clip to layer bounds', 'input')
  clip.type = 'checkbox'
  clip.checked = layer.clip
  clip.onchange = () => edit(() => { layer.clip = clip.checked })
  if (!supportsMesh(layer)) return
  add('hr')
  add('h3', 'Deformation')
  if (!layer.mesh) {
    const size = pair()
    const cols = number('columns', 'Columns', 2, 1, 8, size, 1)
    const rows = number('rows', 'Rows', 2, 1, 8, size, 1)
    action('mesh', 'Add mesh', () => {
      layer.mesh = newMesh(cols.valueAsNumber,rows.valueAsNumber)
      state.meshPoint = 0
    })
    return
  }

  const { mesh } = layer
  if (!mesh.offsets[state.meshPoint]) state.meshPoint = 0
  const vertex = field('vertex','Point','select')
  mesh.offsets.forEach((p,i) => {
    const stride = mesh.columns+1
    vertex.add(new Option('Row ' + (1+Math.floor(i/stride)) + ' · Column ' + (1+i%stride), String(i)))
  })
  vertex.value = String(state.meshPoint)
  const coordinates = pair()
  const offsets = ['X','Y'].map((axis, i) => {
    const input = number('offset-' + axis, 'Δ' + axis + ' (%)', 0, -1e11, 1e11, coordinates)
    input.onchange = () => edit(() => {
      if (!input.checkValidity()) throw Error('Enter a valid offset.')
      mesh.offsets[state.meshPoint][i] = input.valueAsNumber / 100
    })
    return input
  })
  function refreshPoint() {
    for (const [i,input] of offsets.entries()) input.value = Math.round(mesh.offsets[state.meshPoint][i]*1e6) / 1e4
  }
  refreshPoint()
  add('p', 'Drag a green point or adjust its offset as a percentage of the artwork size.')
  const bones = board.layers.filter(l => l.type === 'bone')
  let refreshBinding = () => {}
  if (bones.length) {
    const bone = field('bone', 'Bone', 'select')
    for (const item of bones) option(bone,item)
    if (bones.some(l => l.id === state.activeBone)) bone.value = state.activeBone
    else if (mesh.bindings.length) bone.value = mesh.bindings[0].bone
    const actions = pair()
    const bind = action('bind', 'Bind', () => {
      const scene = new Rig(sampleLayers(board.layers,state.clip,state.frame))
      bindBone(scene,layer,bone.value)
    },actions)
    const remove = action('unbind', 'Unbind', () => {
      mesh.bindings = mesh.bindings.filter(b => b.bone !== bone.value)
    },actions)
    const weight = number('weight','Point weight (%)',0,0,100)
    weight.onchange = () => edit(() => setWeight(mesh,bone.value,state.meshPoint,weight.valueAsNumber / 100))
    refreshBinding = () => {
      const link = mesh.bindings.find(b => b.bone === bone.value)
      bind.textContent = link ? 'Rebind' : 'Bind'
      remove.disabled = weight.disabled = locked || !link
      weight.value = link ? Math.round(link.weights[state.meshPoint] * 1e6) / 1e4 : 0
    }
    bone.onchange = () => { state.activeBone = bone.value; refreshBinding() }
    refreshBinding()
    add('p', 'Bind captures the current pose. Increase point weights to follow the bone.')
  } else add('p', 'Choose Layers → + → Bone to rig the mesh.')
  vertex.onchange = () => {
    state.meshPoint = Number(vertex.value)
    refreshPoint()
    refreshBinding()
    paint()
  }
  action('clear','Remove mesh', () => { delete layer.mesh })
}
