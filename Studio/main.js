import { createProject, decodeProject, parseProject, limits, retime } from './model.js'
import { exportPNG, exportSVG } from './render.js'
import { example } from './example.js'
import { Session } from './session.js'
import { decorate, icon } from './icons.js'
import { properties, updateValues } from './properties.js'
import { timeline } from './timeline.js'
import { stage } from './stage.js'

const $ = id => document.getElementById(id)
const all = selector => document.querySelectorAll(selector)
decorate(document)
let noticeTimer
function notice(message) {
  clearTimeout(noticeTimer)
  $('message').textContent = message
  noticeTimer = setTimeout(() => { $('message').textContent = '' }, 5200)
}

const draft = 'hive.studio.draft.v1'
let previousDraft = null
let state
try {
  previousDraft = localStorage.getItem(draft)
  if (previousDraft) {
    state = new Session(parseProject(previousDraft))
    state.baseline = null
  }
} catch {
  notice('The local draft could not be loaded. You can still open and save project files.')
}
state ??= new Session(example())

const app = {
  get state() { return state },
  stop: () => time.stop(), finish, edit, select, seek, paint, notice, closeDrawers,
}
const canvas = stage(app)
const time = timeline(app)
function status(message, error = false) {
  const label = $('draft-status')
  label.textContent = message
  label.classList.toggle('error',error)
  document.body.dataset.dirty = String(state.dirty)
}
function keepDraft() {
  try {
    if (localStorage.getItem(draft) !== previousDraft) throw Error('Another tab changed the local draft. Save a .hive copy here.')
    localStorage.setItem(draft,state.json)
    previousDraft = state.json
    status('Local draft')
  } catch (error) {
    if (!$('draft-status').classList.contains('error')) notice(error.name === 'Error' ? error.message : 'Local storage unavailable or full. Save a .hive copy to keep your edits.')
    status('Save a copy', true)
  }
}

function paint(playing = false) {
  canvas.paint(playing)
  time.tick()
  if (!playing) updateValues($('properties'),state)
}
function inspect() {
  properties($('properties'),state,edit,settings,togglePose)
  const layer = state.layer, layers = state.board.layers
  for (const button of all('[data-act]')) {
    button.disabled = !layer || layer.locked ||
      (button.dataset.act === 'down' && layer === layers[0]) ||
      (button.dataset.act === 'up' && layer === layers.at(-1))
  }
  $('add-key').disabled = !layer || layer.locked
}
function select(layerId) {
  time.stop()
  time.deselect()
  state.selected = layerId
  for (const row of all('.row,.track')) {
    const chosen = row.dataset.layer === layerId
    row.classList.toggle('chosen',chosen)
    row.firstElementChild.ariaPressed = String(chosen)
  }
  $('board').classList.toggle('picked', !layerId)
  $('properties').scrollTop = 0
  inspect()
  paint()
}
function seek(frame) {
  time.stop()
  time.deselect()
  if (Number.isFinite(frame)) state.frame = Math.max(0,Math.min(state.clip.duration,Math.round(frame)))
  paint()
}
function rebuildLayers() {
  const { layers } = state.board
  const panel = $('layers'), fragment = document.createDocumentFragment()
  if (!layers.length) panel.innerHTML = '<p>Add a shape or text from the toolbar to get started.</p>'
  else {
    for (const layer of [...layers].reverse()) {
      const row = document.createElement('div')
      row.dataset.layer = layer.id
      row.className = 'row' + (layer.hidden ? ' off' : '')
      const name = layer.name || 'Layer'
      row.innerHTML = `<button>${icon(layer.type)}<span></span></button>
        <button class="${layer.locked?'':'unlocked'}">${icon(layer.locked?'lock':'unlock')}</button>
        <button>${icon(layer.hidden?'hidden':'eye')}</button>`
      const [choose, lock, eye] = row.children
      choose.lastElementChild.textContent = name
      choose.title = name
      choose.onclick = () => { select(layer.id); closeDrawers() }
      lock.ariaLabel = lock.title = (layer.locked ? 'Unlock ' : 'Lock ') + name
      eye.ariaLabel = eye.title = (layer.hidden ? 'Show ' : 'Hide ') + name
      lock.onclick = () => edit(() => { layer.locked = !layer.locked })
      eye.onclick = () => edit(() => { layer.hidden = !layer.hidden })
      fragment.append(row)
    }
    panel.replaceChildren(fragment)
  }
  $('board').innerHTML = icon('board') + '<span></span>'
  $('board').lastElementChild.textContent = state.board.name
  $('board').ariaLabel = 'Select artboard ' + state.board.name
  $('board').onclick = () => { select(null); closeDrawers() }
}

