import mountChase from './players/Chase.js'

const $ = (id) => document.getElementById(id)
const motion = matchMedia('(prefers-reduced-motion: reduce)')
const icon = (name) => '<svg aria-hidden="true"><use href="#' + name + '"/></svg>'
const bytes = (n) => n.toLocaleString('en-US') + ' bytes'
const size = (n) => (n >= 1e6 ? (n / 1e6).toFixed(2) + ' MB' : (n / 1000).toFixed(2) + ' kB')
const load = async (path) => {
  const response = await fetch(path)
  if (!response.ok) throw Error(path)
  return response.json()
}

// Keep the web export and the scrubber on the original 30 fps timeline.
const chase = mountChase($('stage'), { autoplay: false, label: 'Midnight Sprint' })
const screen = $('screen'),
  slider = $('seek'),
  play = $('playButton')
const keys = document.querySelector('.keys')
for (const frame of [0, 47, 88, 108, 125, 166, 191]) {
  const key = document.createElement('i')
  key.style.left = (frame / 191) * 100 + '%'
  keys.append(key)
}
const frameCount = 192,
  fps = 30
let playing = !motion.matches,
  visible = true,
  start = 0,
  raf = 0,
  frame = 0
function seek(target) {
  if (target === frame) return
  const seconds = target / fps
  // A full loop brings the continuous animation clock back to an earlier frame.
  const delta = (target - frame + frameCount) % frameCount
  chase.advance(delta / fps)
  frame = target
  slider.value = target
  slider.setAttribute('aria-valuetext', 'Frame ' + target + ' of ' + (frameCount - 1))
  $('clock').textContent = [Math.floor(seconds), frame % fps].map((i) => String(i).padStart(2, '0')).join(':')
}
function tick(now) {
  seek(Math.floor((Math.max(0, now - start) * fps) / 1000) % frameCount)
  raf = requestAnimationFrame(tick)
}
function sync() {
  cancelAnimationFrame(raf)
  const label = playing ? 'Pause' : 'Play'
  play.setAttribute('aria-label', label)
  play.title = label
  screen.setAttribute('aria-label', label + ' Midnight Sprint')
  play.innerHTML = icon(playing ? 'pause' : 'play')
  if (visible && playing && !document.hidden) {
    start = performance.now() - (frame / fps) * 1000
    raf = requestAnimationFrame(tick)
  }
}
seek(47)
new IntersectionObserver(([entry]) => {
  visible = entry.isIntersecting
  sync()
}).observe($('film'))
play.onclick = screen.onclick = () => {
  playing = !playing
  sync()
}
$('rewind').onclick = () => {
  seek(0)
  sync()
}
slider.oninput = () => {
  playing = false
  sync()
  seek(Number(slider.value))
}
const expand = $('expandButton')
function toggleSize() {
  const film = $('film')
  const big = film.classList.toggle('enlarged')
  film.setAttribute('role', big ? 'dialog' : 'group')
  if (big) film.setAttribute('aria-modal', 'true')
  else film.removeAttribute('aria-modal')
  expand.innerHTML = icon(big ? 'close' : 'expand')
  expand.title = big ? 'Close expanded player' : 'Expand player'
  expand.setAttribute('aria-label', expand.title)
  document.querySelectorAll('header,footer,.lead,.block,.skip').forEach((el) => (el.inert = big))
  expand.focus({ preventScroll: true })
  if (!big) $('film').scrollIntoView({ block: 'nearest' })
}
expand.onclick = toggleSize
document.addEventListener('keydown', (e) => {
  if (!$('film').classList.contains('enlarged')) return
  if (e.key === 'Escape') toggleSize()
  if (e.key !== 'Tab' || e.ctrlKey || e.metaKey) return
  // Keep focus inside the modal player, including at the browser chrome boundary.
  if (document.activeElement === (e.shiftKey ? expand : slider)) {
    e.preventDefault()
    const next = e.shiftKey ? slider : expand
    next.focus()
  }
})
sync()

const scenes = {
  Library: ['Mail delivery', '#e6ddff', 'Send the mailbird flying'],
  Vault: ['Treasure chest', '#ffeac3', 'Open the treasure chest'],
  Pip: ['Pip the panda', '#cdf1e7', 'Make Pip jump'],
  Cafe: ['Café', '#ffdfd2', 'Bounce the coffee cup'],
  Travel: ['Takeoff', '#d6ebff', 'Fly the plane'],
  Trophy: ['Victory', '#f6ddfb', 'Celebrate with the trophy'],
}
const cards = new Map()
function updateCard(item) {
  const { player, shown, active } = item
  if (!player) return
  if (!document.hidden && shown && (!motion.matches || active)) player.play()
  else player.pause()
}
const watch = new IntersectionObserver((entries) => {
  for (const entry of entries) {
    const item = cards.get(entry.target)
    item.shown = entry.isIntersecting
    if (item.shown)
      item.mount().catch(() => {
        entry.target.textContent = 'Preview unavailable. Download the project below.'
      })
    updateCard(item)
  }
})
document.addEventListener('visibilitychange', () => {
  sync()
  cards.forEach(updateCard)
})
motion.addEventListener('change', () => {
  playing = !motion.matches
  sync()
  cards.forEach(updateCard)
})

