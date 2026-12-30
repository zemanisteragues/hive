// Project v1 serializes CGAffineTransform as [a,b,c,d,tx,ty] and CGPoint as
// [x,y]. Keep these arrays in document order throughout binding and playback.
const identity = [1,0,0,1,0,0]
// A sentinel by reference. An ordinary authored zero scale remains valid.
const collapsed = Object.freeze([0,0,0,0,0,0])

export function compose([a,b,c,d,x,y], [e,f,g,h,u,v]) {
  return [a*e+c*f, b*e+d*f, a*g+c*h, b*g+d*h, a*u+c*v+x, b*u+d*v+y]
}

export function transform(layer) {
  const angle = layer.rotation * Math.PI / 180, skew = Math.tan(layer.skewX * Math.PI / 180)
  const cos = Math.cos(angle), sin = Math.sin(angle)
  const a = cos * layer.scaleX, b = sin * layer.scaleX
  const c = (cos*skew - sin) * layer.scaleY, d = (sin*skew + cos) * layer.scaleY
  const { x, y, pivotX: u, pivotY: v } = layer
  return [a,b,c,d, x+u-a*u-c*v, y+v-b*u-d*v]
}

export function mapPoint([a,b,c,d,x,y], [u,v]) { return [a*u+c*v+x, b*u+d*v+y] }

export function inverse(matrix) {
  if (!Array.isArray(matrix) || matrix.length !== 6 ||
      !matrix.every(n => Number.isFinite(n) && Math.abs(n) <= 1e12)) return null
  const [a,b,c,d,x,y] = matrix, det = a*d-b*c
  if (Math.abs(det) <= 1e-12) return null
  return [d/det,-b/det,-c/det,a/det,(c*y-d*x)/det,(b*x-a*y)/det]
}

// Traverse from roots, so children may precede their parent in a native file.
// Every layer has a single parent. Leftover layers belong to unreachable cycles.
export class Rig {
  constructor(layers) {
    this.byId = new Map(layers.map(l => [l.id, l]))
    this.children = new Map()
    this.ordered = []
    this.depth = new Map()
    this.matrices = new Map()
    this.locked = new Set()
    for (const layer of layers) {
      const parent = layer.parentId ?? null
      if (parent != null && !this.byId.has(parent)) throw Error('Missing parent layer.')
      if (!this.children.has(parent)) this.children.set(parent, [])
      this.children.get(parent).push(layer)
    }
    this.overflowed = false
    const visit = (parent, level, parentWorld) => {
      for (const layer of this.children.get(parent) ?? []) {
        if (level >= 128) throw Error('Studio supports up to 128 nested layers.')
        let world = parentWorld === collapsed ? collapsed : compose(parentWorld, transform(layer))
        let pose = layer
        if (world === collapsed || !world.every(Number.isFinite)) {
          // Valid endpoints can still overshoot during sampling. Keep all
          // descendants hidden for this pose without editing authored layers.
          this.overflowed = true
          pose = { ...layer, hidden:true }
          this.byId.set(layer.id, pose)
          world = collapsed
        }
        this.matrices.set(layer.id, world)
        this.ordered.push(pose)
        this.depth.set(layer.id, level)
        if (layer.locked || this.locked.has(parent)) this.locked.add(layer.id)
        visit(layer.id, level + 1, world)
      }
    }
    visit(null, 0, identity)
    if (this.ordered.length !== layers.length) throw Error('Circular parent reference.')
  }

  world(id) { return this.matrices.get(id) ?? identity }

  subtree(id) {
    const ids = new Set([id])
    for (const layer of this.ordered) if (ids.has(layer.parentId)) ids.add(layer.id)
    return ids
  }
}

export function newMesh(columns = 2, rows = 2) {
  if (![columns,rows].every(n => Number.isInteger(n) && n >= 1 && n <= 8)) throw Error('Choose 1–8 mesh cells per axis.')
  return { columns, rows, offsets: Array.from({ length: (columns+1)*(rows+1) }, () => [0,0]), bindings: [] }
}

export function supportsMesh(layer) {
  return ['rect','ellipse','star','polygon','image'].includes(layer.type) ||
    (layer.type === 'path' && /^[MLZ0-9.,\s+eE-]+$/.test(layer.d) && layer.d.length <= 32768)
}

