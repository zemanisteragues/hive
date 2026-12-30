import { exportMedia } from './video.js'

const $ = id => document.getElementById(id)
const seconds = clip => clip.duration / clip.fps * (clip.loop === 'pingpong' ? 2 : 1)
const tracks = new Map()
let context, instance, controller, revision = 0
const track = clip => tracks.get(clip.id)

export function resetAudio() {
  stopAudio()
  tracks.clear()
  revision++
}
export function stopAudio() {
  instance?.stop()
  instance = null
}

// Schedule at most one clip cycle at a time. Web Audio time is the master
// clock during playback. Starting each cycle from absolute time avoids drift.
export function startAudio(clip,startFrame) {
  stopAudio()
  const item = track(clip)
  if (!item || !item.volume) return
  context.resume().catch(() => {})
  const origin = context.currentTime - startFrame/clip.fps
  const duration = seconds(clip)
  let cycle = -1
  return () => {
    if (context.state !== 'running') return null
    const elapsed = context.currentTime-origin
    const loop = Math.floor(elapsed/duration)
    if (cycle !== loop && (loop === 0 || clip.loop !== 'once')) {
      stopAudio()
      cycle = loop
      const at = elapsed % duration
      if (at+item.trim < item.buffer.duration) {
        instance = context.createBufferSource()
        instance.buffer = item.buffer
        const gain = context.createGain()
        gain.gain.value = item.volume
        instance.connect(gain).connect(context.destination)
        instance.start(0,item.trim+at,duration-at)
      }
    }
    return elapsed
  }
}

function waveform(item,clip) {
  const canvas = $('waveform'), ctx = canvas.getContext('2d')
  const {width,height} = canvas
  ctx.clearRect(0,0,width,height)
  if (!item) return
  const data = item.buffer.getChannelData(0)
  const scale = data.length/width
  ctx.fillStyle = '#9474eb'
  for (let x=0;x<width;x++) {
    let peak = 0
    for (let i=Math.floor(x*scale); i<(x+1)*scale && i<data.length; i++) peak = Math.max(peak,Math.abs(data[i]))
    const bar = Math.max(2,peak*height*item.volume)
    ctx.fillRect(x,(height-bar)/2,1,bar)
  }
  const start = width * item.trim/item.buffer.duration
  const end = start + width * seconds(clip)/item.buffer.duration
  ctx.fillStyle = '#11121ab0'
  ctx.fillRect(0,0,start,height)
  if (end < width) ctx.fillRect(end,0,width-end,height)
  ctx.fillStyle = '#84edc8'
  ctx.fillRect(start,0,3,height)
}

export function installMedia(app, showDialog, download) {
  const modal = $('media'), form = $('media-form')
  const status = $('media-status'), progress = $('media-progress')
  const format = $('movie-format'), input = $('audio-input')
  function update() {
    const clip = app.state.clip, item = track(clip)
    $('audio-settings').hidden = !item
    $('audio-name').textContent = item?.file.name ?? 'No soundtrack'
    $('audio-trim').max = Math.max(0,(item?.buffer.duration || 0)-0.01)
    $('audio-trim').value = item?.trim ?? 0
    $('audio-volume').value = (item?.volume ?? 1)*100
    $('volume-label').textContent = $('audio-volume').value + '%'
    $('trim-label').textContent = (item?.trim ?? 0).toFixed(2) + ' s'
    $('movie-time').textContent = seconds(clip).toFixed(2) + ' seconds · ' + clip.fps + ' fps'
    status.textContent = format.value === 'gif' ? 'GIF is silent. Video keeps the selected audio.' : ''
    waveform(item,clip)
  }
  $('movie').onclick = () => {
    app.stop()
    progress.hidden = true
    update()
    showDialog(modal,$('export'))
  }
  input.onchange = async () => {
    const file = input.files[0], clip = app.state.clip
    input.value = ''
    if (!file) return
    const current = ++revision
    try {
      if (file.size > 32*1024*1024) throw Error('Choose an audio file under 32 MiB.')
      status.textContent = 'Reading audio…'
      context ??= new AudioContext()
      const buffer = await context.decodeAudioData(await file.arrayBuffer())
      if (current !== revision || clip !== app.state.clip || !modal.open) return
      if (buffer.duration > 600 || buffer.duration <= 0) throw Error('Choose up to 10 minutes of audio.')
      tracks.set(clip.id,{buffer,file,volume:1,trim:0})
      update()
    } catch (error) { if (current === revision) status.textContent = error.message }
  }
  for (const field of ['audio-volume','audio-trim']) $(field).oninput = () => {
    const item = track(app.state.clip)
    if (!item) return
    item.volume = Number($('audio-volume').value)/100
    item.trim = Number($('audio-trim').value)
    update()
  }
  $('audio-remove').onclick = () => { revision++; tracks.delete(app.state.clip.id); update() }
  format.onchange = update
  $('movie-close').onclick = () => {
    if (controller) controller.abort()
    else { revision++; modal.close() }
  }
  modal.oncancel = e => {
    if (controller) { e.preventDefault(); controller.abort() }
    revision++
  }
  form.onsubmit = async e => {
    e.preventDefault()
    if (controller) return
    revision++
    const {board,clip,project} = app.state
    const ext = format.value
    const item = track(clip)
    controller = new AbortController()
    progress.hidden = false
    progress.value = 0
    $('media-options').disabled = true
    $('movie-submit').disabled = true
    $('movie-close').textContent = 'Cancel export'
    status.textContent = 'Preparing ' + ext.toUpperCase() + '…'
    try {
      const blob = await exportMedia(board,clip,ext,{
        signal:controller.signal, onProgress:p => { progress.value = p },
        audio:ext !== 'gif' && item?.volume ? item.file : null,
        trim:item?.trim, volume:item?.volume,
      })
      controller.signal.throwIfAborted()
      download(blob,[project.name,board.name,clip.name].join('-')+'.'+ext)
      modal.close()
      app.notice('Export ready. Check the destination for your ' + ext.toUpperCase() + '.')
    } catch (error) {
      status.textContent = error.name === 'AbortError' ? 'Export cancelled.' : error.message
    } finally {
      controller = null
      $('media-options').disabled = $('movie-submit').disabled = false
      $('movie-close').textContent = 'Done'
      progress.hidden = true
    }
  }
}