function refresh(reset = false) {
  const { board, project } = state
  document.title = project.name + ' · Hive Studio'
  $('project-name').value = project.name
  $('art-name').textContent = board.name
  $('resolution').textContent = board.width + ' × ' + board.height
  $('undo').disabled = !state.past.length
  $('redo').disabled = !state.future.length
  document.body.dataset.dirty = String(state.dirty)
  const scroll = ['layers','properties','rows'].map(id => [id, reset ? 0 : $(id).scrollTop])
  rebuildLayers()
  time.draw()
  select(state.selected)
  canvas.layout(reset)
  for (const [id,top] of scroll) $(id).scrollTop = top
}

function finish(before, cancel = false) {
  try {
    if (cancel) state.restore(before)
    else if (state.commit(before)) keepDraft()
  } catch (error) {
    state.restore(before)
    notice(error.message)
  }
  refresh()
}

function edit(change) {
  if (canvas.busy) return
  time.stop()
  const snapshot = state.snapshot()
  const focus = document.activeElement
  const field = focus?.closest('#properties') ? focus.id || focus.dataset.prop || focus.dataset.key : null
  try { change() }
  catch (error) {
    notice(error.message)
    return finish(snapshot,true)
  }
  finish(snapshot)
  if (field) {
    const target = focus.id ? $(focus.id) : $('properties').querySelector(
      focus.dataset.prop ? `[data-prop="${field}"]` : `[data-key="${field}"]`)
    if (target && !target.disabled) target.focus({ preventScroll:true })
  }
}

function backward(redo) {
  if (canvas.busy || !(redo ? state.future : state.past).length) return
  time.stop()
  state.undo(redo)
  keepDraft()
  refresh()
}
$('undo').onclick = () => backward(false)
$('redo').onclick = () => backward(true)
$('project-name').onchange = e => edit(() => { state.project.name = e.target.value.trim() || 'Untitled' })
function togglePose() {
  edit(() => {
    if (!state.layer || state.layer.locked) return
    if (!state.keys.length) return state.keyPosition()
    for (const track of state.tracks) if (track.keys.some(k => k.frame === state.frame)) state.toggle(track.prop)
  })
}
function arrange(action) {
  edit(() => state.arrange(action))
}
for (const button of all('[data-act]')) button.onclick = () => arrange(button.dataset.act)
function add(type) {
  closeDrawers()
  canvas.tool('select')
  edit(() => state.add(type))
  $('rows').scrollTop = $('layers').scrollTop = $('properties').scrollTop = 0
  if (type === 'text') {
    if (matchMedia('(max-width:820px)').matches) openPanel('inspector')
    $('properties').querySelector('textarea')?.select()
  }
}
for (const button of all('[data-add]')) {
  const other = document.createElement('button')
  other.innerHTML = icon(button.dataset.add)
  other.append(button.ariaLabel.replace('Add ','').split(' (')[0])
  button.onclick = other.onclick = () => add(button.dataset.add)
  $('shape-menu').append(other)
}

