import { icon } from './icons.js'
import { limits } from './model.js'

const $ = id => document.getElementById(id)
const nouns = { board: 'Artboard', clip: 'Timeline' }
const actions = { new: 'New', duplicate: 'Duplicate', rename: 'Rename', remove: 'Delete' }

export function organizer(app, showDialog, refresh, busy) {
  const dialog = $('organizer'), main = $('organizer-main'), form = $('organizer-edit')
  const name = $('item-name')
  name.oninput = () => name.setCustomValidity('')
  let origin
  function list(kind) { return kind === 'board' ? app.state.project.boards : app.state.board.clips }
  function update() {
    for (const [kind, noun] of Object.entries(nouns)) {
      const items = list(kind), select = $(kind + '-switch')
      select.replaceChildren(...items.map((item, i) => new Option(item.name || noun + ' ' + (i+1), String(i))))
      select.selectedIndex = app.state[kind+'Index']
      $(kind + '-remove').disabled = items.length === 1
      $(kind + '-new').disabled = $(kind + '-duplicate').disabled = items.length >= limits[kind + 's']
    }
  }
  function panel(editing) {
    main.hidden = editing
    form.hidden = !editing
    dialog.setAttribute('aria-labelledby', editing ? 'action-title' : 'organizer-title')
  }
  function back() {
    update()
    panel(false)
    origin.focus()
  }
  dialog.addEventListener('close', () => { form.onsubmit = null })
  dialog.oncancel = e => {
    if (form.hidden) return
    e.preventDefault()
    back()
  }
  $('action-cancel').onclick = back
  function prompt(kind, action, button) {
    const session = app.state, item = session[kind], noun = nouns[kind]
    const removing = action === 'remove'
    origin = button
    name.value = action === 'new' ? noun + ' ' + (list(kind).length + 1) :
      action === 'duplicate' ? Array.from(item.name).slice(0, 120).join('') + ' copy' : item.name
    name.setCustomValidity('')
    name.disabled = $('action-label').hidden = removing
    $('action-title').textContent = actions[action] + ' ' + noun.toLowerCase()
    $('action-info').textContent = removing ? 'Delete “' + item.name + '” and ' +
      (kind === 'board' ? 'all its layers and timelines?' : 'its keys? The layers will stay on this artboard.') : ''
    $('action-accept').textContent = removing ? 'Delete' : action === 'rename' ? 'Rename' : 'Create'
    panel(true)
    if (removing) $('action-cancel').focus()
    else { name.focus(); name.select() }
    form.onsubmit = event => {
      event.preventDefault()
      if (busy() || app.state !== session || session[kind] !== item) return dialog.close()
      if (!removing && !name.value.trim()) {
        name.setCustomValidity('Enter a name.')
        return name.reportValidity()
      }
      const previous = session.json
      app.edit(() => session.manage(kind, action, name.value))
      if (session.json === previous && action !== 'rename') {
        $('action-info').textContent = $('message').textContent || 'Could not apply this change.'
        return
      }
      update()
      panel(false)
      $(kind + '-switch').focus()
    }
  }
  for (const [kind,noun] of Object.entries(nouns)) {
    const field = document.createElement('div')
    field.className = 'switcher'
    field.innerHTML = `<label for="${kind}-switch">${noun}</label><select id="${kind}-switch"></select>`
    const select = field.querySelector('select')
    select.onchange = () => {
      if (busy()) return update()
      if (kind === 'board') app.state.activate(select.selectedIndex)
      else app.state.activate(app.state.boardIndex, select.selectedIndex)
      refresh(kind === 'board')
      update()
    }
    for (const [action, label] of Object.entries(actions)) {
      const button = document.createElement('button')
      button.id = kind + '-' + action
      button.ariaLabel = button.title = label + ' ' + noun.toLowerCase()
      if (action === 'remove') button.innerHTML = icon('trash')
      else button.textContent = label
      button.onclick = () => prompt(kind, action, button)
      field.append(button)
    }
    $('switchers').append(field)
  }
  for (const id of ['project-items','manage-boards','manage-clips']) {
    $(id).onclick = () => {
      if (busy()) return
      app.stop()
      update()
      panel(false)
      showDialog(dialog, $(id))
      $(id === 'manage-clips' ? 'clip-switch' : 'board-switch').focus()
    }
  }
}
