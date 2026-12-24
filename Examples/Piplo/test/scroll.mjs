// Run with Node 24 and Chrome from Examples/Piplo. This visits the public
// Duolingo homepage without credentials. No site content is stored.
import assert from 'node:assert/strict'
import { mkdirSync, readFileSync, readdirSync, writeFileSync } from 'node:fs'
import { createServer } from 'node:http'
import { cpus, release } from 'node:os'
import { extname, resolve } from 'node:path'
import { gzipSync } from 'node:zlib'
import { chromium } from 'playwright-core'
import { build } from 'vite'
import { render } from './render-scroll-report.mjs'

const smoke = process.argv.includes('--smoke')
const root = resolve(import.meta.dirname, '..')
const out = resolve(root, '../../.build/piplo-scroll', smoke ? 'smoke' : 'full')
const options = {
  viewport: { width: 1440, height: 900 }, deviceScaleFactor: 1,
  reducedMotion: 'no-preference', locale: 'en-US',
}
const protocol = { stops: 12, travelMs: smoke ? 225 : 600, restMs: smoke ? 300 : 800, warmupMs: 2500 }
const results = {
  environment: { chip: cpus()[0].model, os: process.platform, release: release(), node: process.version, ...options },
  protocol, references: { duolingo: 'https://www.duolingo.com/' }, runs: [], activity: {},
}
mkdirSync(out, { recursive: true })
const save = () => writeFileSync(resolve(out, 'results.json'), JSON.stringify(results, null, 2) + '\n')
const round = n => Math.round(n * 100) / 100

// Keep both production builds independent of the development and offline builds.
async function serve(name) {
  const dir = resolve(out, name)
  await build({
    root, configFile: false, logLevel: 'error', build: { outDir: dir, emptyOutDir: true },
    resolve: name === 'eager' ? { alias: { './useCharacter': resolve(root, 'test/eager.ts') } } : {},
  })
  const files = new Map()
  for (const path of ['/index.html', ...readdirSync(resolve(dir, 'assets')).map(f => '/assets/' + f)]) {
    const raw = readFileSync(dir + path)
    const ext = extname(path)
    const type = { '.html': 'text/html', '.js': 'text/javascript', '.css': 'text/css',
      '.svg': 'image/svg+xml', '.woff2': 'font/woff2' }[ext]
    const gzip = ext !== '.woff2'
    const bytes = gzip ? gzipSync(raw, { level: 9 }) : raw
    files.set(path, { bytes, headers: { 'Content-Type': type, 'Content-Length': bytes.length,
      'Cache-Control': 'no-store', ...(gzip ? { 'Content-Encoding': 'gzip' } : {}) } })
  }
  const server = createServer((req, res) => {
    const path = req.url.split('?')[0]
    const file = files.get(path === '/' ? '/index.html' : path)
    if (!file) return res.writeHead(404).end()
    res.writeHead(200, file.headers).end(file.bytes)
  })
  await new Promise(resolve => server.listen(0, '127.0.0.1', resolve))
  return { server, url: 'http://127.0.0.1:' + server.address().port + '/?tour' }
}

async function counters(browser, tab) {
  const { metrics } = await tab.send('Performance.getMetrics')
  const { processInfo } = await browser.send('SystemInfo.getProcessInfo')
  return { stamp: performance.now(), processInfo, data: Object.fromEntries(metrics.map(m => [m.name, m.value])) }
}

function costs(a, b) {
  const seconds = (b.stamp - a.stamp) / 1000
  const processes = b.processInfo.map(proc => ({
    type: proc.type, cpu: (proc.cpuTime - (a.processInfo.find(x => x.id === proc.id)?.cpuTime ?? 0)) * 1000 / seconds,
  }))
  const cpu = type => round(processes.reduce((sum, p) => sum + (!type || type === p.type ? p.cpu : 0), 0))
  const duration = key => round((b.data[key] - a.data[key]) * 1000 / seconds)
  return {
    seconds: round(seconds), cpuMsPerSec: cpu(), rendererCPU: cpu('renderer'), graphicsProcessCPU: cpu('GPU'),
    taskMsPerSec: duration('TaskDuration'), scriptMsPerSec: duration('ScriptDuration'),
    exited: a.processInfo.filter(p => !b.processInfo.some(proc => proc.id === p.id)).length,
  }
}

