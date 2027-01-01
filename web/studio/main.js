import { Rig } from './rig.js'
import { rigControls } from './rig-controls.js'
import { createProject, decodeProject, parseProject, limits, retime, id } from './model.js'
import { checkpoint, historyList, readCheckpoint, forgetCheckpoint } from './recovery.js'
import { remember, recentList, readRecent, clearRecent } from './recent.js'
import { exportPNG, exportSVG } from './render.js'
import { example } from './example.js'
import { Session } from './session.js'
import { decorate, icon } from './icons.js'
import { properties, updateValues } from './properties.js'
import { timeline } from './timeline.js'
import { stage } from './stage.js'
import { imageLayer, checkedImages } from './images.js'
import { installMedia,resetAudio } from './media.js'
import { organizer } from './organizer.js'
import { interactionEditor } from './interaction-editor.js'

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
const native = location.origin === 'https://studio.hive.invalid'
const token = () => id().replaceAll('-','')
const metadata = document.body.dataset
metadata.documentId = token()
let pendingSave, historyError = false
// Only one Windows window restores and updates the shared startup draft.
// Every window keeps independent versions and can reopen them after a crash.
const primary = !native || !navigator.locks || await new Promise(resolve => {
  navigator.locks.request('hive-studio-startup',{ifAvailable:true},lock => {
    resolve(!!lock)
    if (lock) return new Promise(release => addEventListener('pagehide',release,{once:true}))
  }).catch(() => resolve(true))
})
function theme(next) {
  const light = next === 'light' || next === 'system' && matchMedia('(prefers-color-scheme: light)').matches
  document.documentElement.dataset.theme = light ? 'light' : 'dark'
  $('theme').textContent = 'Appearance · ' + next
  $('theme').dataset.mode = next
}
try { theme(['light','system'].includes(localStorage.getItem('hive.theme')) ? localStorage.getItem('hive.theme') : 'dark') }
catch { theme('dark') }
$('theme').onclick = () => {
  const next = { dark:'light',light:'system',system:'dark' }[$('theme').dataset.mode]
  theme(next)
  try { localStorage.setItem('hive.theme',next) } catch { /* Session preference only. */ }
}
matchMedia('(prefers-color-scheme: light)').onchange = () => {
  if ($('theme').dataset.mode === 'system') theme('system')
}
let previousDraft = null
let state
// The entry for the open project in the recent list. It is found or created
// on the first write. The built-in example joins the list once it is edited.
let recentKey = null, recentWrites = Promise.resolve(), pristineExample = false
const examples = new WeakSet()
function sample() {
  const project = example()
  examples.add(project)
  return project
}
try {
  if (primary) previousDraft = localStorage.getItem(draft)
  if (previousDraft) {
    state = new Session(await checkedImages(parseProject(previousDraft)))
    state.baseline = null
  }
} catch {
  notice('The local draft could not be loaded. You can still open and save project files.')
}
if (!state) {
  state = new Session(sample())
  pristineExample = true
}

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
function keepRecent() {
  if (pristineExample && !state.dirty) return
  pristineExample = false
  const entry = { board:state.project.boards[0].id, name:state.project.name, json:state.json }
  // Writes run in order, so the first one settles the key for the rest.
  recentWrites = recentWrites.then(async () => { recentKey = await remember({ key:recentKey, ...entry }) })
    .catch(() => { /* The draft and version history still protect the work. */ })
}
function keepDraft() {
  const current = state.json
  keepRecent()
  checkpoint(metadata.documentId,state.project.name,current).then(() => {
    if (!primary && current === state.json && state.dirty) status('Recovery copy')
  }).catch(() => {
    if (!primary && current === state.json) status('Save a copy',true)
    if (!historyError) notice('Version history unavailable. Save a .hive file to keep your work.')
    historyError = true
  })
  if (!primary) return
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
  properties($('properties'),state,edit,settings,togglePose,time.stop)
  const layer = state.layer
  if (layer) rigControls($('properties'),state,edit,paint)
  const layers = state.board.layers.filter(l => (l.parentId ?? null) === (layer?.parentId ?? null))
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
  if (state.selected !== layerId) state.meshPoint = 0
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
    const rig = new Rig(layers)
    for (const layer of [...rig.ordered].reverse()) {
      const row = document.createElement('div')
      row.dataset.layer = layer.id
      row.style.paddingLeft = (13 + 9 * Math.min(6, rig.depth.get(layer.id))) + 'px'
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
  const clipName = state.clip.name || 'Timeline ' + (state.clipIndex + 1)
  $('clip-name').textContent = clipName
  $('manage-clips').title = $('manage-clips').ariaLabel = clipName + ' · Manage timelines'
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
  refresh(before.boardId !== state.board.id)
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
  const previous = state.board.id
  state.undo(redo)
  keepDraft()
  refresh(previous !== state.board.id)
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
  if (action === 'remove' && state.layer && state.board.layers.some(l => l.parentId === state.selected) &&
      !confirm('Delete this layer and its children on all timelines? Undo restores the full group.')) return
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

for (const type of ['group','bone']) {
  const button = document.createElement('button')
  button.innerHTML = icon(type)
  button.append(type === 'group' ? 'Group selection' : 'Bone')
  button.id = 'add-' + type
  button.onclick = () => add(type)
  $('shape-menu').append(button)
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
function ago(time) {
  const minutes = Math.floor((Date.now() - time) / 60000)
  if (minutes < 1) return 'now'
  if (minutes < 60) return minutes + ' min'
  if (minutes < 1440) return Math.floor(minutes / 60) + ' h'
  if (minutes < 43200) return Math.floor(minutes / 1440) + ' d'
  return new Date(time).toLocaleDateString()
}
// Fill the list each time the menu opens. Another tab may have changed it.
async function showRecent() {
  const list = $('recent-list')
  delete list.dataset.loaded
  try {
    await recentWrites
    const recent = await recentList()
    list.replaceChildren(...recent.map(({ key, name, time }) => {
      const button = document.createElement('button'), label = document.createElement('span'), when = document.createElement('small')
      label.textContent = name
      const current = key === recentKey
      when.textContent = current ? 'open' : ago(time)
      button.append(label,when)
      button.title = name
      if (current) button.ariaCurrent = 'true'
      button.onclick = async () => {
        if (current) return
        try {
          const project = await checkedImages(parseProject(await readRecent(key)))
          replaceWith(project,false,undefined,key)
        } catch { notice('This recent project could not be read. Open its .hive file instead.') }
      }
      return button
    }))
    $('recent').hidden = !recent.length
  } catch { $('recent').hidden = true }
  list.dataset.loaded = 'true'
}
$('file').addEventListener('click',() => { if (!$('file-menu').hidden) showRecent() })
$('clear-recent').onclick = async () => {
  try {
    await recentWrites
    await clearRecent()
    // The open project returns to the list with its next edit.
    recentKey = null
  } catch { notice('The recent list could not be cleared.') }
}
organizer(app, showDialog, refresh, () => canvas.busy)
interactionEditor(app, showDialog, () => canvas.busy)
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
function replaceWith(project, recovered = false, onResult, key = null) {
  if (pendingSave || document.querySelector('dialog[open]')) {
    onResult?.('cancel')
    return notice('Finish saving or close the dialog before switching.')
  }
  const load = () => {
    time.stop()
    closeDrawers()
    canvas.tool('select')
    resetAudio()
    state = new Session(project)
    metadata.documentId = token()
    recentKey = key
    pristineExample = examples.has(project)
    if (recovered) state.baseline = null
    keepDraft()
    refresh(true)
    onResult?.('ok')
  }
  if (!state.dirty) return load()
  let accepted = false
  $('confirm').onclose = () => { if (!accepted) onResult?.('cancel') }
  $('replace').onclick = () => { accepted = true; $('confirm').close(); load() }
  $('confirm').showModal()
}
async function showVersions() {
  const list = $('versions-list'), label = $('recovery-status')
  list.replaceChildren()
  label.textContent = 'Loading versions…'
  try {
    const versions = await historyList()
    label.textContent = versions.length ? '' : 'No versions on this device yet.'
    for (const { key, name, time } of versions.reverse()) {
      const row = document.createElement('div')
      const open = document.createElement('button'), remove = document.createElement('button')
      const date = document.createElement('small')
      date.textContent = new Date(time).toLocaleString()
      open.append(name,date)
      open.onclick = async () => {
        try {
          const copy = await checkedImages(parseProject(await readCheckpoint(key)))
          if (!$('recovery').open) return
          $('recovery').close()
          replaceWith(copy,true)
        } catch { label.textContent = 'This version could not be read. Try another one.' }
      }
      remove.textContent = 'Delete'
      remove.ariaLabel = 'Delete version of ' + name + ' from ' + date.textContent
      remove.onclick = async () => {
        if (!confirm('Remove this recovery copy from this device?')) return
        try { await forgetCheckpoint(key); await showVersions() }
        catch { label.textContent = 'This version could not be removed.' }
      }
      row.append(open,remove)
      list.append(row)
    }
  } catch { label.textContent = 'Version history is unavailable. Save a .hive copy of your project.' }
}
$('versions').onclick = () => {
  time.stop()
  showDialog($('recovery'),$('versions'))
  showVersions()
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
      (isNew ? '' : ' · Changing duration rescales keys on the active timeline only.') : ''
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
$('sample').onclick = () => replaceWith(sample())
$('open').onclick = () => $('upload').click()
$('import-image').onclick = () => $('image-input').click()
$('image-input').onchange = e => { importImage(e.target.files[0]); e.target.value = '' }
async function importImage(file) {
  if (!file) return
  time.stop()
  const target = state.board
  try {
    const layer = await imageLayer(file,target)
    if (state.board !== target || canvas.busy) return notice('The canvas changed. Import your image again.')
    edit(() => state.add('image',layer))
    if (/\.svg$/i.test(file.name)) notice('SVG imported as a single PNG layer.')
  } catch (error) { notice(error.message) }
}
let opening = 0
if (native) window.addEventListener('hive-open-project', async event => {
  const {base64,token} = event.detail ?? {}
  if (!/^[0-9a-f]{32}$/.test(token)) return
  const respond = result => {
    metadata.openDocumentId = metadata.documentId
    metadata.openResult = token + ':' + result
  }
  const current = ++opening
  try {
    if (typeof base64 !== 'string' || base64.length > 4 * Math.ceil(limits.fileBytes/3)) {
      throw Error('Project exceeds the size limit.')
    }
    const bytes = Uint8Array.from(atob(base64),char => char.charCodeAt(0))
    const project = await checkedImages(await decodeProject(bytes))
    if (current !== opening) return respond('cancel')
    replaceWith(project,false,respond)
  } catch (error) {
    notice(error.message)
    respond('error')
  }
})
async function openFile(file) {
  if (!file) return
  const current = ++opening
  time.stop()
  try {
    if (file.size > limits.fileBytes) throw Error('Studio opens .hive and .hivepack projects up to 8 MiB.')
    const project = await checkedImages(await decodeProject(new Uint8Array(await file.arrayBuffer())))
    if (current === opening) replaceWith(project)
  } catch (error) { notice(error.message) }
}
$('upload').onchange = e => { openFile(e.target.files[0]); e.target.value = '' }
document.ondragover = e => e.preventDefault()
document.ondrop = e => {
  e.preventDefault()
  const file = e.dataTransfer.files[0]
  if (!document.querySelector('dialog[open]') && file) {
    if (/\.(svg|png|jpe?g|webp)$/i.test(file.name)) importImage(file)
    else openFile(file)
  }
}

installMedia(app,showDialog,download)
function download(blob,filename) {
  const link = document.createElement('a')
  link.href = URL.createObjectURL(blob)
  link.download = filename.replace(/[\\/:*?"<>|\u0000-\u001f]/g,'_')
  document.body.append(link)
  link.click()
  link.remove()
  setTimeout(() => URL.revokeObjectURL(link.href),60000)
}
function save(asCopy = false) {
  if (pendingSave || canvas.busy) return
  time.stop()
  const blob = new Blob([state.json],{type:'application/octet-stream'})
  const filename = state.project.name.replace(/[\\/:*?"<>|\u0000-\u001f]/g,'_') + '.hive'
  if (!native) {
    // A browser download supplies no completion signal. Retain the warning
    // when a user tries to replace an edited project, even after a download.
    download(blob,filename)
    return notice('Download requested. Check your .hive file before replacing this draft.')
  }
  const key = token()
  pendingSave = { token:key, document:state, revision:state.json }
  Object.assign(metadata,{ saveToken:key, saveAs:String(asCopy), saveName:filename })
  $('save').disabled = $('save-as').disabled = true
  status('Saving…')
  // If WebView2 never begins the transfer, allow retry without discarding edits.
  pendingSave.timeout = setTimeout(() => completeSave({ token:key, ok:false }), 120000)
  try { download(blob,'hive-save-' + key + '.hive') }
  catch { completeSave({ token:key, ok:false }) }
}
function completeSave(result) {
  if (!pendingSave || result?.token !== pendingSave.token) return
  const { document:original, revision, timeout } = pendingSave
  clearTimeout(timeout)
  pendingSave = null
  for (const key of ['saveToken','saveName','saveAs']) delete metadata[key]
  $('save').disabled = $('save-as').disabled = false
  if (state !== original) return
  if (result.ok === true) {
    state.baseline = revision
    status(state.dirty ? 'New edits' : 'Saved')
    notice(state.dirty ? 'Earlier version saved. Newer edits still need saving.' : 'Project saved.')
  } else {
    status('Save unconfirmed',true)
    notice('Save cancelled or unconfirmed. Check the destination before trying again.')
  }
}
$('save').onclick = () => save()
$('save-as').onclick = () => save(true)
if (native) window.addEventListener('hive-save-result', e => completeSave(e.detail))
for (const format of ['svg','png']) $(format).onclick = async () => {
  time.stop()
  const { board,clip,frame,project } = state
  try {
    const scope = project.boards.length > 1 || board.clips.length > 1 ?
      '-board-' + (project.boards.indexOf(board)+1) + '-timeline-' + (board.clips.indexOf(clip)+1) : ''
    const suffix = scope + (format === 'png' ? '-' + frame : '')
    const blob = await (format === 'svg' ? exportSVG(board,clip) : exportPNG(board,clip,frame))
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
      o:() => $('open').click(), s:() => save(e.shiftKey) }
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
keepRecent()
document.body.dataset.ready = 'true'
