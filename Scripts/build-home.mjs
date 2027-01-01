// node Scripts/build-home.mjs [--check]
// Generate only the measured sections of the public page. The browser can
// enhance this markup without fetching JSON or rebuilding download links.
import assert from 'node:assert/strict'
import { readFileSync, statSync, writeFileSync } from 'node:fs'
import { gzipSync } from 'node:zlib'

const file = (path) => new URL('../web/' + path, import.meta.url)
const read = (path) => readFileSync(file(path), 'utf8')
const { samples } = JSON.parse(read('samples/measurements.json'))
const sizes = JSON.parse(read('formats/sizes.json'))
const scenes = new Map([
  ['Library', ['Mail delivery', '#e6ddff', 'Send the mailbird flying', 'A mailbird takes flight over an open book.']],
  ['Vault', ['Treasure chest', '#ffeac3', 'Open the treasure chest', 'A chest opens and coins spill out.']],
  ['Pip', ['Pip the panda', '#cdf1e7', 'Make Pip jump', 'Pip listens on hover and jumps on tap.']],
  ['Cafe', ['Café', '#ffdfd2', 'Bounce the coffee cup', 'A coffee cup bounces on its saucer.']],
  ['Travel', ['Takeoff', '#d6ebff', 'Fly the plane', 'A plane lifts off among the clouds.']],
  ['Trophy', ['Victory', '#f6ddfb', 'Celebrate with the trophy', 'A trophy springs up to celebrate a win.']],
])
const comparisons = new Map([
  ['Chase', ['Midnight Sprint', 'Nia outruns Moss past a haunted house', 960, 540,
    '6.4 seconds · 283 layers · MP4 at 960 × 540, 30 fps · GIF at 512 × 288, 15 fps']],
  ['Pip', ['Pip the panda', 'Pip the red panda on a green background', 640, 640,
    '6 seconds · 97 layers · MP4 at 640 × 640, 25 fps · GIF at 336 × 336, 20 fps']],
])
const formats = { hivepack: 'HivePack', hive: 'Hive JSON', riv: 'Rive (.riv)', mp4: 'MP4', gif: 'GIF' }
const icon = '<svg aria-hidden="true"><use href="#get" /></svg>'
const size = (n) => (n >= 1e6 ? (n / 1e6).toFixed(2) + ' MB' : (n / 1000).toFixed(2) + ' kB')
const savings = (json, packed) => (100 * (1 - packed / json)).toFixed(1)
function download(path, n, label) {
  assert.equal(statSync(file(path)).size, n, 'Check recorded bytes for ' + path)
  return `href="/${path}" download title="Download ${label} · ${n.toLocaleString('en-US')} bytes"`
}

function card({ id, packBytes, hiveBytes, trigger }) {
  assert.match(trigger, /^\w+$/)
  const [title, color, action, description] = scenes.get(id)
  const links = Object.entries({ hivepack: packBytes, hive: hiveBytes }).map(([ext, n]) => {
    const attrs = download(`samples/${id}.${ext}`, n, `${title} .${ext}`)
    return `              <a class="file" ${attrs}
                ><span class="sr-only">Download ${title} </span>.${ext} ${size(n)}${icon}</a>`
  })
  return `          <article>
            <button hidden class="artwork" data-player="${id}" data-trigger="${trigger}"
              style="--tint:${color}" aria-label="${action}" title="${action}">
              <span aria-hidden="true"></span><svg class="touch" aria-hidden="true"><use href="#tap" /></svg>
            </button>
            <div class="card-heading">
              <h3>${title}</h3><span class="savings">${savings(hiveBytes, packBytes)}% smaller</span>
            </div>
            <p>${description}</p>
            <div class="files">
${links.join('\n')}
            </div>
          </article>`
}

function comparison([id, [title, alt, width, height, specs]]) {
  const scene = sizes[id]
  const max = Math.max(...Object.values(scene))
  const rows = Object.entries(formats).map(([ext, label]) => {
    const n = scene[ext]
    const attrs = download(`formats/${id}.${ext}`, n, `${title} ${label}`)
    return `                <a ${attrs}>
                  <span><span class="sr-only">Download ${title} </span>${icon}${label}</span>
                  <span class="bar"><b style="width:${(100 * n / max).toFixed(2)}%"></b></span>
                  <span class="size">${size(n)}</span>
                </a>`
  })
  return `          <div class="compare" data-format="${id}">
            <div class="formats">
              <h3>${title}</h3>
              <div class="preview">
                <img loading="lazy" src="/assets/${id}.webp" width="${width}" height="${height}" alt="${alt}" />
              </div>
              <p>${specs}</p>
            </div>
            <div class="comparison">
              <div class="chart-head"><b>Download a format</b><span>Size on disk</span></div>
              <div>
${rows.join('\n')}
              </div>
              <p class="difference">HivePack saves ${size(scene.hive - scene.hivepack)} (${savings(scene.hive, scene.hivepack)}%) over the editable JSON.</p>
            </div>
          </div>`
}

