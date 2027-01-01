import { Rig } from './rig.js'
import { icon } from './icons.js'
import { moveKeys } from './model.js'
import { startAudio,stopAudio } from './media.js'

const $ = id => document.getElementById(id)
const percent = (n,d) => (100*n/d) + '%'

export function timeline(app) {
  const rows = $('rows'), tracks = $('tracks'), scale = $('scale'), ticks = $('ticks'), playhead = $('playhead')
  let cursor = null, animation = null
  function ruler() {
    const { duration } = app.state.clip
    const count = Math.max(1, Math.floor(scale.clientWidth / (duration > 999 ? 74 : 53)))
    const size = Math.max(1, duration / count), pow = 10 ** Math.floor(Math.log10(size))
    const step = [1, 2, 3, 5, 10].find(n => n * pow >= size) * pow
    ticks.replaceChildren()
    tracks.style.setProperty('--grid', percent(step,duration))
    for (let i = 0; i <= duration; i += step) {
      const label = document.createElement('span')
      label.textContent = i
      label.style.left = percent(i,duration)
      ticks.append(label)
    }
  }
  new ResizeObserver(ruler).observe(scale)
  function tick() {
    const { frame, clip } = app.state
    // Position the playhead itself. A custom property on #tracks would be
    // inherited by every timeline row and restyle all of them on each frame.
    playhead.style.left = percent(frame,clip.duration)
    $('scrub').value = frame
    $('scrub').setAttribute('aria-valuetext','Frame ' + frame + ' of ' + clip.duration)
    if (document.activeElement !== $('frame')) $('frame').value = frame
  }
  function mark(key) {
    rows.querySelector('.selected')?.classList.remove('selected')
    cursor = key
    key?.classList.add('selected')
  }
  function selectKey(key, layer, frame) {
    stop()
    app.select(layer.id)
    app.seek(frame)
    mark(key)
  }
  function draw() {
    const { clip, board, selected, layer } = app.state
    mark(null)
    $('scrub').max = $('frame').max = clip.duration
    $('rate').textContent = clip.fps + ' fps'
    $('rate').ariaLabel = 'Frame rate and duration, ' + $('rate').textContent
    $('total').textContent = '/ ' + clip.duration
    $('add-key').disabled = !layer || layer.locked
    $('loop').innerHTML = icon(clip.loop)
    $('loop').ariaLabel = $('loop').title = 'Playback: ' + ({ loop:'Loop', once:'Play once', pingpong:'Ping-pong' })[clip.loop] + '. Change repeat mode'
    $('loop').style.color = clip.loop === 'once' ? 'var(--dim)' : ''
    $('auto').ariaPressed = String(app.state.auto)
    const byLayer = new Map()
    for (const track of clip.tracks) {
      if (!byLayer.has(track.layerId)) byLayer.set(track.layerId,new Set())
      for (const key of track.keys) byLayer.get(track.layerId).add(key.frame)
    }
    const fragment = document.createDocumentFragment()
    for (const layer of new Rig(board.layers).ordered.reverse()) {
      const row = document.createElement('div')
      row.className = 'track' + (layer.id === selected ? ' chosen' : '')
      row.dataset.layer = layer.id
      row.innerHTML = `<button class="track-label">${icon(layer.type)}<span></span></button><div class="lane"></div>`
      const label = row.firstElementChild
      label.lastElementChild.textContent = layer.name || 'Layer'
      label.onclick = () => app.select(layer.id)
      const lane = row.lastElementChild
      const frames = [...(byLayer.get(layer.id) ?? [])].sort((a,b) => a-b)
      if (frames.length > 1) {
        const bar = document.createElement('div')
        bar.className = 'span'
        bar.style.left = percent(frames[0],clip.duration)
        bar.style.width = percent(frames.at(-1)-frames[0],clip.duration)
        lane.append(bar)
      }
      for (const frame of frames) {
        const key = document.createElement('button')
        key.style.left = percent(frame,clip.duration)
        key.dataset.frame = frame
        key.ariaLabel = key.title = (layer.name || 'Layer') + ' · Frame ' + frame
        key.onclick = e => { if (!e.detail) selectKey(key,layer,frame) }
        lane.append(key)
      }
      lane.onpointerdown = event => {
        if (event.button !== 0 || !event.isPrimary) return
        event.preventDefault()
        const key = event.target.closest('[data-frame]')
        const from = key && Number(key.dataset.frame)
        const rect = lane.getBoundingClientRect()
        const locate = e => Math.max(0,Math.min(clip.duration,Math.round((e.clientX-rect.left)*clip.duration/rect.width)))
        if (key) selectKey(key,layer,from)
        else { app.select(layer.id); app.seek(locate(event)) }
        let to = from
        lane.setPointerCapture(event.pointerId)
        lane.onpointermove = e => {
          if (e.pointerId !== event.pointerId) return
          if (!key) return app.seek(locate(e))
          if (layer.locked) return
          to = locate(e)
          key.style.left = percent(to,clip.duration)
        }
        lane.onpointerup = lane.onpointercancel = e => {
          lane.onpointermove = lane.onpointerup = lane.onpointercancel = null
          if (!key) return
          key.style.left = percent(from,clip.duration)
          if (e.type === 'pointerup' && from !== to) app.edit(() => {
            if (!moveKeys(clip,layer.id,from,to)) throw Error('That frame already has a key for this property.')
            app.state.frame = to
          })
        }
      }
      fragment.append(row)
    }
    rows.replaceChildren(fragment)
    ruler()
    tick()
  }
  function stop() {
    if (animation === null) return
    cancelAnimationFrame(animation)
    stopAudio()
    animation = null
    $('play').ariaPressed = 'false'
    $('play').title = $('play').ariaLabel = 'Play'
    $('play').innerHTML = icon('play')
    app.paint()
  }
  function play() {
    if (animation !== null) return stop()
    mark(null)
    const state = app.state, { fps, duration, loop } = state.clip
    const start = state.frame === duration ? 0 : state.frame
    const now = performance.now()
    const clock = startAudio(state,start,now)
    $('play').ariaPressed = 'true'
    $('play').title = $('play').ariaLabel = 'Pause'
    $('play').innerHTML = icon('pause')
    function advance(stamp) {
      const timestamp = clock?.(stamp)
      const elapsed = timestamp == null ? start + Math.floor(Math.max(0, stamp - now)*fps/1000) : Math.floor(timestamp*fps)
      let frame = elapsed % duration
      if (loop === 'once') frame = Math.min(duration,elapsed)
      if (loop === 'pingpong') frame = duration - Math.abs(duration - (elapsed % (duration*2)))
      if (state.frame !== frame) {
        state.frame = frame
        app.paint(true)
      }
      if (loop === 'once' && frame === duration) stop()
      else animation = requestAnimationFrame(advance)
    }
    animation = requestAnimationFrame(advance)
    app.paint(true)
  }
  $('play').onclick = play
  $('scrub').oninput = e => app.seek(e.target.valueAsNumber)
  $('frame').onchange = e => {
    app.seek(Number(e.target.value))
    e.target.value = app.state.frame
  }
  $('prev').onclick = () => app.seek(app.state.frame - 1)
  $('next').onclick = () => app.seek(app.state.frame + 1)
  $('loop').onclick = () => app.edit(() => {
    const clip = app.state.clip
    clip.loop = { loop:'pingpong', pingpong:'once', once:'loop' }[clip.loop]
  })
  $('auto').onclick = () => {
    app.state.auto = !app.state.auto
    $('auto').ariaPressed = String(app.state.auto)
    app.notice(app.state.auto ? 'Auto-key on. Move a layer at a later frame to animate it.' : 'Auto-key off. Existing tracks still record changes.')
  }
  $('add-key').onclick = () => app.edit(() => app.state.keyPosition())
  document.addEventListener('visibilitychange', () => { if (document.hidden) stop() })
  return { draw, tick, play, stop, deselect: () => mark(null), get selectedKey() { return cursor !== null } }
}
