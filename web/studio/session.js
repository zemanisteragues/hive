import { createLayer, id, limits, sample, setKey, removeKey, validateProject } from './model.js'

const historyBytes = 16 * 1024 * 1024

// Snapshots are taken per command (including a whole drag). The JSON string is
// shared with the undo stack and the draft writer until the next edit.
export class Session {
  constructor(project) {
    this.project = project
    this.json = JSON.stringify(project)
    this.baseline = this.json
    this.frame = 0
    this.selected = this.board.layers.at(-1)?.id ?? null
    this.auto = true
    this.past = []
    this.future = []
  }
  get board() { return this.project.boards[0] }
  get clip() { return this.board.clips[0] }
  get layer() { return this.board.layers.find(layer => layer.id === this.selected) }
  get pose() { return this.layer && sample(this.layer, this.clip, this.frame) }
  get dirty() { return this.json !== this.baseline }
  get tracks() { return this.clip.tracks.filter(t => t.layerId === this.selected) }
  get keys() { return this.tracks.flatMap(t => t.keys.filter(k => k.frame === this.frame)) }
  snapshot() { return { json: this.json, frame: this.frame, selected: this.selected } }

  restore({ json, frame, selected }) {
    this.project = JSON.parse(json)
    this.json = json
    this.frame = frame
    this.selected = selected
  }
  undo(redo = false) {
    const from = redo ? this.future : this.past
    const to = redo ? this.past : this.future
    if (!from.length) return
    to.push(this.snapshot())
    this.restore(from.pop())
  }
  commit(before) {
    validateProject(this.project)
    const json = JSON.stringify(this.project)
    if (json === this.json) return false
    if (new TextEncoder().encode(json).length > limits.bytes) throw Error('This edit would exceed the 8 MiB limit.')
    this.json = json
    this.past.push(before)
    this.future.length = 0
    let size = this.past.reduce((n, version) => n + version.json.length * 2, 0)
    while (this.past.length > 1 && (size > historyBytes || this.past.length > 100)) {
      size -= this.past.shift().json.length * 2
    }
    return true
  }

  // Auto-key seeds a starting pose the first time a property is animated.
  // With auto-key off, properties already on a track still follow the playhead.
  adjust(prop, value) {
    const layer = this.layer
    if (!layer || layer.locked) return
    const track = this.tracks.find(track => track.prop === prop)
    if (this.frame && this.auto && !track?.keys.length) setKey(this.clip, layer.id, prop, 0, layer[prop])
    if (track?.keys.length || this.auto && this.frame) setKey(this.clip, layer.id, prop, this.frame, value)
    else layer[prop] = value
  }
  toggle(prop) {
    if (!this.layer || this.layer.locked) return
    const value = this.pose[prop]
    if (removeKey(this.clip, this.selected, prop, this.frame)) {
      if (!this.tracks.some(t => t.prop === prop)) this.layer[prop] = value
    } else setKey(this.clip, this.selected, prop, this.frame, value)
  }
  keyPosition() {
    if (!this.layer || this.layer.locked) return
    const { x, y } = this.pose
    for (const [prop, value] of Object.entries({ x, y })) {
      if (this.frame && !this.tracks.some(t => t.prop === prop)) setKey(this.clip, this.selected, prop, 0, value)
      setKey(this.clip, this.selected, prop, this.frame, value)
    }
  }

  add(type, fields) {
    const { layers, width, height } = this.board
    const side = Math.max(1, Math.round(Math.min(width, height) / 4))
    const color = ['#8861EE', '#F37C69', '#4285E3', '#38AB91', '#F8BB43'][layers.length % 5]
    const offset = Math.min(side / 7, 22) * (layers.length % 4)
    const layer = createLayer(type, { x: width / 2 + offset, y: height / 2 + offset,
      width: side, height: side, fill: color, fontFamily: 'Arial', ...fields })
    if (type === 'text') Object.assign(layer, {
      text: 'Hello!', fontSize: Math.round(side * 0.56), width: side * 1.75, height: side * 0.65,
    })
    if (type === 'rect') layer.radius = Math.round(side / 9)
    if (type === 'polygon') layer.sides = 6
    const count = layers.filter(item => item.type === type).length
    if (count) layer.name += ' ' + (count + 1)
    layers.push(layer)
    this.selected = layer.id
  }
  arrange(action) {
    const layer = this.layer
    if (!layer || layer.locked) return
    const layers = this.board.layers, index = layers.indexOf(layer)
    if (action === 'remove') {
      layers.splice(index, 1)
      this.clip.tracks = this.clip.tracks.filter(track => track.layerId !== this.selected)
      this.selected = layers[Math.min(index, layers.length - 1)]?.id ?? null
    } else if (action === 'duplicate') {
      const copy = structuredClone(layer)
      copy.id = id()
      copy.name = layer.name.slice(0, 240) + ' copy'
      const offset = Math.min(this.board.width, this.board.height) / 32
      copy.x += offset
      copy.y += offset
      layers.splice(index + 1, 0, copy)
      for (const track of structuredClone(this.tracks)) {
        track.id = id()
        track.layerId = copy.id
        for (const key of track.keys) {
          key.id = id()
          if (['x','y'].includes(track.prop)) key.value += offset
        }
        this.clip.tracks.push(track)
      }
      this.selected = copy.id
    } else {
      const target = index + (action === 'up' ? 1 : -1)
      if (layers[target]) [layers[index], layers[target]] = [layers[target], layer]
    }
  }
}
