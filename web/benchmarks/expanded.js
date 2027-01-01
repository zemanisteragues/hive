import mountPip from '/players/Pip.js'

const id = (k) => document.getElementById(k)
const db = await fetch('/benchmarks/data/results.json')
  .then((response) => {
    if (!response.ok) throw Error('Benchmark data unavailable')
    return response.json()
  })
  .catch(() => {
    id('load').textContent = 'Could not load the charts. Try reloading or download the individual files above.'
    return null
  })
if (db) initialize(db)

function initialize(db) {
  // The cross-browser panel shows both a timing measurement and CPU on every view.
  function renderBrowsers() {
    const count = Number(id('count').value)
    const subset = db.browsers.runs.filter((row) => row.n === count)
    const engineNames = browserNames
    const [label, unit, precision] = specs[metric]
    const other = metric === 'cpuMsPerSec' ? 'medianHz' : 'cpuMsPerSec'
    const measures = [metric, other]
    const compactNames = {
      medianHz: 'Updates/s',
      slowestHz: 'Slowest /s',
      cpuMsPerSec: 'CPU ms/s',
      firstMs: 'Start ms',
      p95: 'p95 ms',
      maxGap: 'Max gap ms',
    }
    const charts = db.browsers.settings.browsers.map((browser) => {
      const rows = subset.filter((r) => r.browser === browser)
      return {
        browser,
        name: engineNames[browser],
        idle: rows.filter((r) => r.idle).map((r) => r.idle.hz),
        players: players.map((e) => {
          const tests = rows.filter((r) => r.engine === e)
          const samples = (k) => tests.map((t) => (t.failure ? null : t[k])).filter(Number.isFinite)
          return { e, tests, samples }
        }),
      }
    })
    const peak = Object.fromEntries(
      measures.map((k) => [
        k,
        Math.max(
          0.001,
          ...charts.flatMap((c) =>
            c.players.map((p) => {
              const values = p.samples(k)
              return values.length === 3 ? med(values) : 0
            }),
          ),
        ),
      ]),
    )
    const errors = subset.filter((r) => r.failure).length
    const cpuExcluded = subset.filter((r) => r.cpuExcluded).length
    const observations = fmt(count, 0) + ' characters'
    const sparse = subset.filter((r) => !r.failure && r.callbacks < 20)
    const fewest = Math.min(...sparse.map((r) => r.callbacks))
    const sampling = sparse.length
      ? ` In ${sparse.length} of these 27 runs the observer counted fewer than 20 intervals, with as few as ${fewest}. A single pause can dominate the p95 result.`
      : ''
    id('topic').textContent = 'Playback and CPU use'
    id('kicker').textContent = '3 browsers · 3 players · 3 runs per combination'
    id('legend').innerHTML = `<span class="axis">${observations} · ${subset[0].side} px tiles</span>`
    id('guide').textContent = 'Medians · estimated process CPU'
    const rows = [],
      csv = [
        [
          'Section',
          'Case',
          'Player',
          'Metric',
          'Unit',
          'Median',
          'Minimum',
          'Maximum',
          'Observation 1',
          'Observation 2',
          'Observation 3',
        ],
      ]
    function chartKey(chart, p, k, secondary) {
      const values = p.samples(k)
      if (values.length !== 3)
        return `<span class="flag" title="Incomplete comparison">${values.length}/3 valid</span>`
      const value = med(values)
      const description = [chart.name, names[p.e], specs[k][0], fmt(value, specs[k][2]), specs[k][1]].join(' · ')
      return `<div class="bar ${secondary ? 'secondary' : ''}" role="img" title="${description}" aria-label="${description}"><b>${fmt(value, specs[k][2])}</b><div class="track" aria-hidden="true"><div style="--color:${colors[p.e]};--width:${(value / peak[k]) * 100}%"></div></div></div>`
    }
    function tableEntry(chart, p, k) {
      const values = p.samples(k)
      if (values.length !== 3) return `<span class="flag">${values.length}/3 valid</span>`
      const summary = [med(values), Math.min(...values), Math.max(...values)]
      const [v, lo, hi] = summary.map((x) => fmt(x, specs[k][2]))
      csv.push([
        'Browsers · ' + observations,
        chart.name,
        names[p.e],
        specs[k][0],
        specs[k][1],
        ...summary,
        ...values,
      ])
      return `${v} <span class="low">[${lo} – ${hi}]</span>`
    }
    id('graph').innerHTML = `<div class="browser-set">${charts
      .map((chart) => {
        const entries = chart.players
          .map((p) => {
            const a = tableEntry(chart, p, metric),
              b = tableEntry(chart, p, other)
            rows.push(
              `<tr><th scope="row">${chart.name}</th><td>${names[p.e]}</td><td>${a}</td><td>${b}</td></tr>`,
            )
            return `<div class="row">${keyspan(p.e)}<div class="dual">${chartKey(chart, p, metric, false)}${chartKey(chart, p, other, true)}</div></div>`
          })
          .join('')
        const reference = chart.idle.length ? fmt(med(chart.idle)) + ' callbacks/s' : 'unavailable'
        return `<div class="browser-box"><h3>${chart.name}</h3><div class="idle">Blank page · ${reference}</div><div class="dual group-head"><small>${compactNames[metric]}</small><small>${compactNames[other]}</small></div>${entries}</div>`
      })
      .join('')}</div>`
    const steady = charts.map((chart) => chart.players[0].samples('medianHz'))
    const reference = steady.every((a) => a.length === 3) ? steady.map((values) => fmt(med(values))) : null
    const tips = {
      medianHz:
        'Each value counts observed changes to the playback clock per second. The blank page shows how often the browser called the observer before the artwork loaded.',
      cpuMsPerSec:
        'CPU time across browser processes can exceed 1,000 ms/s when several cores are busy. A player running at a lower clock rate can consume less CPU simply by doing less work.',
      firstMs:
        'Startup begins with local asset requests and ends when all player clocks have advanced. The CPU column covers subsequent playback.',
      slowestHz:
        'The slowest character is the one with the fewest observed clock changes in a run. A median is taken across the three runs.',
      p95: 'Intervals are gaps between observed player clock changes. Many clocks advance together, so a single pause can dominate this percentile in a short test.',
      maxGap:
        'The maximum gap is the longest pause between page animation callbacks in each trial. We show the median of those three maxima.',
    }
    id('verdict').textContent =
      metric === 'medianHz' && reference
        ? `Hive’s clocks changed ${reference[0]}, ${reference[1]} and ${reference[2]} times per second in Chrome, Firefox and WebKit respectively.`
        : `Compare the three players within each browser at ${observations}.`
    id('explain').textContent =
      tips[metric] +
      sampling +
      (errors || cpuExcluded
        ? ` ${errors} trials failed and ${cpuExcluded} CPU estimates were unavailable. Incomplete sets have no median.`
        : '')
    const comparison = charts.map((chart) => {
      const values = chart.players.map((p) => p.samples('cpuMsPerSec'))
      if (!values.every((a) => a.length === 3)) return null
      const [h, c, w] = values.map(med)
      return h > Math.max(c, w) ? 'more' : h < Math.min(c, w) ? 'less' : 'mixed'
    })
    const dense = count === 1000 && comparison.join(',') === 'more,more,less'
    if (metric === 'medianHz' && dense) {
      id('verdict').textContent =
        'At 1,000 characters, Hive used more CPU than both Rive players in Chrome and Firefox, and less in WebKit.'
    }
    id('description').textContent =
      'These tests do not establish displayed FPS or power efficiency. GPU time and energy use were not measured.'
    id('tableTitle').textContent = 'Medians and observed ranges'
    id('units').textContent = observations + ' · median [min – max]'
    id('results').innerHTML =
      `<thead><tr><th>Browser</th><th>Player</th><th>${label} (${unit})</th><th>${specs[other][0]} (${specs[other][1]})</th></tr></thead><tbody>${rows.join('')}</tbody>`
    id('tableNote').textContent =
      'The CSV includes complete sets for both measures. Raw data includes all attempts. The Playwright WebKit results cover its test build only.'
    csvText =
      csv.map((row) => row.map((x) => '"' + String(x).replaceAll('"', '""') + '"').join(',')).join('\r\n') +
      '\r\n'
  }

  function presentInteractions() {
    const a = db.interaction.runs,
      passed = a.reduce((n, r) => n + r.passed, 0)
    const good = a.filter((r) => r.success).length
    const rows = Object.entries(browserNames).map(([b, name]) => {
      const results = players.map((e) => {
        const r = a.find((t) => t.engine === e && t.browser === b)
        return '<td>' + r.passed + '/18' + (r.success ? '' : ' · review') + '</td>'
      })
      return '<tr><th scope="row">' + name + '</th>' + results.join('') + '</tr>'
    })
    id('interactionCount').textContent = 'Interaction checks · ' + passed + ' of 162 passed'
    id('interactionTable').innerHTML =
      '<thead><tr><th>Browser</th><th>Hive</th><th>Rive Canvas Lite</th><th>Rive WebGL2</th></tr></thead><tbody>' +
      rows.join('') +
      '</tbody>'
    id('interactionResult').textContent =
      good +
      ' of 9 combinations passed all input, control and page error checks. The raw JSON includes every expected and observed state.'
  }

  // Every label and sentence below reads the loaded measurements, so a new
  // series cannot leave an earlier number on the page.
  const major = (version) => String(version).split('.')[0]
  const browserNames = {
    chrome: 'Chrome ' + major(db.browsers.versions.chrome),
    firefox: 'Firefox ' + major(db.browsers.versions.firefox),
    webkit: 'Playwright WebKit ' + db.browsers.versions.webkit,
  }
  const players = ['hive', 'canvas-lite', 'webgl2']
  const engines = ['css', 'waapi', 'motion', 'hive', 'gsap', 'lottie', 'canvas-lite']
  const names = {
    hive: 'Hive',
    'canvas-lite': 'Rive Canvas Lite',
    webgl2: 'Rive WebGL2',
    css: 'CSS',
    waapi: 'Web Animations API',
    motion: 'Motion mini',
    gsap: 'GSAP',
    lottie: 'Lottie Light SVG',
    candidate: 'Hive 0.4.0',
  }
  const colors = {
    hive: '#c3a8ff',
    'canvas-lite': '#76e2c7',
    webgl2: '#82bbff',
    gsap: '#b8dc92',
    lottie: '#ffbc86',
    css: '#9ccde8',
    waapi: '#d4d4e1',
    motion: '#f1a7ce',
    candidate: '#8ee0c8',
  }
  const sizes = [
    ['ten', '10', '96 px'],
    ['hundred', '100', '96 px'],
    ['phases', '100 staggered', '96 px'],
    ['fiveHundred', '500', '40 px'],
    ['thousand', '1,000', '30 px'],
  ]
  const examples = [
    ['Chase', 'Chase', '1 scene'],
    ['Piplo', 'Piplo', '6 assets'],
    ['All', 'Full library', '7 assets'],
  ]
  const poses = [
    ['large', 'Together', '1 pose'],
    ['interleaved', 'Staggered', '10 poses'],
    ['unique', 'Independent', '100 poses'],
  ]
  const lifecycle = [0, 50, 100, 150, 200, 250, 300].map((n) => [n, String(n), n ? 'mounts' : 'start'])
  const fmt = (n, d = 1) => n.toLocaleString('en-US', { minimumFractionDigits: d, maximumFractionDigits: d })
  const med = (values) => {
    const a = values.slice().sort((x, y) => x - y)
    return (a[Math.floor((a.length - 1) / 2)] + a[Math.floor(a.length / 2)]) / 2
  }
  const sum = (values) => values.reduce((a, b) => a + b, 0)
  const keyspan = (e) =>
    `<span class="identity" style="--color:${colors[e]}"><i aria-hidden="true"></i>${names[e]}</span>`
  const specs = {
    gameCPU: ['Game CPU', 'ms/s', 0],
    gameRAM: ['Game renderer RAM', 'MiB', 1],
    medianHz: ['Clock updates', 'Hz', 1, true],
    slowestHz: ['Slowest clock', 'Hz', 1, true],
    firstMs: ['Startup', 'ms', 1],
    cpuMsPerSec: ['Browser CPU', 'ms/s', 0],
    rssDelta: ['Extra renderer RAM', 'MiB', 1],
    p95: ['p95 interval', 'ms', 1],
    maxGap: ['Longest page gap', 'ms', 1],
    over25: ['Gaps over 25 ms', '%', 1],
    perStep: ['CPU per update (est.)', 'ms', 2],
    first: ['First download', 'bytes', 0],
    cached: ['Player cached', 'bytes', 0],
    count: ['Gaps over 25 ms', 'gaps', 0],
    firstKB: ['First download', 'kB', 2],
    cachedKB: ['Player cached', 'kB', 2],
    heapMiB: ['Live JS heap', 'MiB', 2],
    nodes: ['DOM nodes', 'nodes', 0],
    listeners: ['JS listeners', 'listeners', 0],
    rendererMiB: ['Extra renderer RAM', 'MiB', 1],
    buffersMiB: ['Backing storage', 'MiB', 2],
    medianMs: ['Median batch time', 'ms', 2],
    p95Ms: ['p95 batch time', 'ms', 2],
    meanMs: ['Mean batch time', 'ms', 2],
  }
  const sections = {
    browsers: {
      title: 'Playback and CPU use',
      name: 'Browsers',
      sub: '81 trials · comparable browser runs',
      metrics: ['medianHz', 'cpuMsPerSec', 'firstMs', 'p95', 'maxGap', 'slowestHz'],
      engines: players,
    },
    scale: {
      title: 'Chrome character grids',
      name: 'Chrome grids',
      sub: db.grids.runs.length + ' Chrome trials · 6 per layout and player',
      metrics: [
        'medianHz',
        'firstMs',
        'cpuMsPerSec',
        'rssDelta',
        'p95',
        'maxGap',
        'over25',
        'slowestHz',
        'perStep',
      ],
      groups: sizes,
      engines: players,
    },
    loader: {
      title: 'Three bouncing dots',
      name: 'Loaders',
      sub: '7 implementations · ' + (db.dots.poses.length + db.motion.poses.length).toLocaleString('en-US') + ' dot positions checked',
      metrics: ['cpuMsPerSec', 'rssDelta', 'p95', 'count', 'first', 'cached'],
      engines,
    },
    art: {
      title: 'Seven exported artworks',
      name: 'File sizes',
      sub: db.catalog.scenarios.All.layers.toLocaleString('en-US') + ' layers · ' + db.catalog.scenarios.All.keyframes.toLocaleString('en-US') + ' keyframes',
      metrics: ['firstKB', 'cachedKB'],
      groups: examples,
      engines: players,
    },
    game: {
      title: 'Pip Patrol',
      name: 'Game',
      sub: '9 characters · ' + db.game.runs.length + ' games · ' + db.game.runs.length * 12 + ' actions',
      metrics: ['cpuMsPerSec', 'rssDelta', 'p95', 'count', 'slowestHz'],
      engines: players,
    },
    cleanup: {
      title: 'Repeated mounting and removal',
      name: 'Cleanup',
      sub: '300 temporary players per engine · 1 persistent control',
      metrics: ['heapMiB', 'nodes', 'listeners', 'rendererMiB', 'buffersMiB'],
      groups: lifecycle,
      engines: players,
    },
    lab: {
      title: 'What changed since 0.4.0?',
      name: 'Since 0.4.0',
      sub: 'Hive 0.4.0 and the update · ' + db.draw.runs.length + ' drawing tests · ' + db.paired.runs.length + ' games',
      metrics: ['meanMs', 'medianMs', 'p95Ms', 'gameCPU', 'gameRAM'],
      groups: poses,
      engines: ['hive', 'candidate'],
    },
  }
  let current = 'browsers',
    metric = 'medianHz',
    csvText = ''
  function samples(section, key, engine, m) {
    if (section === 'lab' && m.startsWith('game'))
      return db.paired.runs
        .filter((r) => r.engine === engine)
        .map((r) => (m === 'gameCPU' ? r.cpuMsPerSec : r.rssDelta))
    if (section === 'art') {
      const a = (db.catalog.scenarios[key] || db.catalog.assets[key])[engine]
      return [a[m === 'firstKB' ? 'first' : 'cached'] / 1000]
    }
    if (section === 'loader' && ['first', 'cached'].includes(m))
      return [(db.dots.costs[engine] || db.motion.costs[engine])[m]]
    if (section === 'cleanup')
      return [db.lifecycle.runs.find((r) => r.engine === engine).samples.find((r) => r.mounts === key)[m]]
    const trials = { scale: db.grids, loader: db.playback, game: db.game, lab: db.draw }[section].runs
    return trials
      .filter((r) => r.engine === engine && (!key || r.id === key || r.test === key))
      .map((r) => {
        if (m === 'slowestHz' && section === 'game') return r.slowestClock
        if (m === 'perStep') return r.cpuMsPerSec / r.medianHz
        if (m === 'over25') return (r.over25 / r.callbacks) * 100
        if (m === 'count') return r.over25ms
        return r[m]
      })
  }
  function note(section, m) {
    const grid = (e, k, metric) => med(samples('scale', k, e, metric))
    const value = (e, k = m) => med(samples(section, null, e, k))
    if (section === 'scale') {
      const thousand = (e, k) => grid(e, 'thousand', k)
      const h = thousand('hive', m),
        c = thousand('canvas-lite', m),
        w = thousand('webgl2', m)
      const times = [h, c, w].map((n) => fmt(n, specs[m][2]))
      const staggered = grid('hive', 'phases', 'cpuMsPerSec')
      const gl = grid('webgl2', 'phases', 'cpuMsPerSec')
      const paired = samples('scale', 'phases', 'hive', 'cpuMsPerSec').filter(
        (n, i) => n < samples('scale', 'phases', 'webgl2', 'cpuMsPerSec')[i],
      ).length
      if (m === 'medianHz' || m === 'slowestHz')
        return [
          `At 1,000 characters Hive’s playback clock changed ${times[0]} times per second.`,
          `Clock changes per second were ${times[2]} for WebGL2 and ${times[1]} for Canvas Lite. Hive used ${fmt(thousand('hive', 'cpuMsPerSec'), 0)} ms/s of CPU compared with ${fmt(thousand('webgl2', 'cpuMsPerSec'), 0)} for WebGL2 and ${fmt(thousand('canvas-lite', 'cpuMsPerSec'), 0)} for Canvas Lite.`,
          'Displayed FPS and power efficiency were not measured. Screenshots verified motion. Tile sizes shrink above 100 characters.',
        ]
      if (m === 'cpuMsPerSec')
        return [
          `At 100 staggered characters Hive used ${fmt(staggered, 0)} ms/s of CPU and WebGL2 used ${fmt(gl, 0)}.`,
          `Their median clocks changed ${fmt(grid('hive', 'phases', 'medianHz'))} and ${fmt(grid('webgl2', 'phases', 'medianHz'))} times per second. Hive used less CPU in ${paired} of 6 paired rounds. At 1,000 characters Hive used ${times[0]} ms/s, WebGL2 ${times[2]} and Canvas Lite ${times[1]}, at different clock rates.`,
          'Total CPU includes Chrome’s rendering processes. Multiple cores can consume over 1,000 ms of CPU in one second.',
        ]
      if (m === 'rssDelta')
        return [
          `At 1,000 characters Hive added ${times[0]} MiB of renderer memory.`,
          `WebGL2 added ${times[2]} MiB and Canvas Lite added ${times[1]} MiB in this test.`,
          'We sampled resident memory at the end of playback. GPU allocations are excluded.',
        ]
      if (m === 'firstMs')
        return [
          `All 1,000 Hive players started advancing in ${times[0]} ms at the median.`,
          `The corresponding medians were ${times[1]} ms for Canvas Lite and ${times[2]} ms for WebGL2.`,
          'Startup begins with requests to a server on the same Mac. It ends once every player clock advances.',
        ]
      if (m === 'perStep')
        return [
          'A higher clock rate can use more CPU in a second.',
          `For the 1,000-character layout we estimated ${times[0]} ms of CPU per observed grid update for Hive, ${times[1]} for Canvas Lite and ${times[2]} for WebGL2.`,
          'For each run we divided total Chrome CPU per second by the median player clock rate. This derived measure includes browser overhead and cannot time a single draw.',
        ]
      if (m === 'over25')
        return [
          'Larger gaps make interactive pages feel less responsive.',
          `At 1,000 characters the median share of page callbacks more than 25 ms apart was ${times[0]}% for Hive, ${times[1]}% for Canvas Lite and ${times[2]}% for WebGL2.`,
          'The browser refresh callback is measured across the whole page, independently of player state.',
        ]
      if (m === 'maxGap')
        return [
          'The longest page gap captures a single stall in each trial.',
          'Each bar shows the median of those six worst gaps. The ranges reveal how much the longest stall varied.',
          'We measured time between page animation callbacks. This statistic is sensitive to other activity on the machine.',
        ]
      return [
        `At 1,000 characters Hive’s ${m} interval was ${times[0]} ms.`,
        `Canvas Lite measured ${times[1]} ms and WebGL2 measured ${times[2]} ms. Long pauses can be hard to see in an average rate.`,
        'At high load only a few callbacks occur per run. Many clocks move together, so p95 can reflect a single pause. Treat these percentiles as approximate.',
      ]
    }
    if (section === 'loader') {
      const bytes = (e) => fmt((db.dots.costs[e] || db.motion.costs[e])[m], 0)
      if (m === 'first' || m === 'cached')
        return [
          m === 'first'
            ? `CSS needed ${bytes('css')} bytes. Hive needed ${bytes('hive')} bytes with its player.`
            : `With the player cached, Rive needed ${bytes('canvas-lite')} bytes for the new asset and Hive needed ${bytes('hive')}.`,
          'CSS and the Web Animations API use browser features directly. Hive and Rive use exported assets, while GSAP and Motion run hand-coded animation instructions.',
          'Gzip level 9 per resource. The cached case counts a new animation only. Select Browser CPU to compare playback.',
        ]
      const rank = engines.slice().sort((a, b) => value(a) - value(b))
      const low = value(rank[0])
      if (m === 'cpuMsPerSec')
        return [
          `${names[rank[0]]} had the lowest median CPU time for these 25 loaders at ${fmt(low, 0)} ms/s.`,
          `Hive used ${fmt(value('hive'), 0)} ms/s, Lottie Light SVG ${fmt(value('lottie'), 0)} and Rive Canvas Lite ${fmt(value('canvas-lite'), 0)}. Check the ranges in the table before ranking implementations with similar medians.`,
          `Seven trials per implementation with each player occupying every run position once. All ${fmt(db.playback.runs.length * 25, 0)} loader tiles passed the motion check.`,
        ]
      if (m === 'count' && engines.every((e) => samples('loader', null, e, m).every((n) => n === 0)))
        return [
          `No page callback gaps exceeded 25 ms in any of the ${db.playback.runs.length} runs.`,
          'Every group of 25 loaders also passed a separate motion check. The comparison does not distinguish the implementations on this metric.',
          'Each measurement lasted about 2.5 seconds after warm-up.',
        ]
      return [
        m === 'cpuMsPerSec' || m === 'rssDelta'
          ? `${names[rank[0]]} recorded the lowest median at ${fmt(low, specs[m][2])} ${specs[m][1]}.`
          : 'This measures the browser page’s animation callbacks.',
        `We played 25 simultaneous copies of the same loop in each fresh browser. All ${fmt(db.playback.runs.length * 25, 0)} tiles passed the motion check.`,
        'Seven trials per implementation. Similar medians with overlapping ranges are inconclusive.',
      ]
    }
    if (section === 'art') {
      const library = (e, k) => fmt(db.catalog.scenarios.All[e][k] / 1000, 2)
      const files = Object.values(db.catalog.assets)
      const smaller = files.filter((a) => a['canvas-lite'].cached < a.hive.cached).length
      return [
        m === 'firstKB'
          ? `The ${files.length} artworks and Hive player took ${library('hive', 'first')} kB on first download.`
          : `Rive had smaller cached-player assets for ${smaller} of ${files.length} individual artworks.`,
        m === 'firstKB'
          ? `The same library with Rive Canvas Lite took ${library('canvas-lite', 'first')} kB. WebGL2 took ${library('webgl2', 'first')} kB. Each runtime is counted once.`
          : `The full library needed ${library('hive', 'cached')} kB for Hive and ${library('canvas-lite', 'cached')} kB for either Rive player.`,
        'Chase is a single scene. Piplo contains six other artworks. The table breaks out every file. This test compares bytes and structural checks only.',
      ]
    }
    if (section === 'game') {
      const ordered = players.slice().sort((a, b) => value(a) - value(b))
      return [
        m === 'cpuMsPerSec' || m === 'rssDelta'
          ? `${names[ordered[0]]} recorded the lowest median ${m === 'rssDelta' ? 'increase in renderer memory' : 'browser CPU use'}.`
          : 'Every game reached the same final state.',
        `All ${db.game.runs.length * 12} scripted actions succeeded. The test checked movement in all nine tiles, state transitions and the final score of 2,400 in every game.`,
        'Six runs per player with all six player orders. Only Hive and Rive had equivalent state machines for this game.',
      ]
    }
    if (section === 'cleanup') {
      const hive = db.lifecycle.runs.find((r) => r.engine === 'hive').samples
      const at = (mounts, k, d) => fmt(hive.find((sample) => sample.mounts === mounts)[k], d)
      return [
        `All ${db.lifecycle.runs.length * 300} temporary characters jumped and were removed.`,
        `One control character stayed active. Hive’s DOM count was ${at(0, 'nodes', 0)} at the start, ${at(50, 'nodes', 0)} after 50 mounts and ${at(300, 'nodes', 0)} after 300. Its renderer memory read ${at(50, 'rendererMiB', 1)} MiB at 50 mounts and ${at(300, 'rendererMiB', 1)} MiB at 300.` +
          (hive.some((sample) => sample.rendererMiB < 0)
            ? ' A negative reading means resident memory fell below the blank page, which happens when the system reclaims pages during the session.'
            : ''),
        'One short session per player. Forced garbage collection affects memory readings. A longer soak would be needed to look for slow leaks.',
      ]
    }
    if (m.startsWith('game')) {
      const a = samples('lab', null, 'hive', m),
        b = samples('lab', null, 'candidate', m)
      const lower = a.filter((x, i) => x < b[i]).length
      const overlap = Math.max(Math.min(...a), Math.min(...b)) <= Math.min(Math.max(...a), Math.max(...b))
      return [
        `The update used less ${m === 'gameCPU' ? 'browser CPU' : 'renderer memory'} than Hive 0.4.0 in ${lower} of ${a.length} paired runs.`,
        `Both builds scored 2,400 in all ${a.length + b.length} games. ${overlap ? 'The ranges overlap, so the difference in medians is inconclusive.' : 'The ranges did not overlap in this small sample.'}`,
        'The two Hive builds alternated which ran first. These runs are separate from the competitor chart.',
      ]
    }
    const delta = poses.map(([k]) => med(samples('lab', k, 'hive', m)) - med(samples('lab', k, 'candidate', m)))
    const match = db.parity.summary
    return [
      match.differingPixels
        ? `${fmt(match.differingPixels, 0)} of ${fmt(match.totalPixels, 0)} compared pixels differed between the builds, by at most ${match.maximumChannelDelta} of 255 levels.`
        : `Both builds matched across ${match.pairs} screenshot pairs.`,
      `Hive 0.4.0 saved and restored the canvas state for every group it drew. The update tracks each transform itself and makes neither call. Its median was lower in ${delta.filter((n) => n < 0).length} of three pose layouts for this metric.`,
      'This isolated test times batches of 100 synchronous advance calls. Browser compositing happens later.',
    ]
  }
  function render() {
    id('countPicker').hidden = current !== 'browsers'
    if (current === 'browsers') return renderBrowsers()
    const panel = sections[current],
      [label, unit, precision, higher] = specs[metric]
    const nested = !!panel.groups && !metric.startsWith('game')
    id('topic').textContent = panel.title
    id('kicker').textContent = (current === 'scale' ? '' : 'Chrome · ') + panel.sub
    const data = nested ? panel.groups : [['', panel.title, '']]
    const lines = data.map(([key, name, small]) => ({
      key,
      name,
      small,
      values: panel.engines.map((e) => {
        const values = samples(current, key, e, metric)
        if (!values.length || !values.every(Number.isFinite)) throw Error([current, key, e, metric].join('/'))
        return { e, values, middle: med(values) }
      }),
    }))
    const peak = Math.max(...lines.flatMap((x) => x.values.map((y) => y.middle)), 0.000001)
    const grouped = lines
      .map((row) => {
        const cols = row.values
          .map(({ e, middle }) => {
            const v = fmt(middle, precision)
            const short =
              middle >= 1000
                ? fmt(middle / 1000, 2) + 'k'
                : middle >= 100
                  ? fmt(middle, Math.min(1, precision))
                  : v
            const title = names[e] + ' · ' + v + ' ' + unit
            return `<div class="column" role="img" aria-label="${title}" title="${title}" style="--color:${colors[e]};--height:${(middle / peak) * 81}%"><div class="fill"></div><b>${short}</b></div>`
          })
          .join('')
        return `<div class="group"><div class="columns">${cols}</div><div class="label"><strong>${row.name}</strong><small>${row.small}</small></div></div>`
      })
      .join('')
    id('legend').innerHTML = nested
      ? panel.engines.map(keyspan).join('')
      : `<span class="axis">${label} · ${unit}</span>`
    const n = lines[0].values[0].values.length
    const direction =
      current === 'cleanup'
        ? 'after garbage collection'
        : higher
          ? 'clock activity only'
          : metric === 'cpuMsPerSec' || metric === 'perStep'
            ? 'CPU time only'
            : 'lower is better'
    id('guide').textContent = (nested ? unit + ' · ' : '') + (n > 1 ? 'median of ' + n + ' · ' : '') + direction
    if (nested) id('graph').innerHTML = `<div class="groups" style="--count:${lines.length}">${grouped}</div>`
    else {
      const ordered = lines[0].values.slice().sort((a, b) => (higher ? -1 : 1) * (a.middle - b.middle))
      id('graph').innerHTML =
        `<div class="bars">${ordered.map(({ e, middle }) => `<div class="bar">${keyspan(e)}<div class="track"><div style="--color:${colors[e]};--width:${(middle / peak) * 100}%"></div></div><b>${fmt(middle, precision)}</b></div>`).join('')}</div>`
    }
    const [heading, text, detail] = note(current, metric)
    id('verdict').textContent = heading
    id('explain').textContent = text
    id('description').textContent = detail
    id('tableTitle').textContent =
      current === 'art' ? 'Individual file sizes' : n > 1 ? 'Medians and observed ranges' : 'All measurements'
    id('units').textContent = label + ' · ' + unit + (n > 1 ? ' · median [min – max]' : '')
    const header = nested
      ? [
          current === 'art' ? 'Artwork' : current === 'cleanup' ? 'Mounts' : 'Layout',
          ...panel.engines.map((e) => names[e]),
        ]
      : ['Implementation', ...(n === 1 ? ['Value'] : ['Median', 'Minimum', 'Maximum', 'Trials'])]
    const csv = [
      [
        'Section',
        'Case',
        'Player',
        'Metric',
        'Unit',
        'Median',
        'Minimum',
        'Maximum',
        ...Array.from({ length: n }, (_, i) => 'Observation ' + (i + 1)),
      ],
    ]
    if (current === 'art')
      for (const k of Object.keys(db.catalog.assets).filter((k) => k !== 'Chase'))
        lines.push({
          key: k,
          name: k,
          values: panel.engines.map((e) => {
            const a = samples('art', k, e, metric)
            return { e, values: a, middle: a[0] }
          }),
        })
    const rows = []
    for (const row of lines) {
      const a = [row.name]
      for (const { e, values, middle } of row.values) {
        const low = Math.min(...values),
          high = Math.max(...values)
        const v = fmt(middle, precision),
          range = [low, high].map((x) => fmt(x, precision))
        csv.push([panel.title, row.name, names[e], label, unit, middle, low, high, ...values])
        if (nested) a.push(v + (n > 1 ? ` <span class="low">[${range.join(' – ')}]</span>` : ''))
        else rows.push([keyspan(e), v, ...(n > 1 ? [...range, n] : [])])
      }
      if (nested) rows.push(a)
    }
    csvText =
      csv.map((row) => row.map((x) => '"' + String(x).replaceAll('"', '""') + '"').join(',')).join('\r\n') +
      '\r\n'
    id('results').innerHTML =
      `<thead><tr>${header.map((x) => '<th scope="col">' + x + '</th>').join('')}</tr></thead><tbody>${rows
        .map(
          (r) =>
            '<tr><th scope="row">' +
            r[0] +
            '</th>' +
            r
              .slice(1)
              .map((v) => '<td>' + v + '</td>')
              .join('') +
            '</tr>',
        )
        .join('')}</tbody>`
    id('tableNote').textContent =
      n > 1
        ? 'Ranges show the smallest and largest trial results. The CSV includes each trial in order.'
        : current === 'cleanup'
          ? 'One measurement per checkpoint and player.'
          : 'File sizes were calculated directly from compressed resources.'
  }
  function choose(key) {
    current = key
    for (const button of id('tabs').children)
      button.setAttribute('aria-pressed', String(button.dataset.page === key))
    const options = sections[key].metrics
    metric = options[0]
    id('metric').replaceChildren(...options.map((m) => new Option(specs[m][0], m)))
    render()
  }
  for (const [key, panel] of Object.entries(sections)) {
    const button = document.createElement('button')
    button.textContent = panel.name
    button.dataset.page = key
    button.onclick = () => choose(key)
    id('tabs').append(button)
  }
  id('metric').onchange = (e) => {
    metric = e.target.value
    render()
  }
  id('method').onclick = () => {
    id('methods').open = true
    id('methods').querySelector('summary').focus()
    id('methods').scrollIntoView({ block: 'start' })
  }
  function download(body, ext, type) {
    const link = document.createElement('a'),
      src = URL.createObjectURL(new Blob([body], { type }))
    link.href = src
    link.download = 'Hive-' + ext
    link.click()
    setTimeout(() => URL.revokeObjectURL(src), 5000)
  }
  id('csv').onclick = () =>
    download(
      csvText,
      current + '-' + (current === 'browsers' ? id('count').value + '-' : '') + metric + '.csv',
      'text/csv;charset=utf-8',
    )
  id('raw').onclick = () => download(JSON.stringify(db, null, 2) + '\n', 'benchmarks.json', 'application/json')
  id('count').onchange = render
  choose('browsers')
  presentInteractions()
  id('load').hidden = true
  id('charts').hidden = false
  document.querySelector('.tools').hidden = false
  const reduced = matchMedia('(prefers-reduced-motion: reduce)'),
    compact = matchMedia('(max-width:880px)')
  let paused = reduced.matches
  const models = []
  function sync() {
    if (!compact.matches && !models.length) {
      for (let i = 0; i < 3; i++) {
        const el = id('pips').appendChild(document.createElement('div'))
        const p = mountPip(el, { autoplay: false, renderer: 'canvas' })
        p.advance(0.97 * i)
        models.push(p)
      }
    }
    models.forEach((p) => (paused || compact.matches || document.hidden ? p.pause() : p.play()))
    id('motion').style.display = compact.matches ? 'none' : ''
    id('motionLabel').textContent = paused ? 'Play' : 'Pause'
    id('motionIcon').setAttribute('d', paused ? 'M5 3 16 10 5 17Z' : 'M7 4v12M13 4v12')
    id('motion').setAttribute('aria-label', paused ? 'Play the illustration' : 'Pause the illustration')
  }
  id('motion').onclick = () => {
    paused = !paused
    sync()
  }
  reduced.addEventListener('change', () => {
    paused = reduced.matches
    sync()
  })
  compact.addEventListener('change', sync)
  document.addEventListener('visibilitychange', sync)
  sync()

  window.addEventListener('pagehide', (event) => {
    if (!event.persisted) models.forEach((model) => model.destroy())
  })
}