// Time-based input avoids shortening the route if a page drops callbacks.
async function scrollPage({ stops, travelMs, restMs }) {
  const times = [], positions = []
  const height = document.documentElement.scrollHeight
  const max = height - innerHeight
  const step = travelMs + restMs
  const finish = (stops - 1) * step + restMs
  await new Promise(done => {
    function tick(now) {
      times.push(now)
      const elapsed = now - times[0]
      const index = Math.min(stops - 1, Math.floor(elapsed / step))
      const into = elapsed - index * step
      if (positions.length === index) positions.push(scrollY)
      if (index < stops - 1 && into >= restMs) {
        const u = (into - restMs) / travelMs
        scrollTo({ top: max * (index + u * u * (3 - 2 * u)) / (stops - 1), behavior: 'instant' })
      } else if (into < restMs) {
        const target = Math.round(max * index / (stops - 1))
        if (Math.abs(scrollY - target) >= 1) scrollTo({ top: target, behavior: 'instant' })
      }
      if (elapsed >= finish) done()
      else requestAnimationFrame(tick)
    }
    requestAnimationFrame(tick)
  })
  return { height, finalHeight: document.documentElement.scrollHeight, end: scrollY, times, positions }
}

function timing({ height, finalHeight, end, times, positions }) {
  assert.ok(height > 6000 && Math.abs(end + options.viewport.height - finalHeight) < 3, 'Scroll missed footer')
  assert.equal(positions.length, protocol.stops)
  const gaps = times.slice(1).map((t, i) => t - times[i]).sort((a, b) => a - b)
  return {
    height, finalHeight, end, positions: positions.map(Math.round),
    hz: round(gaps.length * 1000 / (times.at(-1) - times[0])),
    gapP95: round(gaps[Math.ceil(gaps.length * .95) - 1]), worst: round(gaps.at(-1)),
    intervals: gaps.length, over25: gaps.filter(dt => dt > 25).length, over50: gaps.filter(dt => dt > 50).length,
  }
}

// Outside the timed run, verify motion at every stop. Count the public page's
// changing SVG roots and Piplo's canvas clears / explicit SVG clock writes.
async function activity({ remote, stops }) {
  const wait = ms => new Promise(resolve => setTimeout(resolve, ms))
  const visible = el => {
    const r = el.getBoundingClientRect()
    return r.width > 80 && r.height > 80 && r.top < innerHeight && r.bottom > 0 && r.left < innerWidth && r.right > 0
  }
  const changed = new Set()
  if (!remote) {
    for (const [prototype, key] of [[CanvasRenderingContext2D.prototype, 'clearRect'], [SVGSVGElement.prototype, 'setCurrentTime']]) {
      const original = prototype[key]
      prototype[key] = function (...args) {
        const actor = (this.canvas ?? this).getRootNode().host?.closest('[data-hive]')
        if (actor) changed.add(actor)
        return original.apply(this, args)
      }
    }
  }
  const rows = []
  for (let i = 0; i < stops; i++) {
    scrollTo({ top: (document.documentElement.scrollHeight - innerHeight) * i / (stops - 1), behavior: 'instant' })
    await wait(450)
    changed.clear()
    const art = [...document.querySelectorAll(remote ? 'svg' : '[data-hive]')].filter(visible)
    const observers = remote ? art.map(el => {
      const observer = new MutationObserver(() => changed.add(el))
      observer.observe(el, { subtree: true, attributes: true, childList: true })
      return observer
    }) : []
    await wait(420)
    observers.forEach(o => o.disconnect())
    rows.push({
      y: Math.round(scrollY), visible: art.length, changed: art.filter(el => changed.has(el)).length,
      ...(remote ? {} : { offscreen: [...changed].filter(el => !visible(el)).length }),
      activeTop: art.filter(el => changed.has(el)).map(el => Math.round(el.getBoundingClientRect().top + scrollY)),
    })
  }
  return rows
}

