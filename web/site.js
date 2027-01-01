import mountChase from './players/Chase.js'

const $ = (id) => document.getElementById(id)
const motion = matchMedia('(prefers-reduced-motion: reduce)')
const icon = (name) => '<svg aria-hidden="true"><use href="#' + name + '"/></svg>'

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

for (const control of $('film').querySelectorAll('[disabled]')) control.disabled = false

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
    if (item.shown) item.mount()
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

function enableCard(card) {
  const button = card.querySelector('button')
  const { player: id, trigger } = button.dataset
  const title = card.querySelector('h3').textContent
  let pending, timer, entry
  const actionRate = 60
  const item = {
    shown: false,
    active: false,
    mount() {
      return (pending ??= import('./players/' + id + '.js')
        .then(({ default: mount }) => {
          const player = mount(button.firstElementChild, { autoplay: false, renderer: 'canvas', label: title })
          item.player = player
          entry = player.state
          player.setFrameRates(24, actionRate)
          updateCard(item)
          return player
        })
        .catch(() => {
          // Keep the project description and downloads if a player fails to load.
          watch.unobserve(button)
          const note = document.createElement('p')
          note.textContent = 'Preview unavailable. Download the project below.'
          button.replaceWith(note)
          return null
        }))
    },
  }
  cards.set(button, item)
  button.onclick = async () => {
    const player = await item.mount()
    if (!player) return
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
  button.hidden = false
  watch.observe(button)
}
for (const card of $('gallery').querySelectorAll('article')) enableCard(card)

function switcher(selector, select) {
  const buttons = [...document.querySelectorAll(selector)]
  for (const btn of buttons)
    btn.onclick = () => {
      for (const b of buttons) b.setAttribute('aria-pressed', String(b === btn))
      select(btn)
    }
}
// Without JavaScript the two comparisons appear one after the other.
const panels = new Map([...$('bars').children].map((panel) => [panel.dataset.format, panel]))
function selectScene(button) {
  $('bars').replaceChildren(panels.get(button.dataset.scene))
}
selectScene(document.querySelector('[data-scene][aria-pressed="true"]'))
switcher('[data-scene]', selectScene)
$('bars').setAttribute('aria-live', 'polite')
document.querySelector('#sizes .switch').hidden = false

switcher('[data-shot]', (b) => {
  const timeline = b.dataset.shot === 'Editor'
  $('editorImage').src = './assets/' + b.dataset.shot + '.webp'
  $('editorImage').alt = timeline ? 'Timeline and keyframes in Hive' : 'States and transitions in Hive'
  document.querySelector('.editor-description').textContent = timeline
    ? 'Draw paths, group layers and set keyframes. Adjust timing and easing directly on the timeline.'
    : 'Connect clips with states and transitions. Set a trigger to jump on a click or change expression on hover.'
})
document.querySelector('#editor .switch').hidden = false

// Without JavaScript the three code examples appear one after the other.
const snippets = new Map([...$('snippets').children].map((panel) => [panel.dataset.snippet, panel]))
function selectCode(button) {
  $('snippets').replaceChildren(snippets.get(button.dataset.code))
}
selectCode(document.querySelector('[data-code][aria-pressed="true"]'))
switcher('[data-code]', selectCode)
document.querySelector('#embed .switch').hidden = false
