import { Rig } from './rig.js'
import { createLayer, createProject, id, limits, sample, setKey, removeKey, validateProject } from './model.js'

const historyBytes = 16 * 1024 * 1024

// Snapshots are taken per command (including a whole drag). The JSON string is
// shared with the undo stack and the draft writer until the next edit.
export class Session {
  constructor(project) {
    this.project = project
    this.json = JSON.stringify(project)
    this.baseline = this.json
    this.boardIndex = 0
    this.clipIndex = 0
    this.frame = 0
    this.selected = this.board.layers.at(-1)?.id ?? null
    this.auto = true
    this.past = []
    this.future = []
  }
  get board() { return this.project.boards[this.boardIndex] }
  get clip() { return this.board.clips[this.clipIndex] }
  get layer() { return this.board.layers.find(layer => layer.id === this.selected) }
  get editable() {
    const layer = this.layer
    return !!layer && !layer.locked && !this.isLockedByParent(layer)
  }
  get pose() { return this.layer && sample(this.layer, this.clip, this.frame) }
  get dirty() { return this.json !== this.baseline }
  get tracks() { return this.clip.tracks.filter(t => t.layerId === this.selected) }
  get keys() { return this.tracks.flatMap(t => t.keys.filter(k => k.frame === this.frame)) }
  // Live edits need only the ancestor flags. Leave the child's own lock intact
  // and avoid computing world transforms on every pointer movement.
  isLockedByParent(layer) {
    if (layer?.parentId == null) return false
    const byId = new Map()
    for (const item of this.board.layers) byId.set(item.id,item)
    for (let remaining = byId.size; layer.parentId != null; remaining--) {
      if (!remaining) return true
      layer = byId.get(layer.parentId)
      if (!layer || layer.locked) return true
    }
    return false
  }
  snapshot() {
    const { json, boardIndex, clipIndex, frame, selected } = this
    return { json, boardId: this.board.id, boardIndex, clipIndex, frame, selected }
  }

