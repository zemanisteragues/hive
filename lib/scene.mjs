// Build a Hive project from a script.
//
//   import { scene, linear } from '../lib/scene.mjs'
//   const s = scene({ name: 'Bounce', width: 640, height: 360, fps: 30, frames: 60 })
//   const ball = s.ellipse('ball', 'Ball', { x: 320, y: 80, width: 60, height: 60, fill: '#F25C54' })
//   s.keys(ball, 'y', [[0, 80, 'easeIn'], [30, 300, 'easeOut'], [60, 80]])
//   s.save(new URL('Bounce.hive', import.meta.url))
//
// Then check and look at it:  ./hive lint Bounce.hive  and  ./hive render Bounce.hive
// Docs/Spec.md has the whole format on one page.
import { writeFileSync } from 'node:fs'
import { createLayer, createProject, validateProject } from '../Studio/model.js'

const round = n => Math.round(n * 100) / 100
const number = /-?\d*\.?\d+(?:e[-+]?\d+)?/gi
const presets = { linear: 'linear', hold: 'hold', ease: 'ease', easeIn: 'easeIn', easeOut: 'easeOut', easeInOut: 'easeInOut',
  l: 'linear', h: 'hold', e: 'easeInOut', i: 'easeIn', o: 'easeOut' }

function easing(value = 'easeInOut') {
  if (Array.isArray(value) && value.length === 4) {
    const [_0, _1, _2, _3] = value
    return { cubic: { _0, _1, _2, _3 } }
  }
  if (!Object.hasOwn(presets, value)) {
    throw Error('Unknown easing “' + value + '”. Use linear, hold, ease, easeIn, easeOut, easeInOut or [x1, y1, x2, y2].')
  }
  return { [presets[value]]: {} }
}

// A linear gradient. Points are fractions of the layer's box, from 0 to 1.
export function linear(x1, y1, x2, y2, stops) {
  return { type: 'linear', x1, y1, x2, y2, stops: stops.map(([offset, color]) => ({ offset, color })) }
}

// Flip path data left to right about the vertical line x = axis.
export function mirror(d, axis = 0) {
  let i = 0
  return d.replace(number, n => i++ % 2 ? n : round(2 * axis - Number(n)))
}

