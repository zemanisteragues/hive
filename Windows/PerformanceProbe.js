// Embedded in the Windows executable and installed only in a fresh test profile.
// Observe a rendered SVG transform as well as requestAnimationFrame callbacks.
// Neither measurement counts frames presented by the GPU or display.
(() => {
  const play = document.getElementById('play')
  const frame = () => new Promise(resolve => requestAnimationFrame(resolve))
  const scene = () => document.querySelectorAll('#scene [data-layer]')
  const playing = () => play.getAttribute('aria-pressed') === 'true'
  let visibilityChanged = false
  document.addEventListener('visibilitychange', () => { visibilityChanged = true })

  // A fixed histogram keeps measurement overhead bounded in a long run.
  function intervals(now) {
    const bins = new Uint32Array(10001)
    const start = now
    let count = 0, maximum = 0
    const quantile = q => {
      let rank = Math.ceil(q * count)
      for (let i = 0; i < bins.length; i++) if ((rank -= bins[i]) <= 0) return i / 10
      return 1000
    }
    return {
      sample(stamp) {
        const ms = stamp - now
        if (ms <= 0) return
        now = stamp
        maximum = Math.max(maximum,ms)
        bins[Math.min(Math.round(ms * 10),10000)]++
        count++
      },
      summary(end) {
        return { count, hz:1000 * count / (end - start), p50Ms:quantile(0.5),
          p95Ms:quantile(0.95), maxMs:maximum }
      }
    }
  }

  async function prepare(n) {
    const {createProject, createLayer, setKey} = await import('/model.js')
    const project = createProject('Windows performance check',1280,720,60,240)
    const board = project.boards[0], clip = board.clips[0]
    for (let i = 0; i < n; i++) {
      const x = 60 + (i * 277 % 1160), y = 60 + (i * 131 % 600)
      const shape = createLayer(['star','ellipse','rect','polygon'][i % 4], {
        x,y,width:64,height:64,opacity:0.8,stroke:'#153B47',strokeWidth:2,
        fill:['#E09956','#14C59B','#866AD1'][i % 3],
      })
      board.layers.push(shape)
      for (const t of [0,120,240]) {
        const mid = t === 120
        setKey(clip,shape.id,'x',t,mid ? 1280-x : x)
        setKey(clip,shape.id,'y',t,mid ? 720-y : y)
        setKey(clip,shape.id,'rotation',t,t * 1.5,'linear')
      }
    }
    const token = crypto.randomUUID().replaceAll('-','')
    const base64 = btoa(JSON.stringify(project))
    window.dispatchEvent(new CustomEvent('hive-open-project',{detail:{token,base64}}))
    const data = document.body.dataset
    while (!data.openResult?.startsWith(token + ':')) await frame()
    if (data.openResult !== token + ':ok' || scene().length !== n || playing())
      throw Error('Unable to load the benchmark scene.')
    play.click()
    await frame()
    if (!playing()) throw Error('Playback stopped.')
  }

  let stop
  const probe = window.hivePerformance = {
    status:'loading',
    prepare(n) {
      probe.status = 'loading'
      prepare(n).then(() => {probe.status = 'playing'}).catch(error => {probe.status = error.message})
    },
    start() {
      if (document.hidden || visibilityChanged || !playing()) return false
      const shape = scene()[0]
      let previous = shape.getAttribute('transform'), pending
      const start = performance.now()
      const raf = intervals(start), svg = intervals(start)
      function tick() {
        const now = performance.now()
        raf.sample(now)
        const transform = shape.getAttribute('transform')
        if (transform !== previous) {
          svg.sample(now)
          previous = transform
        }
        pending = requestAnimationFrame(tick)
      }
      pending = requestAnimationFrame(tick)
      stop = () => {
        const end = performance.now()
        cancelAnimationFrame(pending)
        if (!playing() || document.hidden || visibilityChanged || !shape.isConnected) return null
        play.click()
        return {elapsedMs:end-start, layers:scene().length, raf:raf.summary(end), svg:svg.summary(end)}
      }
      return true
    },
    finish:() => stop(),
    context:() => ({width:innerWidth,height:innerHeight,devicePixelRatio,screenWidth:screen.width,
      screenHeight:screen.height,focused:document.hasFocus(),hidden:document.hidden,userAgent:navigator.userAgent}),
  }
  document.fonts.ready.then(frame).then(frame).then(() => {
    probe.status = scene().length && !document.hidden ? 'ready' : 'No visible scene'
  })
  return true
})()
