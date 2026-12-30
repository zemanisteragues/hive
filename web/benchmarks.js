// The numbers on this page are recorded results. The demo never collects timings.
const stage = document.querySelector('#crowd')
const controls = document.querySelector('.crowd-controls')
const size = document.querySelector('#crowd-size')
const toggle = document.querySelector('#crowd-toggle')
const status = document.querySelector('.crowd-status')
const motion = matchMedia('(prefers-reduced-motion: reduce)')
const columns = { 100: 10, 500: 25, 1000: 40 }
let mount, grid, observer
let visible = false, playing = false, loading = false, closed = false

function sync() {
  if (!grid) return
  if (playing && visible && !document.hidden) grid.play()
  else grid.pause()
  toggle.textContent = playing ? 'Pause' : 'Play'
  const action = grid.paused ? 'paused' : 'playing'
  status.textContent = size.selectedOptions[0].text + ' copies of Pip, ' + action + ' in sync.'
}

function setSize() {
  grid?.destroy()
  stage.dataset.size = size.value
  try {
    grid = mount.grid(stage, { count: Number(size.value), columns: columns[size.value], autoplay: false })
    controls.hidden = false
    sync()
  } catch {
    unavailable()
  }
}

function unavailable() {
  observer?.disconnect()
  controls.hidden = true
  delete stage.dataset.size
  status.classList.remove('sr-only')
  status.textContent = 'Live preview unavailable. The recorded results are still available below.'
}

async function reveal(inView) {
  visible = inView
  if (grid) return sync()
  if (!visible || loading) return
  loading = true
  try {
    mount = (await import('/players/Pip.js')).default
    if (!closed) setSize()
  } catch {
    unavailable()
  }
}

// All visitors start with a still. Leaving the page or scrolling away suspends
// the shared clock without losing the visitor's play or pause choice.
if ('IntersectionObserver' in window) {
  observer = new IntersectionObserver(entries => reveal(entries.at(-1).isIntersecting))
  observer.observe(stage)
} else {
  reveal(true)
}
size.onchange = setSize
toggle.onclick = () => {
  playing = !playing
  sync()
}
motion.addEventListener('change', event => {
  if (event.matches) {
    playing = false
    sync()
  }
})
document.addEventListener('visibilitychange', sync)
window.addEventListener('pagehide', event => {
  if (event.persisted) return grid?.pause()
  closed = true
  observer?.disconnect()
  grid?.destroy()
})
window.addEventListener('pageshow', sync)
