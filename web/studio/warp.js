import { vertices } from './rig.js'

// Triangles follow the top-left to bottom-right diagonal in Mesh.swift.
export function warpPoint(mesh, points, x, y) {
  const column = Math.max(0, Math.min(Math.floor(x), mesh.columns-1))
  const row = Math.max(0, Math.min(Math.floor(y), mesh.rows-1))
  const s = x - column, t = y - row, stride = mesh.columns + 1
  const a = row * stride + column
  const p = points[a], q = points[a + (s >= t ? 1 : stride)], r = points[a + stride + 1]
  const u = 1-Math.max(s,t), v = Math.abs(s-t), w = Math.min(s,t)
  return [p[0]*u + q[0]*v + r[0]*w, p[1]*u + q[1]*v + r[1]*w]
}

// Split each straight run at horizontal, vertical and diagonal grid edges.
// Curves are tessellated first. Freehand paths already store line segments.
export function meshPath(rig, layer, budget) {
  const { width:w, height:h, mesh } = layer
  if (w <= 1e-8 || h <= 1e-8) return ''
  const { columns, rows } = mesh
  const points = vertices(rig, layer).map(v => v.point)
  let d = '', start, current
  function emit(x, y, op) {
    if (budget && --budget.vertices < 0) throw Error('Reduce the mesh complexity or animation duration before exporting SVG.')
    const [px,py] = warpPoint(mesh, points, x, y)
    d += op + Math.round(px*1e6)/1e6 + ' ' + Math.round(py*1e6)/1e6
  }
  function line(next) {
    const [x,y] = current, [u,v] = next, cuts = []
    function split(a, b, min, end) {
      if (Math.abs(b-a) < 1e-10) return
      for (let n = min; n < end; n++) {
        const f = (n-a)/(b-a)
        if (f > 1e-9 && f < 1-1e-9) cuts.push(f)
      }
    }
    split(x,u,1,columns)
    split(y,v,1,rows)
    split(x-y,u-v,1-rows,columns)
    let last = 0
    for (const f of cuts.sort((a,b) => a-b)) {
      if (f-last > 1e-9) emit(x + f*(u-x), y + f*(v-y), 'L')
      last = f
    }
    emit(u,v,'L')
    current = next
  }
  function plot(x, y, move = false) {
    const p = [(x/w + 0.5) * columns, (y/h + 0.5) * rows]
    if (move || !current) {
      start = current = p
      emit(...p,'M')
    } else line(p)
  }
  function close() { line(start); d += 'Z' }
  if (layer.type === 'path') {
    const tokens = layer.d.match(/[MLZ]|[+-]?(?:\d+\.?\d*|\.\d+)(?:[eE][+-]?\d+)?/g)
    let move = false
    for (let i = 0; i < tokens.length; i++) {
      const t = tokens[i]
      if (t === 'M') move = true
      else if (t === 'Z') close()
      else if (t !== 'L') { plot(Number(t),Number(tokens[++i]),move); move = false }
    }
    return d
  }
  if (layer.type === 'rect') {
    const radius = Math.max(0, Math.min(w/2, h/2, layer.radius))
    for (let corner = 0; corner < 4; corner++) {
      const cx = (corner < 2 ? 1 : -1) * (w/2-radius)
      const cy = (corner === 1 || corner === 2 ? 1 : -1) * (h/2-radius)
      if (!radius) plot(cx,cy)
      else for (let j = 0; j <= 16; j++) {
        const angle = (corner-1+j/16) * Math.PI/2
        plot(cx + radius*Math.cos(angle), cy + radius*Math.sin(angle))
      }
    }
  } else {
    const star = layer.type === 'star'
    const n = layer.type === 'ellipse' ? 96 : layer.sides * (star ? 2 : 1)
    for (let i = 0; i < n; i++) {
      const angle = 2*Math.PI*i/n, r = star && i%2 ? layer.innerRadius : 1
      plot(Math.sin(angle) * r*w/2, -Math.cos(angle) * r*h/2)
    }
  }
  close()
  return d
}