const drawers = { 'inspector':'show-properties', 'layers-panel':'show-layers' }
function closeDrawers() {
  let closed = false
  for (const [id,trigger] of Object.entries(drawers)) {
    if ($(id).classList.contains('visible')) closed = true
    $(id).classList.remove('visible')
    $(trigger).ariaExpanded = 'false'
  }
  return closed
}
function openPanel(id) {
  const open = !$(id).classList.contains('visible')
  closeDrawers()
  if (open) {
    $(id).classList.add('visible')
    $(drawers[id]).ariaExpanded = 'true'
  }
}
for (const [id,trigger] of Object.entries(drawers)) $(trigger).onclick = () => openPanel(id)
matchMedia('(max-width:820px)').onchange = closeDrawers

const menus = ['file','export','add-layer']
function closeMenus(focus = false) {
  for (const id of menus) {
    const trigger = $(id), menu = $(trigger.getAttribute('aria-controls'))
    if (focus && !menu.hidden) trigger.focus()
    trigger.ariaExpanded = 'false'
    menu.hidden = true
  }
}
for (const id of menus) {
  const button = $(id), menu = $(button.getAttribute('aria-controls'))
  button.onclick = () => {
    const open = menu.hidden
    closeMenus()
    if (open) {
      time.stop()
      menu.hidden = false
      button.ariaExpanded = 'true'
    }
  }
}
document.addEventListener('click',e => {
  if (!menus.includes(e.target.closest('button')?.id)) closeMenus()
})
for (const b of all('[data-close]')) b.onclick = () => b.closest('dialog').close()
function showDialog(dialog, trigger) {
  // Menu items are hidden again before the dialog closes. Return focus to
  // their visible trigger, including in WebKit keyboard navigation.
  const origin = trigger?.closest('#file-menu') ? $('file') : trigger
  dialog.onclose = () => {
    if (!document.querySelector('dialog[open]')) origin?.focus({ preventScroll:true })
  }
  dialog.showModal()
}
for (const b of all('[data-help]')) b.onclick = () => { time.stop(); showDialog($('guide'),b) }
function replaceWith(project) {
  const load = () => {
    time.stop()
    closeDrawers()
    canvas.tool('select')
    state = new Session(project)
    keepDraft()
    refresh(true)
  }
  if (!state.dirty) return load()
  $('replace').onclick = () => { $('confirm').close(); load() }
  $('confirm').showModal()
}
const form = $('settings').querySelector('form')
function settings(isNew) {
  time.stop()
  const { board,clip } = isNew ? new Session(createProject()) : state
  $('settings-title').textContent = isNew ? 'New project' : 'Project settings'
  form.querySelector('[type=submit]').textContent = isNew ? 'Create project' : 'Apply'
  const fields = form.elements
  fields.namedItem('name').value = isNew ? 'Untitled' : state.project.name
  for (const prop of ['width','height','fps','duration']) fields[prop].value = board[prop] ?? clip[prop]
  form.oninput = () => {
    const seconds = Number(fields.duration.value)/Number(fields.fps.value)
    $('timing').textContent = Number.isFinite(seconds) ? seconds.toFixed(2) + ' seconds' +
      (isNew ? '' : ' · Changing duration rescales the keyframes.') : ''
  }
  form.oninput()
  form.onsubmit = e => {
    e.preventDefault()
    const name = fields.namedItem('name').value.trim() || 'Untitled'
    const [w,h,fps,frames] = ['width','height','fps','duration'].map(k => Number(fields[k].value))
    $('settings').close()
    if (isNew) replaceWith(createProject(name,w,h,fps,frames))
    else edit(() => {
      state.project.name = name
      board.width = w
      board.height = h
      state.frame = Math.round(state.frame*frames/clip.duration)
      retime(clip,fps,frames)
    })
  }
  showDialog($('settings'),document.activeElement)
  fields.namedItem('name').select()
}
for (const b of all('[data-settings]')) b.onclick = () => settings(false)
$('new').onclick = () => settings(true)
$('sample').onclick = () => replaceWith(example())
$('open').onclick = () => $('upload').click()
let opening = 0
async function openFile(file) {
  if (!file) return
  const current = ++opening
  time.stop()
  try {
    if (file.size > limits.fileBytes) throw Error('Studio opens .hive and .hivepack projects up to 8 MiB.')
    const project = await decodeProject(new Uint8Array(await file.arrayBuffer()))
    if (current === opening) replaceWith(project)
  } catch (error) { notice(error.message) }
}
$('upload').onchange = e => { openFile(e.target.files[0]); e.target.value = '' }
document.ondragover = e => e.preventDefault()
document.ondrop = e => {
  e.preventDefault()
  if (!document.querySelector('dialog[open]')) openFile(e.dataTransfer.files[0])
}