function makeCard(sample) {
  const { id, packBytes, hiveBytes, reductionPercent, trigger } = sample
  const [title, color, action] = scenes[id]
  const card = document.createElement('article')
  function download(ext, length) {
    const label = title + ' .' + ext + ', ' + bytes(length)
    return (
      '<a class="file" href="./samples/' +
      id +
      '.' +
      ext +
      '" download title="' +
      label +
      '" aria-label="Download ' +
      title +
      ' .' +
      ext +
      ' ' +
      size(length) +
      '">.' +
      ext +
      ' ' +
      size(length) +
      icon('get') +
      '</a>'
    )
  }
  card.innerHTML =
    '<button class="artwork" style="--tint:' +
    color +
    '" aria-label="' +
    action +
    '" title="' +
    action +
    '">' +
    '<span aria-hidden="true"></span><svg class="touch" aria-hidden="true"><use href="#tap"/></svg></button>' +
    '<div class="card-heading"><h3>' +
    title +
    '</h3><span class="savings">' +
    reductionPercent.toFixed(1) +
    '% smaller</span></div><div class="files">' +
    download('hivepack', packBytes) +
    download('hive', hiveBytes) +
    '</div>'
  const button = card.querySelector('button')
  let pending, timer, entry
  const actionRate = 60
  const item = {
    shown: false,
    active: false,
    mount() {
      return (pending ??= import('./players/' + id + '.js').then(({ default: mount }) => {
        const player = mount(button.firstElementChild, { autoplay: false, renderer: 'canvas', label: title })
        item.player = player
        entry = player.state
        player.setFrameRates(24, actionRate)
        updateCard(item)
        return player
      }))
    },
  }
  cards.set(button, item)
  button.onclick = async () => {
    const player = await item.mount()
    clearTimeout(timer)
    // Scrolling away can pause an interaction before the entry state.
    // Start a fresh tap from there instead of losing its one-shot trigger.
    if (motion.matches && player.state !== entry) player.reset()
    item.active = motion.matches
    updateCard(item)
    player.fire(trigger)
    if (!item.active) return
    // The player requests the interaction rate through the final crossfade.
    // Bound playback even for a state that waits indefinitely for pointer exit.
    const deadline = performance.now() + 5000
    function finish() {
      if (motion.matches && player.frameRate === actionRate && performance.now() < deadline) {
        timer = setTimeout(finish, 100)
        return
      }
      item.active = false
      updateCard(item)
    }
    timer = setTimeout(finish, 100)
  }
  if (id === 'Pip') {
    button.onpointerenter = (e) => {
      if (e.pointerType !== 'touch') item.player?.set('Hover', 1)
    }
    button.onpointerleave = () => item.player?.set('Hover', 0)
  }
  $('gallery').append(card)
  watch.observe(button)
}
load('./samples/measurements.json')
  .then((data) => data.samples.forEach(makeCard))
  .catch(() => ($('gallery').textContent = 'Could not load examples. Refresh to try again.'))

function switcher(selector, select) {
  const buttons = [...document.querySelectorAll(selector)]
  for (const btn of buttons)
    btn.onclick = () => {
      for (const b of buttons) b.setAttribute('aria-pressed', String(b === btn))
      select(btn)
    }
}
const formatNames = { hivepack: 'HivePack', hive: 'Hive JSON', riv: 'Rive (.riv)', mp4: 'MP4', gif: 'GIF' }
load('./formats/sizes.json')
  .then((files) => {
    function show(name) {
      const scene = files[name],
        max = Math.max(...Object.values(scene))
      const chase = name === 'Chase'
      $('poster').src = './assets/' + name + '.png'
      $('poster').alt = chase ? 'Midnight Sprint' : 'Pip the red panda'
      $('specs').textContent = chase
        ? '6.4 seconds · 283 layers · MP4 at 960 × 540, 30 fps · GIF at 512 × 288, 15 fps'
        : '6 seconds · 97 layers · MP4 at 640 × 640, 25 fps · GIF at 336 × 336, 20 fps'
      $('bars').replaceChildren()
      for (const [ext, label] of Object.entries(formatNames)) {
        const n = scene[ext]
        const row = document.createElement('a')
        row.href = './formats/' + name + '.' + ext
        row.download = ''
        row.title = 'Download ' + label + ' · ' + bytes(n)
        row.innerHTML =
          '<span><span class="sr-only">Download ' + name + ' </span>' +
          icon('get') +
          label +
          '</span> <span class="bar"><b style="width:' +
          (100 * n) / max +
          '%"></b></span><span class="size">' +
          size(n) +
          '</span>'
        $('bars').append(row)
      }
      $('difference').textContent =
        'HivePack saves ' +
        size(scene.hive - scene.hivepack) +
        ' (' +
        (100 * (1 - scene.hivepack / scene.hive)).toFixed(1) +
        '%) over the editable JSON.'
    }
    show('Chase')
    switcher('[data-scene]', (b) => show(b.dataset.scene))
  })
  .catch(() => ($('bars').textContent = 'Could not load sizes. Refresh to try again.'))

switcher('[data-shot]', (b) => {
  const timeline = b.dataset.shot === 'Editor'
  $('editorImage').src = './assets/' + b.dataset.shot + '.png'
  $('editorImage').alt = timeline ? 'Timeline and keyframes in Hive' : 'States and transitions in Hive'
  document.querySelector('.editor-description').textContent = timeline
    ? 'Draw paths, group layers and set keyframes. Adjust timing and easing directly on the timeline.'
    : 'Connect clips with states and transitions. Set a trigger to jump on a click or change expression on hover.'
})