// Four headline numbers, each read from the file it describes.
function facts() {
  const player = gzipSync(readFileSync(file('players/runtime.js')), { level: 9 }).length
  const saved = samples.map(({ hiveBytes, packBytes }) => 100 * (1 - packBytes / hiveBytes))
  const zip = statSync(file('downloads/Hive-1.0.0-preview-macOS-arm64.zip')).size
  return [
    [(player / 1000).toFixed(1) + ' kB', 'for the shared web player, gzipped'],
    [Math.round(Math.min(...saved)) + '–' + Math.round(Math.max(...saved)) + '% smaller', 'as a HivePack than as project JSON'],
    [size(zip), 'for the whole Mac editor download'],
    ['0 uploads', 'because projects stay on your device'],
  ].map(([value, label]) => `          <p><b>${value}</b>${label}</p>`)
}

// Median CPU time of each player in the Pip Patrol game, from the published study.
function proof() {
  const { game, date } = JSON.parse(read('benchmarks/data/results.json'))
  const engines = [['hive', 'Hive'], ['webgl2', 'Rive WebGL2'], ['canvas-lite', 'Rive Canvas Lite']]
  const median = list => {
    const sorted = [...list].sort((a, b) => a - b), middle = sorted.length >> 1
    return sorted.length % 2 ? sorted[middle] : (sorted[middle - 1] + sorted[middle]) / 2
  }
  const rows = engines.map(([engine, label]) => {
    const runs = game.runs.filter(run => run.engine === engine).map(run => run.cpuMsPerSec)
    assert.ok(runs.length >= 3, 'Expected at least three game runs for ' + engine)
    return { label, runs: runs.length, value: median(runs) }
  })
  assert.ok(rows.every(row => row.runs === rows[0].runs), 'Each player needs the same number of game runs')
  const max = Math.max(...rows.map(row => row.value))
  const { chip } = game.environment, chrome = game.environment.chrome.split('.')[0]
  const day = new Date(date + 'T00:00:00Z').toLocaleDateString('en-GB', { day: 'numeric', month: 'long', year: 'numeric', timeZone: 'UTC' })
  return [
    ...rows.map(({ label, value }) => `              <p class="meter">
                <span>${label}</span>
                <span class="bar"><b style="width:${(100 * value / max).toFixed(2)}%"></b></span>
                <span class="size">${value.toFixed(0)} ms/s</span>
              </p>`),
    `              <p class="proof-note">
                Process CPU milliseconds per second while playing Pip Patrol. Lower is better. Median of ${rows[0].runs} runs
                each in Chrome ${chrome} on an ${chip}, ${day}. Single runs overlap, so treat small gaps with care.
                <a href="/benchmarks/expanded">See every run and the method</a>.
              </p>`,
  ]
}

assert.deepEqual(samples.map(({ id }) => id).sort(), [...scenes.keys()].sort())
assert.deepEqual(Object.keys(sizes).sort(), [...comparisons.keys()].sort())
const original = read('index.html')
let html = original
for (const [id, blocks] of [['facts', facts()], ['gallery', samples.map(card)], ['bars', [...comparisons].map(comparison)], ['proof', proof()]]) {
  const start = `<div id="${id}">`
  const end = `</div><!-- end ${id} -->`
  const from = html.indexOf(start)
  const to = html.indexOf(end)
  assert.ok(from !== -1 && from < to, 'Missing ' + id + ' markers')
  html = html.slice(0, from + start.length) + '\n' + blocks.join('\n') + '\n        ' + html.slice(to)
}
if (process.argv[2] === '--check') {
  assert.ok(html === original, 'Stale homepage. Run node Scripts/build-home.mjs and review web/index.html.')
} else {
  assert.equal(process.argv.length, 2, 'Usage: node Scripts/build-home.mjs [--check]')
  if (html !== original) writeFileSync(file('index.html'), html)
}
console.log('Verified homepage downloads for %d projects and %d format comparisons.', samples.length, comparisons.size)