  restore({ json, boardIndex, clipIndex, frame, selected }) {
    this.boardIndex = boardIndex
    this.clipIndex = clipIndex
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

  // Navigation does not change the document or enter the undo stack. An edit
  // snapshot records the active board and clip as well as its frame and layer.
  activate(boardIndex, clipIndex = 0) {
    const board = this.project.boards[boardIndex]
    if (!Number.isInteger(boardIndex) || !Number.isInteger(clipIndex) || !board?.clips[clipIndex]) {
      throw Error('Choose a valid artboard and timeline.')
    }
    if (boardIndex !== this.boardIndex || !this.layer) this.selected = board.layers.at(-1)?.id ?? null
    this.boardIndex = boardIndex
    this.clipIndex = clipIndex
    this.frame = 0
  }

  manage(kind, action, name) {
    if (!['board','clip'].includes(kind)) throw Error('Unknown project item.')
    const isBoard = kind === 'board'
    const list = isBoard ? this.project.boards : this.board.clips
    const current = isBoard ? this.boardIndex : this.clipIndex
    const item = list[current]
    if (action === 'remove') {
      if (list.length === 1) throw Error('Keep at least one artboard and timeline.')
      if (!isBoard && this.board.machine.states.some(s => s.clipId === item.id))
        throw Error('Remove the associated state in Interactions before deleting this timeline.')
      list.splice(current, 1)
    } else {
      const title = name?.trim()
      if (!title || title.length > limits.name) throw Error('Enter a name up to 256 characters.')
      if (action === 'rename') {
        item.name = title
        return
      }
      if (list.length >= (isBoard ? limits.boards : limits.clips)) throw Error('Project item limit reached.')
      const { width, height } = this.board, { fps, duration } = this.clip
      let next
      if (action === 'new') {
        const blank = createProject('', width, height, fps, duration).boards[0]
        next = isBoard ? blank : blank.clips[0]
      } else if (action === 'duplicate') {
        next = structuredClone(item)
        next.id = id()
        if (isBoard) {
          const ids = new Map()
          for (const layer of next.layers) {
            ids.set(layer.id, id())
            layer.id = ids.get(layer.id)
          }
          reconnect(next.layers, ids)
          const clipMap = new Map()
          for (const clip of next.clips) {
            clipMap.set(clip.id,id())
            clip.id = clipMap.get(clip.id)
            for (const track of clip.tracks) track.layerId = ids.get(track.layerId)
            renewKeys(clip.tracks)
          }
          for (const state of next.machine.states) state.clipId = clipMap.get(state.clipId)
          for (const listener of next.machine.listeners) if (listener.layerId) listener.layerId = ids.get(listener.layerId)
        } else renewKeys(next.tracks)
      } else throw Error('Unknown project action.')
      next.name = title
      list.splice(current + 1, 0, next)
    }
    const index = action === 'remove' ? Math.min(current, list.length - 1) : current + 1
    if (isBoard) {
      this.selected = null
      this.activate(index)
    } else this.activate(this.boardIndex, index)
  }

  // Auto-key seeds a starting pose the first time a property is animated.
  // With auto-key off, properties already on a track still follow the playhead.
  adjust(prop, value) {
    if (!this.editable) return
    const layer = this.layer
    const track = this.tracks.find(track => track.prop === prop)
    if (this.frame && this.auto && !track?.keys.length) setKey(this.clip, layer.id, prop, 0, layer[prop])
    if (track?.keys.length || this.auto && this.frame) setKey(this.clip, layer.id, prop, this.frame, value)
    else layer[prop] = value
  }
  toggle(prop) {
    if (!this.editable) return
    const value = this.pose[prop]
    if (removeKey(this.clip, this.selected, prop, this.frame)) {
      if (!this.tracks.some(t => t.prop === prop)) this.layer[prop] = value
    } else setKey(this.clip, this.selected, prop, this.frame, value)
  }
  keyPosition() {
    if (!this.editable) return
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
    if (type === 'bone') Object.assign(layer, { height: 16, fill:'#FFBC68', stroke:'#522F12', strokeWidth:1 })
    if (type === 'group') {
      const selected = this.layer, pose = this.pose
      Object.assign(layer, { x:0, y:0, fill:'none' })
      if (this.editable) {
        // Translate the base and every authored pose into the new local space.
        // This gives the group a useful mask and origin without moving artwork.
        Object.assign(layer,{ x:pose.x, y:pose.y, width:Math.abs(pose.width), height:Math.abs(pose.height) })
        if (selected.parentId != null) layer.parentId = selected.parentId
        selected.parentId = layer.id
        selected.x -= layer.x
        selected.y -= layer.y
        for (const clip of this.board.clips) for (const track of clip.tracks) {
          if (track.layerId === selected.id && ['x','y'].includes(track.prop)) {
            for (const key of track.keys) key.value -= layer[track.prop]
          }
        }
        layers.splice(layers.indexOf(selected),0,layer)
        this.selected = layer.id
        return
      }
    }
    if (type === 'rect') layer.radius = Math.round(side / 9)
    if (type === 'polygon') layer.sides = 6
    const count = layers.filter(item => item.type === type).length
    if (count) layer.name += ' ' + (count + 1)
    layers.push(layer)
    this.selected = layer.id
  }
  arrange(action) {
    const layer = this.layer
    if (!layer) return
    const layers = this.board.layers, index = layers.indexOf(layer)
    const rig = new Rig(layers)
    if (rig.locked.has(layer.id)) return
    const ids = rig.subtree(layer.id)
    if (action === 'remove') {
      if (this.board.machine.listeners.some(l => ids.has(l.layerId)))
        throw Error('Remove the associated transition in Interactions before deleting this layer.')
      if (layers.some(l => !ids.has(l.id) && l.mesh?.bindings.some(b => ids.has(b.bone)))) {
        throw Error('Unbind this bone from its mesh before deleting it.')
      }
      if (layers.some(l => ids.has(l.id) && l.locked)) throw Error('Unlock child layers before deleting this group.')
      this.board.layers = layers.filter(l => !ids.has(l.id))
      for (const clip of this.board.clips) clip.tracks = clip.tracks.filter(track => !ids.has(track.layerId))
      this.selected = this.board.layers[Math.min(index, this.board.layers.length - 1)]?.id ?? null
    } else if (action === 'duplicate') {
      const copies = structuredClone(rig.ordered.filter(l => ids.has(l.id)))
      const mapping = new Map(copies.map(l => [l.id,id()]))
      for (const item of copies) item.id = mapping.get(item.id)
      reconnect(copies, mapping)
      const [copy] = copies
      copy.name = Array.from(layer.name).slice(0, 125).join('') + ' copy'
      const offset = Math.min(this.board.width, this.board.height) / 32
      copy.x += offset
      copy.y += offset
      layers.splice(index + 1, 0, ...copies)
      for (const clip of this.board.clips) {
        const tracks = structuredClone(clip.tracks.filter(track => ids.has(track.layerId)))
        renewKeys(tracks)
        for (const track of tracks) {
          track.layerId = mapping.get(track.layerId)
          if (track.layerId === copy.id && ['x','y'].includes(track.prop)) {
            for (const key of track.keys) key.value += offset
          }
          clip.tracks.push(track)
        }
      }
      this.selected = copy.id
    } else {
      const siblings = rig.children.get(layer.parentId ?? null)
      const sibling = siblings[siblings.indexOf(layer) + (action === 'up' ? 1 : -1)]
      const target = layers.indexOf(sibling)
      if (target >= 0) [layers[index],layers[target]] = [sibling,layer]
    }
  }
}

function reconnect(layers, ids) {
  for (const layer of layers) {
    if (ids.has(layer.parentId)) layer.parentId = ids.get(layer.parentId)
    for (const binding of layer.mesh?.bindings ?? []) {
      if (ids.has(binding.bone)) binding.bone = ids.get(binding.bone)
    }
  }
}

function renewKeys(tracks) {
  for (const track of tracks) {
    track.id = id()
    for (const key of track.keys) key.id = id()
  }
}
