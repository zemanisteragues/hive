import { validateMachine } from './machine.js'
import { validateRig } from './rig.js'
import { imageSource } from './images.js'
// The editable format is Project v1 (Sources/Hive/Model.swift). Keep the Swift
// property names and enum payloads so a saved document opens directly on Mac.
export const limits = Object.freeze({
  bytes: 8 * 1024 * 1024, fileBytes: 8 * 1024 * 1024 + 65536,
  boards: 64, clips: 128, layers: 500, keys: 20000, dimension: 4096, fps: 240, duration: 1_000_000,
  coordinate: 1_000_000_000, name: 256, text: 16384,
})

const kinds = { group:'Group', bone:'Bone', rect: 'Rectangle', ellipse: 'Ellipse', polygon: 'Polygon', star: 'Star', path: 'Path', text: 'Text', image: 'Image' }
const properties = new Set(['x', 'y', 'width', 'height', 'rotation', 'scaleX', 'scaleY', 'opacity',
  'strokeWidth', 'radius', 'blur', 'skewX', 'pivotX', 'pivotY'])
const defaults = {
  x: 0, y: 0, width: 100, height: 100, rotation: 0, scaleX: 1, scaleY: 1, opacity: 1,
  hidden: false, locked: false, fill: '#A78BFA', stroke: 'none', strokeWidth: 0, radius: 0,
  d: '', text: '', fontSize: 48, fontFamily: 'Helvetica Neue', fontWeight: 500,
  sides: 5, innerRadius: 0.46, blur: 0, blend: 'Normal', skewX: 0, evenOdd: false,
  lineCap: 'round', lineJoin: 'round', clip: false, pivotX: 0, pivotY: 0,
}
const advanced = ['constraint', 'layout', 'layoutItem', 'script']
const layerFields = ['parentId', 'mesh', 'id', 'name', 'type', 'gradient', 'imageData', ...Object.keys(defaults), ...advanced]

export function id() {
  // randomUUID requires a secure context. Allow local HTTP development too.
  return crypto.randomUUID?.() ?? Array.from(crypto.getRandomValues(new Uint8Array(16)),
    byte => byte.toString(16).padStart(2, '0')).join('')
}

export function createProject(name = 'Untitled', width = 960, height = 600, fps = 30, duration = 90) {
  const clip = { id: id(), name: 'Timeline 1', fps, duration, loop: 'loop', tracks: [] }
  const machine = { entry: '', states: [], inputs: [], transitions: [], listeners: [], bindings: [] }
  const board = { id: id(), name: 'Artboard 1', width, height, background: '#FFFFFF', layers: [], clips: [clip], machine }
  return validateProject({ version: 1, name, boards: [board] })
}

export function createLayer(type, fields = {}) {
  if (type === 'image') imageSource(fields.imageData)
  if (typeof type !== 'string' || !Object.hasOwn(kinds, type)) throw Error('Choose a supported shape or text layer.')
  return { id: id(), name: kinds[type], ...defaults, ...fields, type }
}

const curves = {
  linear: [0, 0, 1, 1], hold: null, ease: [0.25, 0.1, 0.25, 1],
  easeIn: [0.42, 0, 1, 1], easeOut: [0, 0, 0.58, 1], easeInOut: [0.42, 0, 0.58, 1],
}

export function easePoints(easing) {
  const name = typeof easing === 'string' ? easing : Object.keys(easing)[0]
  if (name !== 'cubic') return curves[name]
  const { _0, _1, _2, _3 } = easing.cubic
  return [_0, _1, _2, _3]
}

// Use the bracketed Newton solve in Sources/HiveEngine/Engine.cpp. Solving
// x(t) first preserves the timing of flat or nearly horizontal tangents.
export function ease(easing, progress) {
  if (progress <= 0) return 0
  if (progress >= 1) return 1
  const points = easePoints(easing)
  if (points === null) return 0
  if (points === curves.linear) return progress
  const [x1, y1, x2, y2] = points
  const a = 1 + 3 * (x1 - x2), b = 3 * (x2 - 2 * x1), c = 3 * x1
  let t = progress, lo = 0, hi = 1
  for (let i = 0; i < 48; i++) {
    const delta = ((a * t + b) * t + c) * t - progress
    const slope = (3 * a * t + 2 * b) * t + c
    if (delta === 0 || Math.abs(delta) <= slope * 1e-12 || hi - lo <= 1e-12) break
    if (delta > 0) hi = t
    else lo = t
    const next = slope > 1e-8 ? t - delta / slope : lo
    t = next > lo && next < hi ? next : (lo + hi) / 2
  }
  return (((1 + 3 * (y1 - y2)) * t + 3 * (y2 - 2 * y1)) * t + 3 * y1) * t
}