async function trial(variant, url, roundNumber) {
  const browser = await chromium.launch({ channel: 'chrome', headless: true })
  const remote = variant === 'duolingo'
  try {
    results.environment.chrome = browser.version()
    const client = await browser.newBrowserCDPSession()
    const page = await browser.newPage(options)
    const tab = await page.context().newCDPSession(page)
    await tab.send('Performance.enable')
    await tab.send('Network.enable')
    let bytes = 0, requests = 0, errors = 0
    tab.on('Network.loadingFinished', ({ encodedDataLength: length }) => {
      if (length > 0) { bytes += length; requests++ }
    })
    page.on('pageerror', () => errors++)
    const response = await page.goto(url, { waitUntil: 'domcontentloaded', timeout: 30000 })
    assert.equal(response.status(), 200)
    if (remote) {
      await page.waitForFunction(() => [...document.querySelectorAll('svg')].some(el => {
        const r = el.getBoundingClientRect()
        return r.top > 0 && r.bottom < innerHeight && r.width >= 200 && el.querySelectorAll('*').length > 200
      }))
    } else {
      await page.locator('[data-scene="hello"] [data-hive] :is(svg, canvas)').first().waitFor()
      if (variant === 'eager') {
        await page.waitForFunction(() => [...document.querySelectorAll('[data-hive]')]
          .every(actor => actor.querySelector('.stage > div')))
      }
      const mounted = await page.locator('[data-hive] :is(canvas, svg)').count()
      const actors = await page.locator('[data-hive]').count()
      assert.ok(actors >= 10 && (variant === 'eager' ? mounted === actors : mounted < actors))
    }
    await page.evaluate(() => document.fonts.ready)
    await page.waitForTimeout(protocol.warmupMs)
    if (roundNumber === 0) {
      const rows = await page.evaluate(activity, { remote, stops: protocol.stops })
      assert.ok(rows.some(r => r.changed > 0))
      if (variant === 'piplo') assert.ok(rows.every(r => r.offscreen === 0))
      if (variant === 'eager') assert.ok(rows.some(r => r.offscreen > 0))
      results.activity[variant] = rows
      console.log('Activity check', variant, rows.filter(r => r.changed).length, 'active stops')
    } else {
      const start = await counters(client, tab)
      const scroll = await page.evaluate(scrollPage, protocol)
      const end = await counters(client, tab)
      const row = { round: roundNumber, variant, ...costs(start, end), ...timing(scroll), bytes, requests, errors }
      results.runs.push(row)
      console.log(roundNumber, variant, row.height, 'px', row.cpuMsPerSec, 'CPU ms/s', row.hz, 'Hz', row.over25, 'long gaps')
    }
    save()
  } finally {
    await browser.close()
  }
}

const urls = { ...results.references }
const servers = []
try {
  for (const name of ['piplo', 'eager']) {
    const { server, url } = await serve(name)
    servers.push(server)
    urls[name] = url
  }
  const orders = [['piplo', 'duolingo', 'eager'], ['eager', 'piplo', 'duolingo'], ['duolingo', 'eager', 'piplo']]
  for (const [i, order] of orders.entries()) {
    for (const name of order) await trial(name, urls[name], i + 1)
    if (smoke) break
  }
  for (const name of orders[0]) await trial(name, urls[name], 0)
  console.log(resolve(out, 'results.json'))
  render(resolve(out, 'results.json'))
} finally {
  for (const server of servers) server.close()
}
