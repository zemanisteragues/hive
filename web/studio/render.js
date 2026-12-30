// The editor, PNG snapshots and animated SVGs share the same geometry.
// Project strings never become markup, CSS rules or element names.
import { ease, easePoints, sampleLayers } from './model.js'
import { imageSource } from './images.js'

const svgNS = 'http://www.w3.org/2000/svg'
const tags = new Map([
  ['rect', 'rect'], ['ellipse', 'ellipse'], ['polygon', 'polygon'],
  ['star', 'polygon'], ['path', 'path'], ['text', 'text'], ['image','image'],
])
const scenes = new WeakMap()
let nextScene = 0

function set(node, name, value) {
  if (node.getAttribute(name) !== String(value)) node.setAttribute(name, value)
}

function element(tag, attributes = {}) {
  const node = document.createElementNS(svgNS, tag)
  for (const [key, value] of Object.entries(attributes)) set(node, key, value)
  return node
}

function color(value) {
  if (!/^#?(?:[0-9a-f]{6}|[0-9a-f]{8})$/i.test(value)) return 'none'
  return value.startsWith('#') ? value : '#' + value
}

const size = n => Math.max(0, n)
const alpha = n => Math.min(1, Math.max(0, n))

// Match Layer.transform in Geometry.swift. The pivot is relative to the center.
export function layerTransform(l) {
  return 'translate(' + (l.x + l.pivotX) + ' ' + (l.y + l.pivotY) + ')' +
    (l.rotation ? ' rotate(' + l.rotation + ')' : '') +
    (l.skewX ? ' skewX(' + l.skewX + ')' : '') +
    (l.scaleX !== 1 || l.scaleY !== 1 ? ' scale(' + l.scaleX + ' ' + l.scaleY + ')' : '') +
    (l.pivotX || l.pivotY ? ' translate(' + -l.pivotX + ' ' + -l.pivotY + ')' : '')
}

function points(layer, width, height) {
  const star = layer.type === 'star'
  const count = layer.sides * (star ? 2 : 1)
  const pts = []
  for (let i = 0; i < count; i++) {
    const radius = star && i % 2 ? layer.innerRadius : 1
    const a = i * Math.PI * 2 / count
    pts.push(Math.sin(a) * radius * width / 2, -Math.cos(a) * radius * height / 2)
  }
  return pts.join(' ')
}

function paint(node, layer, previous) {
  const w = size(layer.width), h = size(layer.height)
  set(node, 'transform', layerTransform(layer))
  set(node, 'opacity', alpha(layer.opacity))
  set(node, 'fill-rule', layer.evenOdd ? 'evenodd' : 'nonzero')
  set(node, 'stroke', color(layer.stroke))
  set(node, 'stroke-width', size(layer.strokeWidth))
  set(node, 'stroke-linecap', layer.lineCap)
  set(node, 'stroke-linejoin', layer.lineJoin)
  switch (layer.type) {
    case 'image':
    case 'rect':
      set(node, 'width', w)
      set(node, 'height', h)
      set(node, 'x', -w / 2)
      set(node, 'y', -h / 2)
      if (layer.type === 'image') {
        set(node,'preserveAspectRatio','none')
        if (previous?.imageData !== layer.imageData) set(node,'href',imageSource(layer.imageData))
      } else set(node, 'rx', size(layer.radius))
      break
    case 'ellipse':
      set(node, 'rx', w / 2)
      set(node, 'ry', h / 2)
      break
    case 'star':
    case 'polygon':
      if (previous?.type !== layer.type || previous.width !== layer.width || previous.height !== layer.height ||
        previous.sides !== layer.sides || previous.innerRadius !== layer.innerRadius) {
        set(node, 'points', points(layer, w, h))
      }
      break
    case 'path':
      set(node, 'd', layer.d)
      break
    case 'text':
      set(node, 'text-anchor', 'middle')
      set(node, 'dominant-baseline', 'central')
      set(node, 'font-family', layer.fontFamily + ', sans-serif')
      set(node, 'font-size', Math.max(1, layer.fontSize))
      set(node, 'font-weight', layer.fontWeight)
      if (!node.hasAttribute('xml:space')) node.setAttributeNS('http://www.w3.org/XML/1998/namespace', 'xml:space', 'preserve')
      if (node.textContent !== layer.text) node.textContent = layer.text
  }
}

const gradientAxes = { x1: 'width', x2: 'width', y1: 'height', y2: 'height' }

function paintGradient(node, layer, motion) {
  const g = layer.gradient
  for (const [key, prop] of Object.entries(gradientAxes)) {
    const coordinate = value => (g[key] - 0.5) * size(value)
    set(node, key, coordinate(layer[prop]))
    if (motion) animate(node, key, motion.get(prop), coordinate)
  }
  // Animated attributes are attached only on export, when the element is new.
  const stops = node.querySelectorAll('stop')
  for (let i = g.stops.length; i < stops.length; i++) stops[i].remove()
  g.stops.forEach(({ offset, color: hex }, i) => {
    const stop = stops[i] ?? element('stop')
    set(stop, 'offset', offset)
    set(stop, 'stop-color', hex === 'none' ? '#00000000' : color(hex))
    if (!stops[i]) node.append(stop)
  })
}

function scene(svg, standalone) {
  const defs = element('defs')
  const background = element('rect', { 'pointer-events': 'none' })
  svg.replaceChildren(defs, background)
  const prefix = standalone ? 'paint-' : 'hive-' + (++nextScene) + '-'
  const state = { defs, background, entries: new Map(), prefix, next: 0 }
  scenes.set(svg, state)
  return state
}

// Preserve the event target while dragging. Only reorder nodes when the layer
// order changes, and only write different attribute values during playback.
function draw(svg, board, clip, frame, standalone, animated) {
  const cached = scenes.get(svg)
  const state = cached?.background.parentNode === svg ? cached : scene(svg, standalone)
  const { entries, defs, background } = state
  set(svg, 'viewBox', '0 0 ' + board.width + ' ' + board.height)
  set(background, 'width', board.width)
  set(background, 'height', board.height)
  set(background, 'fill', color(board.background))
  const tracks = new Map()
  // An imported clip may have sparse keys millions of frames apart. Limit
  // the expansion from sampled curves and polygon point lists per document.
  const budget = { samples: 120000, vertices: 400000 }
  if (animated) {
    for (const track of clip.tracks) {
      if (track.keys.length < 2) continue
      if (!tracks.has(track.layerId)) tracks.set(track.layerId, [])
      tracks.get(track.layerId).push(track)
    }
  }
  const visible = new Set()
  let prior = background
  for (const layer of sampleLayers(board.layers, clip, frame)) {
    if (layer.hidden) continue
    visible.add(layer.id)
    const tag = tags.get(layer.type)
    if (!tag) throw new Error('This layer needs the Mac editor.')
    let entry = entries.get(layer.id)
    if (!entry) {
      entry = { node: element(tag) }
      entries.set(layer.id, entry)
    } else if (entry.node.localName !== tag) {
      entry.node.remove()
      entry.node = element(tag)
    }
    const { node } = entry
    const keyed = tracks.get(layer.id)
    const motion = keyed && new Map(keyed.map(track => [track.prop, series(track, clip, budget)]))
    paint(node, layer, entry.previous)
    entry.previous = layer
    if (layer.gradient) {
      if (!entry.gradient) {
        entry.gradient = element('linearGradient', { id: state.prefix + state.next++, gradientUnits: 'userSpaceOnUse' })
        defs.append(entry.gradient)
      }
      paintGradient(entry.gradient, layer, motion)
      set(node, 'fill', 'url(#' + entry.gradient.id + ')')
    } else {
      if (entry.gradient) {
        entry.gradient.remove()
        delete entry.gradient
      }
      set(node, 'fill', color(layer.fill))
    }
    if (!standalone) {
      set(node, 'data-layer', layer.id)
      set(node, 'pointer-events', layer.locked || layer.opacity <= 0 ? 'none' : 'visiblePainted')
    }
    const child = motion ? addMotion(node, layer, clip, motion, budget) : node
    if (prior.nextSibling !== child) svg.insertBefore(child, prior.nextSibling)
    prior = child
  }
  for (const [id, entry] of entries) {
    if (visible.has(id)) continue
    entry.node.remove()
    entry.gradient?.remove()
    entries.delete(id)
  }
}

export function render(svg, board, clip, frame) {
  draw(svg, board, clip, frame, false, false)
}

// Each property retains its own times and easing. Endpoints outside the keyed
// range stay still. The return trip mirrors both time and the spline handles.
function series(track, clip, budget) {
  const keys = [...track.keys].sort((a, b) => a.frame - b.frame)
  const times = [0], values = [keys[0].value], splines = []
  const length = clip.duration * (clip.loop === 'pingpong' ? 2 : 1)
  function append(frame, value, curve = [0, 0, 1, 1]) {
    if (frame <= times.at(-1)) return
    if (--budget.samples < 0) throw new Error('Reduce the number of animated keys or overshooting curves before exporting SVG.')
    times.push(frame)
    values.push(value)
    splines.push(curve)
  }
  append(keys[0].frame, keys[0].value)
  for (let i = 1; i < keys.length; i++) {
    const left = keys[i - 1], right = keys[i]
    const curve = easePoints(left.easing)
    if (!curve) {
      // SMIL uses one calcMode per attribute. Hold until just before the jump.
      append(right.frame - 0.0005, left.value)
    } else if (curve.every(n => n >= 0 && n <= 1)) {
      append(right.frame, right.value, curve)
      continue
    } else {
      // SMIL rejects overshooting control points. Sample the native curve
      // instead, bounding work even on extremely long imported timelines.
      const frames = right.frame - left.frame
      const steps = Math.min(120, Math.max(12, frames))
      for (let step = 1; step < steps; step++) {
        const t = step / steps
        append(left.frame + t * frames, left.value + ease(left.easing, t) * (right.value - left.value))
      }
    }
    append(right.frame, right.value)
  }
  append(clip.duration, values.at(-1))
  if (clip.loop === 'pingpong') {
    for (let i = splines.length - 1; i >= 0; i--) {
      const [x1, y1, x2, y2] = splines[i]
      append(length - times[i], values[i], [1 - x2, 1 - y2, 1 - x1, 1 - y1])
    }
  }
  return {
    values, dur: length / clip.fps + 's', repeat: clip.loop !== 'once',
    keyTimes: times.map(t => t / length).join(';'),
    keySplines: splines.map(s => s.join(' ')).join(';'),
  }
}

function animate(node, attributeName, sequence, format = String, type) {
  if (!sequence) return
  const animation = element(type ? 'animateTransform' : 'animate', {
    attributeName, dur: sequence.dur, fill: 'freeze', calcMode: 'spline',
    keyTimes: sequence.keyTimes, keySplines: sequence.keySplines,
    values: sequence.values.map((v, i) => format(v, i)).join(';'),
  })
  if (type) set(animation, 'type', type)
  if (sequence.repeat) set(animation, 'repeatCount', 'indefinite')
  node.append(animation)
}

const transforms = [
  ['x', 'translate', 0, v => v + ' 0'], ['y', 'translate', 0, v => '0 ' + v],
  ['pivotX', 'translate', 0, v => v + ' 0'], ['pivotY', 'translate', 0, v => '0 ' + v],
  ['rotation', 'rotate', 0, String], ['skewX', 'skewX', 0, String],
  ['scaleX', 'scale', 1, v => v + ' 1'], ['scaleY', 'scale', 1, v => '1 ' + v],
  ['pivotX', 'translate', 0, v => -v + ' 0'], ['pivotY', 'translate', 0, v => '0 ' + -v],
]

function animatePoints(node, layer, clip, motion, budget) {
  const w = motion.get('width'), h = motion.get('height')
  if (!w && !h) return
  let timing = w ?? h
  let widths = w?.values, heights = h?.values
  const independent = w && h && (w.keyTimes !== h.keyTimes || w.keySplines !== h.keySplines)
  const count = independent ? clip.duration * (clip.loop === 'pingpong' ? 2 : 1) + 1 : timing.values.length
  budget.vertices -= count * layer.sides * (layer.type === 'star' ? 2 : 1)
  if (budget.vertices < 0) throw new Error('Reduce the sides or duration of animated polygons before exporting SVG.')
  if (independent) {
    // Polygon points store both axes in one attribute. When they have
    // independent timing, sample at source frames to keep stroke widths intact.
    const subset = { ...clip, tracks: clip.tracks.filter(t => t.layerId === layer.id && ['width', 'height'].includes(t.prop)) }
    const keys = Array.from({ length: clip.duration + 1 }, (_, frame) => ({ value: frame, frame, easing: { linear: {} } }))
    timing = series({ keys }, clip, budget)
    const poses = timing.values.map(frame => sampleLayers([layer], subset, frame)[0])
    widths = poses.map(p => p.width)
    heights = poses.map(p => p.height)
  }
  animate(node, 'points', timing, (_, i) => points(layer, size(widths?.[i] ?? layer.width), size(heights?.[i] ?? layer.height)))
}

function addMotion(node, layer, clip, motion, budget) {
  animate(node, 'opacity', motion.get('opacity'), alpha)
  animate(node, 'stroke-width', motion.get('strokeWidth'), size)
  if (layer.type === 'rect' || layer.type === 'image') {
    if (layer.type === 'rect') animate(node, 'rx', motion.get('radius'), size)
    animate(node, 'width', motion.get('width'), size)
    animate(node, 'height', motion.get('height'), size)
    animate(node, 'x', motion.get('width'), v => -size(v) / 2)
    animate(node, 'y', motion.get('height'), v => -size(v) / 2)
  } else if (layer.type === 'ellipse') {
    animate(node, 'rx', motion.get('width'), v => size(v) / 2)
    animate(node, 'ry', motion.get('height'), v => size(v) / 2)
  } else if (layer.type === 'star' || layer.type === 'polygon') {
    animatePoints(node, layer, clip, motion, budget)
  }
  if (!transforms.some(([prop]) => motion.has(prop))) return node
  // SVG replaces a whole transform attribute when animating it. Give each
  // animated axis a separate group, in the same order as layerTransform.
  node.removeAttribute('transform')
  for (let i = transforms.length - 1; i >= 0; i--) {
    const [prop, type, identity, format] = transforms[i]
    if (!motion.has(prop) && layer[prop] === identity) continue
    const group = element('g', { transform: type + '(' + format(layer[prop]) + ')' })
    animate(group, 'transform', motion.get(prop), format, type)
    group.append(node)
    node = group
  }
  return node
}

function snapshot(board, clip, frame, animated) {
  const svg = element('svg', { width: board.width, height: board.height })
  draw(svg, board, clip, frame, true, animated)
  const title = element('title')
  title.textContent = board.name
  svg.prepend(title)
  return new Blob([new XMLSerializer().serializeToString(svg)], { type: 'image/svg+xml' })
}

export async function exportSVG(board, clip) {
  return snapshot(board, clip, 0, true)
}

export async function exportPNG(board, clip, frame) {
  const canvas = document.createElement('canvas')
  canvas.width = Math.round(board.width)
  canvas.height = Math.round(board.height)
  const context = canvas.getContext('2d')
  if (!context) throw new Error('The browser could not allocate a PNG canvas.')
  const url = URL.createObjectURL(snapshot(board, clip, frame, false))
  try {
    const image = new Image()
    await new Promise((resolve, reject) => {
      image.onload = resolve
      image.onerror = () => reject(new Error('The browser could not render this frame.'))
      image.src = url
    })
    context.drawImage(image, 0, 0, canvas.width, canvas.height)
    return await new Promise((resolve, reject) => canvas.toBlob(blob => {
      if (blob) resolve(blob)
      else reject(new Error('The browser could not encode a PNG at this size.'))
    }, 'image/png'))
  } finally {
    URL.revokeObjectURL(url)
    canvas.width = 0
  }
}