function download(blob,filename) {
  const link = document.createElement('a')
  link.href = URL.createObjectURL(blob)
  link.download = filename.replace(/[\\/:*?"<>|\u0000-\u001f]/g,'_')
  document.body.append(link)
  link.click()
  link.remove()
  setTimeout(() => URL.revokeObjectURL(link.href),60000)
}
function save() {
  time.stop()
  download(new Blob([state.json],{type:'application/octet-stream'}),state.project.name + '.hive')
  state.baseline = state.json
  document.body.dataset.dirty = 'false'
  notice('Project download requested. Keep the .hive file to edit again.')
}
$('save').onclick = $('save-as').onclick = save
window.addEventListener('hive-save-cancelled', () => {
  state.baseline = null
  document.body.dataset.dirty = 'true'
  notice('Project save cancelled or unavailable. Your edits are still here.')
})
for (const format of ['svg','png']) $(format).onclick = async () => {
  time.stop()
  const { board,clip,frame,project } = state
  try {
    const blob = await (format === 'svg' ? exportSVG(board,clip) : exportPNG(board,clip,frame))
    const suffix = format === 'png' ? '-' + frame : ''
    download(blob,project.name + suffix + '.' + format)
  } catch (error) { notice(error.message) }
}

document.addEventListener('keydown',e => {
  if (document.querySelector('dialog[open]') || e.isComposing) return
  if (e.key === 'Escape') {
    if (canvas.busy) return canvas.cancel()
    if (document.querySelector('.menu:not([hidden])')) return closeMenus(true)
    if (closeDrawers()) return
    canvas.tool('select')
    select(null)
    return
  }
  if (canvas.busy) return
  const key = e.key.toLowerCase(), command = e.ctrlKey || e.metaKey
  if (e.target.matches('input:not([type=range]),select,textarea')) {
    if (key === 'enter' && e.target.matches('input')) e.target.blur()
    if (!(command && key === 's')) return
    e.target.blur()
  }
  if (e.altKey) return
  if (command) {
    const actions = { z:() => backward(e.shiftKey), y:() => backward(true), d:() => arrange('duplicate'),
      o:() => $('open').click(), s:save }
    if (Object.hasOwn(actions,key)) { e.preventDefault(); actions[key]() }
    return
  }
  if (key === ' ' && !e.target.closest('button:focus-visible')) {
    e.preventDefault()
    if (!e.repeat) time.play()
    return
  }
  if (e.target.matches('input[type=range]')) return
  if (key === 'delete' || key === 'backspace') {
    e.preventDefault()
    if (time.selectedKey) togglePose()
    else arrange('remove')
    return
  }
  if (key.startsWith('arrow') && state.layer && !state.layer.locked) {
    e.preventDefault()
    const prop = key === 'arrowleft' || key === 'arrowright' ? 'x' : 'y'
    const direction = key === 'arrowleft' || key === 'arrowup' ? -1 : 1
    edit(() => state.adjust(prop, state.pose[prop]+direction*(e.shiftKey ? 10 : 1)))
    return
  }
  if (e.repeat) return
  const shortcuts = { v:'select', h:'pan', r:'add-rect', k:'add-key', 0:'fit' }
  if (Object.hasOwn(shortcuts,key)) $(shortcuts[key]).click()
  else if (key === 'o') add('ellipse')
  else if (key === 't') add('text')
  else if (key === 'p') document.querySelector('[data-tool=pen]').click()
  else if (key === '?') showDialog($('guide'),document.activeElement)
})
refresh(true)
status(previousDraft ? 'Local draft' : 'Example')
document.body.dataset.ready = 'true'
