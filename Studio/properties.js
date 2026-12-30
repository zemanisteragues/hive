import { icon } from './icons.js'
import { editMotion } from './motion-editor.js'
import { easePoints } from './model.js'

const presets = { linear:'Linear', ease:'Ease', easeIn:'Ease in', easeOut:'Ease out', easeInOut:'Ease in-out', hold:'Hold' }
const labels = { blur:'Glow blur', pivotX:'Pivot X', pivotY:'Pivot Y', skewX:'Skew X', x:'Position X', y:'Position Y', width:'Width', height:'Height', rotation:'Rotation',
  scaleX:'Scale X', scaleY:'Scale Y', radius:'Corner radius', opacity:'Opacity', strokeWidth:'Stroke width',
  fontSize:'Font size', sides:'Sides', innerRadius:'Inner radius' }
const pairs = (a,b='') => `<div class="pair">${a}${b}</div>`
const section = (heading,body) => `<div class="block"><h3>${heading}</h3>${body}</div>`
const percent = key => ['opacity','scaleX','scaleY','innerRadius'].includes(key)
const rounded = n => Math.round(n * 1000) / 1000

// Only fixed labels, model-validated numeric values and enum names enter templates.
// Imported content is assigned using textContent and input.value.
export function properties(root, state, edit, settings, keyPose, stop) {
  const { board, layer, clip, pose } = state
  const inherited = state.isLockedByParent(layer)
  const locked = layer?.locked || inherited ? 'disabled' : ''
  function field(prop, short, min = -1e9, max = 1e9) {
    const name = labels[prop], anim = !['fontSize','sides','innerRadius'].includes(prop)
    const key = anim ? `<button aria-label="Toggle ${name} keyframe" title="Toggle ${name} keyframe" data-key="${prop}" ${locked}>${icon('key')}</button>` : ''
    return `<div class="prop"><span>${short}</span><input type="number" data-prop="${prop}" min="${min}" max="${max}" step="${prop==='sides'?1:'any'}" aria-label="${name}${percent(prop)?' percent':''}" ${locked}>${key}</div>`
  }
  function colorRow(name, prop) {
    return `<div class="paint-row"><input type="color" aria-label="${name} color" data-paint="${prop}" ${locked}>
      <label for="hex-${prop}">${name}</label><input type="text" id="hex-${prop}" data-paint="${prop}" aria-label="${name} hex" maxlength="9" spellcheck="false" ${locked}></div>`
  }
  function colors() {
    for (const el of root.querySelectorAll('[data-paint]')) {
      const prop = el.dataset.paint
      const value = prop.startsWith('stop') ? layer.gradient.stops[Number(prop.slice(4))].color : (layer || board)[prop]
      const hex = value === 'none' ? 'none' : '#' + value.replace('#','')
      el.value = el.type === 'color' ? (hex === 'none' ? '#000000' : hex.slice(0,7)) : hex
    }
  }
  function bindPaint() {
    colors()
    for (const el of root.querySelectorAll('[data-paint]')) {
      el.onchange = () => {
        let hex = el.value.trim().replace(/^#/,'')
        if (/^[a-f0-9]{3}$/i.test(hex)) hex = [...hex].map(c => c + c).join('')
        const value = hex === 'none' ? 'none' : '#' + hex.toUpperCase()
        const prop = el.dataset.paint
        edit(() => {
          if (prop.startsWith('stop')) layer.gradient.stops[Number(prop.slice(4))].color = value
          else {
            if (prop === 'stroke' && !pose.strokeWidth && value !== 'none') state.adjust('strokeWidth',2)
            ;(layer || board)[prop] = value
          }
        })
      }
    }
  }
  if (!layer) {
    root.innerHTML = section('Artboard', `<input id="board-name" aria-label="Artboard name" maxlength="128"><hr>
      <div class="section-title"><strong>${board.width} × ${board.height}</strong><span>${clip.fps} fps</span></div>
      <button id="resize" class="wide">Size &amp; timing</button>`) +
      section('Canvas',colorRow('Background','background')) +
      section('Animate a layer','<p>Add a shape, move the playhead, then drag the shape to its next position. Auto-key records the motion.</p>')
    const name = root.querySelector('#board-name')
    name.value = board.name
    name.onchange = () => edit(() => { board.name = name.value.trim() || 'Artboard 1' })
    root.querySelector('#resize').onclick = () => settings(false)
    bindPaint()
    return
  }

  const type = layer.type
  const width = type === 'path' || type === 'text' ? '' : pairs(field('width','W',0),field('height','H',0))
  const extra = type === 'rect' ? field('radius','R',0) :
    ['polygon','star'].includes(type) ? field('sides','N',3,256) :
    type === 'text' ? field('fontSize','Aa',1,1000000) : ''
  const stops = layer.gradient?.stops
  const fills = stops ? stops.map((_,i) => colorRow('Stop ' + (i+1),'stop'+i)).join('') : colorRow('Fill','fill')
  root.innerHTML =
    `<div class="block"><div class="section-title">${icon(type)}<input aria-label="Layer name" id="layer-name" maxlength="128" ${locked}><button id="lock" title="Lock or unlock layer" aria-label="Lock or unlock layer">${icon(locked?'lock':'unlock')}</button></div></div>` +
    (type === 'text' ? section('Text',`<textarea aria-label="Text content" maxlength="16384" ${locked}></textarea>`) : '') +
    section('Transform', pairs(field('x','X'),field('y','Y')) + width +
      pairs(field('scaleX','X%'), field('scaleY','Y%')) + pairs(field('rotation','°'), extra) +
      (type === 'star' ? pairs(field('innerRadius','In%',0,100)) : '')) +
    (['group','bone'].includes(type) || layer.parentId != null ?
      section('Origin', pairs(field('pivotX','X'),field('pivotY','Y')) + pairs(field('skewX','°'))) : '') +
    section('Appearance',(type === 'group' ? '' : fills + colorRow('Stroke','stroke') + '<hr>') +
      pairs(field('opacity','α%',0,100),field('strokeWidth','S',0))) +
    (type === 'group' || type === 'image' ? '' : section('Glow',pairs(field('blur','B',0,256)))) +
    `<div class="block"><div class="section-title"><h3>Animation</h3><span id="at-key"></span></div>
      <div class="ease-controls"><select aria-label="Easing from this keyframe" id="ease" ${locked}>
        ${Object.entries(presets).map(([value,label]) => `<option value="${value}">${label}</option>`).join('')}
        <option value="cubic" disabled>Custom curve</option>
        <option value="mixed" disabled>Mixed curves</option>
        <option value="none" disabled>Select a keyframe</option>
      </select><button id="curve" title="Edit Bézier or spring easing" aria-label="Edit Bézier or spring easing">${icon('motion')}</button></div>
      <button id="key-pose" class="wide" ${locked}></button></div>`
  const name = root.querySelector('#layer-name')
  name.value = layer.name
  name.onchange = () => edit(() => { layer.name = name.value.trim() || layer.name })
  const lock = root.querySelector('#lock')
  lock.disabled = inherited
  if (inherited) lock.ariaLabel = lock.title = 'Locked by a parent layer'
  else lock.onclick = () => edit(() => { layer.locked = !layer.locked })
  if (type === 'text') {
    const text = root.querySelector('textarea')
    text.value = layer.text
    text.onchange = () => edit(() => { layer.text = text.value })
  }
  bindPaint()
  for (const input of root.querySelectorAll('[data-prop]')) {
    input.onchange = () => {
      const prop = input.dataset.prop
      edit(() => {
        if (!input.value || !input.validity.valid) throw Error('Check the value for ' + labels[prop] + '.')
        const n = Number(input.value) / (percent(prop) ? 100 : 1)
        if (['sides','fontSize','innerRadius'].includes(prop)) layer[prop] = n
        else state.adjust(prop,n)
      })
    }
  }
  for (const b of root.querySelectorAll('[data-key]')) b.onclick = () => edit(() => state.toggle(b.dataset.key))
  root.querySelector('#ease').onchange = e => edit(() => {
    for (const key of state.keys) key.easing = { [e.target.value]: {} }
  })
  root.querySelector('#curve').onclick = () => { stop(); editMotion(state, edit) }
  root.querySelector('#key-pose').onclick = keyPose
  updateValues(root,state)
}

export function updateValues(root, state) {
  if (!state.layer) return
  const pose = state.pose, tracks = state.tracks
  for (const input of root.querySelectorAll('[data-prop]')) {
    const prop = input.dataset.prop
    if (document.activeElement !== input) input.value = rounded(pose[prop] * (percent(prop) ? 100 : 1))
    const button = input.nextElementSibling
    if (button) button.ariaPressed = String(tracks.some(t => t.prop === prop && t.keys.some(k => k.frame === state.frame)))
  }
  const keys = state.keys
  const easing = new Set(keys.map(k => [Object.keys(k.easing)[0], easePoints(k.easing)].join('/')))
  const select = root.querySelector('#ease')
  select.value = easing.size > 1 ? 'mixed' : [...easing][0]?.split('/')[0] || 'none'
  select.disabled = root.querySelector('#curve').disabled = !keys.length || !state.editable
  root.querySelector('#at-key').textContent = keys.length ? 'Frame ' + state.frame : ''
  root.querySelector('#key-pose').textContent = keys.length ? 'Remove keys at frame' : 'Add position keyframe'
}