function interpolate(keys, frame) {
  if (!Number.isFinite(frame)) return 0
  if (frame <= keys[0].frame) return keys[0].value
  let lo = 0, hi = keys.length - 1
  if (frame >= keys[hi].frame) return keys[hi].value
  while (hi - lo > 1) {
    const mid = (lo + hi) >> 1
    if (keys[mid].frame <= frame) lo = mid
    else hi = mid
  }
  const left = keys[lo], right = keys[hi]
  const t = ease(left.easing, (frame - left.frame) / (right.frame - left.frame))
  return left.value + (right.value - left.value) * t
}

export function sample(layer, clip, frame) {
  const result = { ...layer }
  for (const track of clip.tracks) {
    if (track.layerId === layer.id && track.keys.length) result[track.prop] = interpolate(track.keys, frame)
  }
  return result
}

// Playback and export visit every layer. Walk the tracks just once per frame.
export function sampleLayers(layers, clip, frame) {
  const result = layers.map(layer => ({ ...layer }))
  const index = new Map(result.map(layer => [layer.id, layer]))
  for (const track of clip.tracks) {
    const target = index.get(track.layerId)
    if (target && track.keys.length) target[track.prop] = interpolate(track.keys, frame)
  }
  return result
}

function validFrame(clip, frame) {
  return Number.isInteger(frame) && frame >= 0 && frame <= clip.duration
}

function byFrame(a, b) { return a.frame - b.frame }

export function setKey(clip, layerId, prop, frame, value, easing) {
  checkId(layerId)
  if (!properties.has(prop) || !validFrame(clip, frame) || !coordinate(value)) throw Error('Invalid keyframe.')
  let track = clip.tracks.find(t => t.layerId === layerId && t.prop === prop)
  const old = track?.keys.find(key => key.frame === frame)
  const curve = typeof easing === 'string' ? { [easing]: {} } : easing ?? old?.easing ?? { easeInOut: {} }
  checkEasing(curve)
  if (old) {
    old.value = value
    old.easing = curve
    return old
  }
  if (clip.tracks.reduce((n, t) => n + t.keys.length, 0) >= limits.keys) throw Error('Keyframe limit reached.')
  if (!track) {
    track = { id: id(), layerId, prop, keys: [] }
    clip.tracks.push(track)
  }
  const key = { id: id(), frame, value, easing: curve }
  track.keys.push(key)
  track.keys.sort(byFrame)
  return key
}

export function removeKey(clip, layerId, prop, frame) {
  const track = clip.tracks.find(t => t.layerId === layerId && t.prop === prop)
  if (!track) return false
  const index = track.keys.findIndex(key => key.frame === frame)
  if (index < 0) return false
  track.keys.splice(index, 1)
  if (!track.keys.length) clip.tracks.splice(clip.tracks.indexOf(track), 1)
  return true
}

export function moveKeys(clip, layerId, from, to) {
  if (!validFrame(clip, to) || from === to) return false
  const tracks = clip.tracks.filter(t => t.layerId === layerId && t.keys.some(k => k.frame === from))
  // Never split a pose on a failed drag or replace an existing property.
  if (tracks.some(track => track.keys.some(key => key.frame === to))) return false
  for (const track of tracks) {
    track.keys.find(key => key.frame === from).frame = to
    track.keys.sort(byFrame)
  }
  return tracks.length > 0
}

export function retime(clip, fps, duration) {
  checkTiming(fps, duration)
  if (duration !== clip.duration) {
    for (const track of clip.tracks) {
      // TimelineEditing.retime rounds exact halves up. In a collision the
      // later authored key wins, regardless of the order in the source file.
      const frames = new Map()
      for (const key of track.keys) {
        const frame = Math.round(key.frame * duration / clip.duration)
        frames.set(frame, { ...key, frame })
      }
      track.keys = [...frames.values()]
    }
  }
  clip.fps = fps
  clip.duration = duration
}