export function scene({ name = 'Untitled', width = 960, height = 600, fps = 30, frames = 90, background = '#FFFFFF',
  artboard = 'Artboard 1', timeline = 'Timeline 1', loop = 'loop' } = {}) {
  const layers = [], tracks = new Map(), ids = new Set()

  // Every layer takes { parent, pivot: [x, y], ...fields }. The pivot is in the
  // parent's coordinates, like x and y. Field names are listed in Docs/Spec.md.
  function add(type, id, label, { parent, pivot, ...fields } = {}) {
    if (typeof id !== 'string' || !id) throw Error('Give every layer a short identifier, for example “ball”.')
    if (ids.has(id)) throw Error('Two layers use the identifier “' + id + '”.')
    ids.add(id)
    const layer = createLayer(type, { id, name: label ?? id, ...fields })
    if (pivot) {
      layer.pivotX = round(pivot[0] - layer.x)
      layer.pivotY = round(pivot[1] - layer.y)
    }
    if (parent) {
      if (!ids.has(parent.id)) throw Error('Layer “' + id + '” names a parent that is not in this scene.')
      layer.parentId = parent.id
    }
    layers.push(layer)
    return layer
  }

  // Path data uses absolute M, L, C, Q and Z in the parent's coordinates. The
  // layer is placed at the centre of the outline, as the editors expect.
  function path(id, label, d, fields = {}) {
    if (/[^MLCQZ\d\s.,eE+-]/.test(d)) throw Error('Path “' + id + '” may only use absolute M, L, C, Q and Z commands.')
    const values = [...d.matchAll(number)].map(match => Number(match[0]))
    if (values.length < 2 || values.length % 2) throw Error('Path “' + id + '” needs pairs of x and y coordinates.')
    const xs = values.filter((_, i) => i % 2 === 0), ys = values.filter((_, i) => i % 2 === 1)
    const x = (Math.min(...xs) + Math.max(...xs)) / 2, y = (Math.min(...ys) + Math.max(...ys)) / 2
    let i = 0
    return add('path', id, label, {
      d: d.replace(number, n => round(Number(n) - (i++ % 2 ? y : x))), x: round(x), y: round(y),
      width: round(Math.max(...xs) - Math.min(...xs)), height: round(Math.max(...ys) - Math.min(...ys)), ...fields,
    })
  }

  function track(layer, prop) {
    const id = layer.id + '.' + prop
    if (!ids.has(layer.id)) throw Error('“' + layer.id + '” is not a layer in this scene.')
    if (tracks.has(id)) throw Error('“' + layer.id + '” already has keys for ' + prop + '. Put them in one call.')
    return id
  }

  // list is [[frame, value, easing]]. The easing shapes the move to the next key.
  function keys(layer, prop, list) {
    const id = track(layer, prop)
    list.forEach(([frame], i) => {
      if (!Number.isInteger(frame) || frame < 0 || frame > frames) {
        throw Error('“' + layer.id + '” ' + prop + ': frame ' + frame + ' is outside 0–' + frames + '.')
      }
      if (i && frame <= list[i - 1][0]) {
        throw Error('“' + layer.id + '” ' + prop + ': frame ' + frame + ' does not come after frame ' + list[i - 1][0] + '.')
      }
    })
    tracks.set(id, { id, layerId: layer.id, prop, keys: list.map(([frame, value, ease]) =>
      ({ id: id + '.' + frame, frame, value: round(value), easing: easing(ease) })) })
  }

  // blocks maps a start frame to [[offset, value, easing]]. The last key of a
  // block holds, so the next block starts on a cut. Before the first block the
  // layer keeps its own value.
  function shots(layer, prop, blocks, map = value => value) {
    const list = []
    for (const start of Object.keys(blocks).map(Number).sort((a, b) => a - b)) {
      blocks[start].forEach(([offset, value, ease], i) =>
        list.push([start + offset, map(value), i === blocks[start].length - 1 ? 'hold' : ease]))
    }
    if (list[0][0] !== 0) list.unshift([0, layer[prop], 'hold'])
    keys(layer, prop, list)
  }

  // Make a layer visible from one frame until another. Leave `until` out to
  // keep it visible to the end.
  function show(layer, from, until) {
    const list = from === 0 ? [[0, 1]] : [[0, 0], [from, 1]]
    if (until != null) list.push([until, 0])
    keys(layer, 'opacity', list.map(([frame, value]) => [frame, value, 'hold']))
  }

  // Treat a group as a camera. blocks maps a start frame to
  // [[offset, centreX, centreY, zoom, easing]]; each block is one shot.
  function camera(group, blocks) {
    const views = Object.entries(blocks).map(([start, rows]) => [start, rows.map(([offset, cx, cy, zoom, ease]) =>
      ({ offset, ease, zoom, x: width / 2 - zoom * cx, y: height / 2 - zoom * cy }))])
    for (const [prop, pick] of [['x', v => v.x], ['y', v => v.y], ['scaleX', v => v.zoom], ['scaleY', v => v.zoom]]) {
      shots(group, prop, Object.fromEntries(views.map(([start, rows]) => [start, rows.map(v => [v.offset, pick(v), v.ease])])))
    }
  }

  function project() {
    const result = createProject(name, width, height, fps, frames)
    const board = result.boards[0]
    Object.assign(board, { id: 'board', name: artboard, background, layers })
    Object.assign(board.clips[0], { id: 'timeline', name: timeline, loop, tracks: [...tracks.values()] })
    return validateProject(result)
  }

  function save(file) {
    const text = JSON.stringify(project())
    writeFileSync(file, text)
    const count = [...tracks.values()].reduce((total, item) => total + item.keys.length, 0)
    return `${layers.length} layers, ${tracks.size} tracks, ${count} keys, ${Math.round(text.length / 1024)} KiB`
  }

  return {
    width, height, fps, frames, layers, add, path, keys, shots, show, camera, project, save,
    group: (id, label, fields = {}) => add('group', id, label, { fill: 'none', x: 0, y: 0, ...fields }),
    rect: (id, label, fields) => add('rect', id, label, fields),
    ellipse: (id, label, fields) => add('ellipse', id, label, fields),
    polygon: (id, label, fields) => add('polygon', id, label, fields),
    star: (id, label, fields) => add('star', id, label, fields),
    text: (id, label, text, fields = {}) => add('text', id, label, { text, ...fields }),
  }
}