export function validateRig(layers) {
  const rig = new Rig(layers)
  if (rig.overflowed) throw Error('Layer transforms overflow. Reduce the scales or nesting depth.')
  for (const layer of layers) {
    const mesh = layer.mesh
    if (mesh == null) continue
    if (!supportsMesh(layer)) throw Error('Use Hive for Mac to deform this kind of artwork.')
    if (typeof mesh !== 'object' || Array.isArray(mesh) ||
        Object.keys(mesh).some(k => !['columns','rows','offsets','bindings'].includes(k)) ||
        ![mesh.columns,mesh.rows].every(n => Number.isInteger(n) && n >= 1 && n <= 8) ||
        !Array.isArray(mesh.offsets) || mesh.offsets.length !== (mesh.columns+1)*(mesh.rows+1) ||
        !mesh.offsets.every(p => Array.isArray(p) && p.length === 2 && p.every(n => Number.isFinite(n) && Math.abs(n) <= 1e9)) ||
        !Array.isArray(mesh.bindings) || mesh.bindings.length > 16) throw Error('Invalid mesh grid.')
    const bones = new Set(), total = mesh.offsets.map(() => 0)
    for (const binding of mesh.bindings) {
      if (!binding || Object.keys(binding).some(k => !['bone','layerToBone','weights'].includes(k)) ||
          rig.byId.get(binding.bone)?.type !== 'bone' || bones.has(binding.bone) ||
          !inverse(binding.layerToBone) || !Array.isArray(binding.weights) || binding.weights.length !== total.length) {
        throw Error('Invalid mesh binding.')
      }
      bones.add(binding.bone)
      binding.weights.forEach((value, i) => {
        if (!Number.isFinite(value) || value < 0 || value > 1 || (total[i] += value) > 1.00000001) {
          throw Error('Invalid bone weights.')
        }
      })
    }
  }
}

export function bindBone(rig, layer, bone) {
  const { bindings, offsets } = layer.mesh
  if (rig.byId.get(bone)?.type !== 'bone') throw Error('Select a bone to bind.')
  const parent = inverse(rig.world(bone))
  const layerToBone = parent && compose(parent, rig.world(layer.id))
  if (!inverse(layerToBone)) throw Error('Use nonzero scale when binding a bone.')
  const old = bindings.find(b => b.bone === bone)
  if (old) old.layerToBone = layerToBone
  else {
    if (bindings.length >= 16) throw Error('Each mesh supports up to 16 bones.')
    bindings.push({ bone, layerToBone, weights: offsets.map(() => 0) })
  }
}

export function setWeight(mesh, bone, index, value) {
  const target = mesh.bindings.find(b => b.bone === bone)
  if (!target || !Number.isInteger(index) || !mesh.offsets[index] ||
      !Number.isFinite(value) || value < 0 || value > 1) throw Error('Choose a binding, point and weight from 0 to 100%.')
  const others = mesh.bindings.filter(b => b !== target)
  const total = others.reduce((n,b) => n + b.weights[index], 0)
  if (total > 1-value) for (const b of others) b.weights[index] *= (1-value) / total
  target.weights[index] = value
}

// The unassigned weight belongs to the layer. Caching the resulting affine
// map per vertex also lets the editor drag a posed vertex back into rest space.
export function vertices(rig, layer) {
  const mesh = layer.mesh
  const inverseWorld = inverse(rig.world(layer.id))
  const poses = []
  if (inverseWorld) for (const {bone,layerToBone,weights} of mesh.bindings) {
    const world = rig.world(bone)
    if (world === collapsed) continue
    const pose = compose(inverseWorld, compose(world, layerToBone))
    if (pose.every(Number.isFinite)) poses.push({ pose, weights })
  }
  const stride = mesh.columns + 1
  return mesh.offsets.map(([dx,dy], i) => {
    const x = i % stride / mesh.columns, y = Math.floor(i / stride) / mesh.rows
    const local = [(x + dx - 0.5) * layer.width, (y + dy - 0.5) * layer.height]
    const matrix = [...identity]
    for (const { pose,weights } of poses) {
      if (!weights[i]) continue
      for (let j = 0; j < 6; j++) matrix[j] += (pose[j] - identity[j]) * weights[i]
    }
    const point = mapPoint(matrix, local)
    if (point.some(v => !Number.isFinite(v) || Math.abs(v) >= 1e12)) return { point:local, matrix:identity }
    return { point, matrix }
  })
}