function inRange(value, min, max) {
  return Number.isFinite(value) && value >= min && value <= max
}

function coordinate(value) { return inRange(value, -limits.coordinate, limits.coordinate) }

function validText(value, max = limits.name) {
  return typeof value === 'string' && value.length <= max &&
    !/[\x00-\x08\x0b\x0c\x0e-\x1f\ud800-\udfff\ufffe\uffff]/u.test(value)
}

function color(value) {
  return value === 'none' || (typeof value === 'string' && /^#?[\da-f]{6}([\da-f]{2})?$/i.test(value))
}

function object(value) { return value !== null && typeof value === 'object' && !Array.isArray(value) }

function checkFields(value, allowed, kind) {
  if (!object(value)) throw Error('Invalid ' + kind + '.')
  if (Object.keys(value).some(key => !allowed.includes(key))) {
    throw Error('This ' + kind + ' uses fields Studio cannot edit. Open it in Hive for Mac.')
  }
}

function checkId(value, ids) {
  if (!validText(value) || !value || ids?.has(value)) throw Error('Invalid or duplicate identifier.')
  ids?.add(value)
}

function checkTiming(fps, duration) {
  if (!Number.isInteger(fps) || !inRange(fps, 1, limits.fps) ||
      !Number.isInteger(duration) || !inRange(duration, 1, limits.duration)) {
    throw Error('Choose 1–240 fps and 1–1,000,000 whole frames.')
  }
}

function checkEasing(value) {
  if (!object(value) || Object.keys(value).length !== 1) throw Error('Invalid keyframe easing.')
  const [name] = Object.keys(value)
  const payload = value[name]
  if (name === 'cubic') {
    checkFields(payload, ['_0', '_1', '_2', '_3'], 'easing curve')
    if (!inRange(payload._0, 0, 1) || !coordinate(payload._1) ||
        !inRange(payload._2, 0, 1) || !coordinate(payload._3)) throw Error('Invalid easing curve.')
  } else if (!Object.hasOwn(curves, name) || !object(payload) || Object.keys(payload).length) {
    throw Error('Unrecognized easing preset.')
  }
}

function checkGradient(gradient) {
  checkFields(gradient, ['type', 'x1', 'y1', 'x2', 'y2', 'stops'], 'gradient')
  if (gradient.type !== 'linear') throw Error('Open this project in Hive for Mac to edit radial gradients.')
  if (![gradient.x1, gradient.y1, gradient.x2, gradient.y2].every(coordinate) ||
      !Array.isArray(gradient.stops) || !inRange(gradient.stops.length, 2, 256)) {
    throw Error('Use a linear gradient with finite endpoints and 2–256 stops.')
  }
  let previous = 0
  for (const stop of gradient.stops) {
    checkFields(stop, ['color', 'offset'], 'gradient stop')
    if (!color(stop.color) || !inRange(stop.offset, previous, 1)) throw Error('Invalid or unordered gradient stops.')
    previous = stop.offset
  }
}

// Scan complete SVG segments. Both SVG and the Mac parser can silently draw
// only a prefix when a command has missing or malformed parameters.
function validPath(path) {
  const parameters = { m: 2, l: 2, h: 1, v: 1, c: 6, s: 4, q: 4, t: 2, a: 7, z: 0 }
  const number = /[+-]?(?:\d+\.?\d*|\.\d+)(?:[eE][+-]?\d+)?/y
  let offset = 0, command
  function space() {
    while (offset < path.length && /[ \n\t\r]/.test(path[offset])) offset++
  }
  space()
  if (path[offset] !== 'm' && path[offset] !== 'M') return false
  while (offset < path.length) {
    const letter = path[offset].toLowerCase()
    const explicit = Object.hasOwn(parameters, letter)
    if (explicit) {
      command = letter
      offset++
      space()
    } else if (command === 'z') return false
    for (let i = 0; i < parameters[command]; i++) {
      if ((!explicit || i > 0) && path[offset] === ',') {
        offset++
        space()
      }
      if (command === 'a' && (i === 3 || i === 4)) {
        // Arc flags can be adjacent with no separator.
        if (path[offset] !== '0' && path[offset] !== '1') return false
        offset++
      } else {
        number.lastIndex = offset
        const token = number.exec(path)
        if (!token || !coordinate(Number(token[0]))) return false
        offset = number.lastIndex
      }
      space()
    }
  }
  return true
}

function checkLayer(layer, ids) {
  checkFields(layer, layerFields, 'layer')
  if (layer.type === 'image') imageSource(layer.imageData)
  else if (layer.imageData != null) throw Error('Unexpected image data on a vector layer.')
  checkId(layer.id, ids)
  if (typeof layer.type !== 'string' || !Object.hasOwn(kinds, layer.type) || advanced.some(key => layer[key] != null) ||
      typeof layer.clip !== 'boolean' || !['Normal','Multiply','Screen','Overlay','Add'].includes(layer.blend) || layer.blur < 0) {
    throw Error('Open this project in Hive for Mac. This layer uses an unsupported feature.')
  }
  if (!validText(layer.name) || !validText(layer.text, limits.text) || !validText(layer.fontFamily) ||
      !validText(layer.d, 262144) || !color(layer.fill) || !color(layer.stroke) ||
      !['butt', 'square', 'round'].includes(layer.lineCap) || !['round', 'bevel', 'miter'].includes(layer.lineJoin) ||
      !['hidden', 'locked', 'evenOdd'].every(key => typeof layer[key] === 'boolean')) {
    throw Error('Invalid layer text, visibility or paint.')
  }
  if (layer.type === 'path' && !validPath(layer.d)) throw Error('Invalid SVG path data.')
  if (layer.gradient != null) checkGradient(layer.gradient)
  for (const prop of properties) {
    if (!coordinate(layer[prop])) throw Error('Invalid layer geometry: ' + prop + ' must be a finite number.')
  }
  if (layer.width < 0 || layer.height < 0 || layer.strokeWidth < 0 || layer.radius < 0 ||
      !inRange(layer.opacity, 0, 1) || !Number.isInteger(layer.sides) || !inRange(layer.sides, 3, 256) ||
      !inRange(layer.innerRadius, 0, 1) || !inRange(layer.fontSize, 0, 1_000_000) || !coordinate(layer.fontWeight)) {
    throw Error('Invalid layer size, opacity or shape settings.')
  }
}

// Name the layer, timeline or track that failed, so a generated project can
// be fixed without searching the file for it.
function located(kind, name, check) {
  try { check() }
  catch (error) {
    if (typeof name === 'string' && name && validText(name)) error.message = kind + ' “' + name + '”: ' + error.message
    throw error
  }
}

function checkClip(clip, layerIds, clipIds, names = new Map()) {
  checkFields(clip, ['id', 'name', 'loop', 'fps', 'duration', 'tracks'], 'timeline')
  checkId(clip.id, clipIds)
  checkTiming(clip.fps, clip.duration)
  if (!validText(clip.name) || !['loop', 'once', 'pingpong'].includes(clip.loop) ||
      !Array.isArray(clip.tracks) || clip.tracks.length > layerIds.size * properties.size) {
    throw Error('Invalid timeline settings or unsupported tracks.')
  }
  const trackIds = new Set(), keyIds = new Set(), targets = new Set()
  for (const track of clip.tracks) located('Track', object(track) && (names.get(track.layerId) ?? track.layerId) + ' ' + track.prop, () => {
    checkFields(track, ['id', 'layerId', 'prop', 'keys'], 'track')
    checkId(track.id, trackIds)
    if (!properties.has(track.prop)) throw Error('Open this project in Hive for Mac to edit the animated property.')
    if (!layerIds.has(track.layerId) || !Array.isArray(track.keys)) throw Error('Invalid track or missing layer.')
    const target = track.layerId + '/' + track.prop
    if (targets.has(target)) throw Error('Duplicate track.')
    targets.add(target)
    if (keyIds.size + track.keys.length > limits.keys) throw Error('Studio supports up to 20,000 keyframes.')
    const frames = new Set()
    for (const key of track.keys) {
      checkFields(key, ['id', 'frame', 'value', 'easing'], 'keyframe')
      checkId(key.id, keyIds)
      if (!validFrame(clip, key.frame) || frames.has(key.frame) || !coordinate(key.value)) {
        throw Error('Out-of-range or duplicate keyframe at frame ' + key.frame + '.')
      }
      frames.add(key.frame)
      checkEasing(key.easing)
    }
  })
}

export function validateProject(project) {
  checkFields(project, ['version', 'name', 'boards'], 'project')
  if (project.version !== 1 || !validText(project.name)) throw Error('Choose a version 1 Hive project.')
  if (!Array.isArray(project.boards) || !inRange(project.boards.length, 1, limits.boards)) {
    throw Error('Studio supports 1–64 artboards per project.')
  }
  const boardIds = new Set()
  for (const board of project.boards) checkBoard(board, boardIds)
  return project
}

function checkBoard(board, boardIds) {
  checkFields(board, ['id', 'name', 'width', 'height', 'background', 'layers', 'clips', 'machine', 'game'], 'artboard')
  checkId(board.id, boardIds)
  if (!validText(board.name) || !color(board.background) || !inRange(board.width, 1, limits.dimension) ||
      !inRange(board.height, 1, limits.dimension)) throw Error('Check the artboard color and size (1–4096 pixels).')
  if (board.game != null) throw Error('Open this game in Hive for Mac.')
  if (!Array.isArray(board.clips) || !inRange(board.clips.length, 1, limits.clips)) {
    throw Error('Studio supports 1–128 timelines per artboard.')
  }
  if (!Array.isArray(board.layers) || board.layers.length > limits.layers) {
    throw Error('Studio supports up to 500 layers.')
  }
  const ids = new Set()
  for (const layer of board.layers) located('Layer', layer?.name, () => checkLayer(layer, ids))
  validateRig(board.layers)
  const clipIds = new Set()
  const names = new Map(board.layers.map(layer => [layer.id, layer.name]))
  for (const clip of board.clips) located('Timeline', clip?.name, () => checkClip(clip, ids, clipIds, names))
  validateMachine(board.machine, clipIds, ids, {checkFields, checkId, validText, coordinate})
}

export function parseProject(text) {
  if (typeof text !== 'string' || text.length > limits.bytes || new TextEncoder().encode(text).length > limits.bytes) {
    throw Error('Studio opens projects up to 8 MiB uncompressed.')
  }
  let project
  try { project = JSON.parse(text) }
  catch { throw Error('Could not read this file. Choose a valid .hive project.') }
  validateProject(project)
  // Mac sorts on sampling. Maintain that invariant here at import and edit
  // boundaries so playback can binary-search without touching authored data.
  for (const board of project.boards) {
    for (const clip of board.clips) for (const track of clip.tracks) track.keys.sort(byFrame)
  }
  return project
}

async function inflate(bytes) {
  if (bytes.length < 13) throw Error('Incomplete HivePack file.')
  const header = new DataView(bytes.buffer, bytes.byteOffset, 12)
  if (header.getUint16(6) !== 1) throw Error('Unsupported HivePack version.')
  const size = header.getUint32(8)
  if (!size || size > limits.bytes) throw Error('HivePack must expand to 1 byte–8 MiB.')
  if (typeof DecompressionStream === 'undefined') {
    throw Error('This browser cannot decompress HivePack. Save as .hive in Hive for Mac.')
  }
  // Bound each input chunk as well as the output. A decompressor can emit
  // many bytes during a single transform before a reader can cancel it.
  let offset = 12, used = 0
  const source = new ReadableStream({
    pull(controller) {
      if (offset >= bytes.length) return controller.close()
      controller.enqueue(bytes.subarray(offset, offset + 1024))
      offset += 1024
    },
  })
  const reader = source.pipeThrough(new DecompressionStream('deflate')).getReader()
  const output = new Uint8Array(size)
  try {
    while (true) {
      const { done, value } = await reader.read()
      if (done) break
      output.set(value, used)
      used += value.length
    }
    if (used !== size) throw Error('Wrong length.')
  } catch {
    await reader.cancel().catch(() => {})
    throw Error('This HivePack file is incomplete or damaged.')
  }
  return output
}

export async function decodeProject(bytes) {
  if (!(bytes instanceof Uint8Array) || bytes.length > limits.fileBytes) throw Error('Project file is too large.')
  if (String.fromCharCode(...bytes.subarray(0, 6)) === 'HIVEPK') {
    bytes = await inflate(bytes)
  }
  let text
  try { text = new TextDecoder('utf-8', { fatal: true }).decode(bytes) }
  catch { throw Error('This file contains invalid text. Choose a .hive or .hivepack file.') }
  return parseProject(text)
}
