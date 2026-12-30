import { layerTransform, render } from './render.js'
import { sampleLayers } from './model.js'
import { Rig, vertices, inverse, mapPoint } from './rig.js'

const $ = id => document.getElementById(id)
const round = n => Math.round(n * 100) / 100

export function stage(app) {
  const stage = $('stage'), paper = $('paper'), scene = $('scene'), overlay = $('overlay')
  let mode = 'select', ratio = 1, zoom = 1, dx = 0, dy = 0, drag
  function tool(next) {
    mode = stage.dataset.mode = next
    for (const b of document.querySelectorAll('[data-tool]')) b.ariaPressed = String(b.dataset.tool === mode)
  }
  function selectedNode() {
    return [...scene.querySelectorAll('[data-layer]')].find(el => el.dataset.layer === app.state.selected)
  }
  function posedRig() {
    const { board, clip, frame } = app.state
    return new Rig(sampleLayers(board.layers, clip, frame))
  }
  function highlight(playing = false) {
    const pose = app.state.pose
    overlay.replaceChildren()
    if (playing || !pose || pose.hidden || pose.locked || mode === 'pen') return
    const node = selectedNode()
    if (!node) return
    const { x, y, width, height } = node.getBBox()
    const rig = pose.parentId != null || pose.mesh ? posedRig() : null
    if (rig?.locked.has(pose.id)) return
    const transform = pose.parentId != null ? 'matrix(' + rig.world(pose.id) + ')' : layerTransform(pose)
    const size = 8 / ratio
    const handles = [[x,y],[x+width,y],[x+width,y+height],[x,y+height]]
    overlay.innerHTML = `<g transform="${transform}">
      <rect x="${x}" y="${y}" width="${width}" height="${height}" stroke="#c7aaff" fill="none"
        stroke-width="1.5" vector-effect="non-scaling-stroke"/>
      ${handles.map(([px,py],i) => `<rect data-handle="${i}" x="${px-size/2}" y="${py-size/2}"
        width="${size}" height="${size}" fill="white" stroke="#6951ae" rx="${size/7}"
        vector-effect="non-scaling-stroke" style="cursor:${i%2?'nesw':'nwse'}-resize"/>`).join('')}
    </g>`
    if (!pose.mesh || pose.width <= 0 || pose.height <= 0) return
    const grid = vertices(rig, pose).map(v => v.point)
    const cols = pose.mesh.columns + 1
    const lines = grid.map((p,i) => (i%cols ? 'M'+grid[i-1]+'L'+p : '') + (i>=cols ? 'M'+grid[i-cols]+'L'+p : '')).join('')
    const marks = grid.map(([x,y],i) => `<circle data-vertex="${i}" cx="${x}" cy="${y}" r="${size*0.78}"
      fill="${i === (app.state.meshPoint ?? 0) ? '#ffe199' : '#80d7b6'}" stroke="#1a3643" vector-effect="non-scaling-stroke"/>`)
    overlay.firstElementChild.insertAdjacentHTML('beforeend', `<path d="${lines}" fill="none" stroke="#80d7b6"
      vector-effect="non-scaling-stroke"/>${marks.join('')}`)
  }
  function layout(reset = false) {
    if (reset) { zoom = 1; dx = dy = 0 }
    const { width,height } = app.state.board
    const w = stage.clientWidth, h = stage.clientHeight
    const narrow = w < 520, landscape = h < 260
    const pad = landscape ? 40 : (narrow ? 104 : 116)
    ratio = Math.max(0.001, Math.min((w - (narrow ? 32 : 82))/width, (h-pad)/height)) * zoom
    const pw = width*ratio, ph = height*ratio
    paper.style.width = pw + 'px'
    paper.style.height = ph + 'px'
    paper.style.left = ((w-pw)/2+dx) + 'px'
    paper.style.top = ((h-ph)/2+dy) + 'px'
    $('fit').textContent = Math.max(1,Math.round(ratio*100)) + '%'
    $('fit').ariaLabel = 'Fit artboard at ' + $('fit').textContent
    overlay.setAttribute('viewBox',`0 0 ${width} ${height}`)
    highlight()
  }
  function magnify(factor) {
    const next = Math.max(0.25,Math.min(8,zoom*factor))
    dx *= next/zoom
    dy *= next/zoom
    zoom = next
    layout()
  }
  function paint(playing) {
    const { board, clip, frame } = app.state
    render(scene, board, clip, frame)
    highlight(playing)
  }
  function penShape(points) {
    const xs = points.map(p => p.x), ys = points.map(p => p.y)
    const width = Math.max(...xs) - Math.min(...xs), height = Math.max(...ys) - Math.min(...ys)
    const x = Math.min(...xs) + width/2, y = Math.min(...ys) + height/2
    const d = 'M' + points.map(p => round(p.x-x) + ' ' + round(p.y-y)).join(' L')
    return { x,y,width,height,d,fill:'none',stroke:'#7852D9',strokeWidth:round(4/ratio) }
  }
  function point(e) {
    const rect = paper.getBoundingClientRect()
    return { x: round((e.clientX-rect.left)/ratio), y: round((e.clientY-rect.top)/ratio) }
  }
  function start(e) {
    if (!e.isPrimary || drag || e.button > 1 || e.target.closest('button,#zoom')) return
    if (app.closeDrawers()) return
    if (!e.target.closest('#paper') && mode !== 'pan' && !e.button) return app.select(null)
    app.stop()
    e.preventDefault()
    document.activeElement?.blur()
    const state = app.state, { handle, vertex } = e.target.dataset
    const from = point(e)
    if (mode === 'pan' || e.button === 1) drag = { pan:true, x:e.clientX-dx, y:e.clientY-dy }
    else if (mode === 'pen') drag = { points:[from] }
    else {
      if (vertex != null) {
        state.meshPoint = Number(vertex)
        app.select(state.selected)
      } else if (!handle) app.select(e.target.closest('[data-layer]')?.dataset.layer || null)
      const pose = state.pose
      if (!pose || pose.locked) return
      const node = selectedNode()
      if (!node) return
      const rig = pose.parentId != null || pose.mesh ? posedRig() : null
      const parent = rig && inverse(rig.world(pose.parentId))
      if (rig && (!parent || rig.locked.has(pose.id))) return
      const pointIndex = vertex == null ? null : Number(vertex)
      const vertexInverse = pointIndex == null ? null : inverse(vertices(rig, pose)[pointIndex].matrix)
      if (pointIndex != null && !vertexInverse) return app.notice('A bone has collapsed this vertex. Adjust the pose first.')
      const box = node.getBBox()
      drag = { pose, from, handle, snapshot:state.snapshot(), box, matrix:node.getScreenCTM()?.inverse(),
        parent, pointIndex, vertexInverse, start:[e.clientX,e.clientY],
        offset: pointIndex == null ? null : [...pose.mesh.offsets[pointIndex]] }
    }
    drag.pointer = e.pointerId
    stage.setPointerCapture(e.pointerId)
  }
  function move(e) {
    if (!drag || drag.pointer !== e.pointerId) return
    if (drag.pan) {
      dx = e.clientX-drag.x
      dy = e.clientY-drag.y
      return layout()
    }
    const p = point(e)
    if (drag.points) {
      const pts = drag.points, last = pts.at(-1)
      if (pts.length >= 4096 || Math.hypot(p.x-last.x,p.y-last.y)*ratio < 2) return
      pts.push(p)
      overlay.innerHTML = `<polyline points="${pts.map(v => v.x+','+v.y).join(' ')}" fill="none" stroke="#7852D9" stroke-linecap="round" stroke-linejoin="round" stroke-width="4" vector-effect="non-scaling-stroke"/>`
      return
    }
    const { from,pose,box,handle,matrix } = drag
    const adjust = (prop, value) => {
      if (value !== pose[prop] || drag[prop]) {
        drag[prop] = true
        app.state.adjust(prop,value)
      }
    }
    try {
      if (drag.pointIndex != null) {
        const delta = new DOMPoint(e.clientX-drag.start[0], e.clientY-drag.start[1],0,0).matrixTransform(matrix)
        const [a,b,c,d] = drag.vertexInverse
        const x = drag.offset[0] + (a*delta.x+c*delta.y) / pose.width
        const y = drag.offset[1] + (b*delta.x+d*delta.y) / pose.height
        if (![x,y].every(Number.isFinite)) return
        app.state.layer.mesh.offsets[drag.pointIndex] = [x,y]
      } else if (handle) {
        const local = new DOMPoint(e.clientX,e.clientY).matrixTransform(matrix)
        const sx = Math.max(0.01,Math.abs(local.x-box.x-box.width/2)*2/Math.max(1,box.width))
        const sy = Math.max(0.01,Math.abs(local.y-box.y-box.height/2)*2/Math.max(1,box.height))
        adjust('scaleX',round(pose.scaleX*(e.shiftKey ? Math.max(sx,sy) : sx)))
        adjust('scaleY',round(pose.scaleY*(e.shiftKey ? Math.max(sx,sy) : sy)))
      } else {
        const [x,y] = drag.parent ? mapPoint(drag.parent,[p.x,p.y]) : [p.x,p.y]
        const [u,v] = drag.parent ? mapPoint(drag.parent,[from.x,from.y]) : [from.x,from.y]
        adjust('x',round(pose.x + x-u))
        adjust('y',round(pose.y + y-v))
      }
      app.paint()
    } catch (error) { app.notice(error.message); finish(true) }
  }
  function finish(cancelled) {
    if (!drag) return
    const completed = drag
    drag = null
    if (stage.hasPointerCapture(completed.pointer)) stage.releasePointerCapture(completed.pointer)
    if (completed.snapshot) app.finish(completed.snapshot,cancelled)
    else if (completed.points) {
      overlay.replaceChildren()
      if (!cancelled && completed.points.length > 1) app.edit(() => app.state.add('path',penShape(completed.points)))
    }
  }
  stage.onpointerdown = start
  stage.onpointermove = move
  stage.onpointerup = e => { if (e.pointerId === drag?.pointer) finish(false) }
  stage.onlostpointercapture = stage.onpointercancel = e => { if (e.pointerId === drag?.pointer) finish(true) }
  stage.onwheel = e => {
    if (drag) return
    e.preventDefault()
    magnify(Math.exp(-e.deltaY*0.002))
  }
  $('less').onclick = () => magnify(0.8)
  $('more').onclick = () => magnify(1.25)
  $('fit').onclick = () => layout(true)
  for (const b of document.querySelectorAll('[data-tool]')) {
    b.onclick = () => { tool(b.dataset.tool); highlight() }
  }
  new ResizeObserver(() => layout()).observe(stage)
  return { layout, paint, tool, cancel:() => finish(true), get busy() { return Boolean(drag) } }
}
