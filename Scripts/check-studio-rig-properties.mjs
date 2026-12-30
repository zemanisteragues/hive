// node --test Scripts/check-studio-rig-properties.mjs
import assert from 'node:assert/strict'
import { test } from 'node:test'
import { createLayer, createProject, parseProject, sampleLayers, setKey } from '../Studio/model.js'
import { Rig, bindBone, inverse, mapPoint, newMesh, setWeight, transform, validateRig, vertices } from '../Studio/rig.js'
import { warpPoint } from '../Studio/warp.js'

function near(actual, expected) {
  assert.equal(actual.length, expected.length)
  expected.forEach((n, i) => assert.ok(Math.abs(actual[i] - n) < 1e-9 * Math.max(1, Math.abs(n)),
    `index ${i}: expected ${n}, got ${actual[i]}`))
}

// An independent point-by-point construction. Rotate by changing the polar
// angle after applying the two scales and the horizontal shear.
function place(layer, [x,y]) {
  const { pivotX:u, pivotY:v } = layer
  const dy = (y-v)*layer.scaleY
  const dx = (x-u)*layer.scaleX + dy*Math.tan(layer.skewX*Math.PI/180)
  const radius = Math.hypot(dx,dy), angle = Math.atan2(dy,dx) + layer.rotation*Math.PI/180
  return [layer.x+u+radius*Math.cos(angle), layer.y+v+radius*Math.sin(angle)]
}

for (const [label,fields] of Object.entries({
  centered: {},
  reflected: { scaleX:-2, scaleY:0.5, pivotX:40 },
  inverted: { scaleY:-1.25, pivotY:-70, skewX:30 },
  'outside pivot': { scaleX:-0.75, scaleY:-4, pivotX:-225, pivotY:92, skewX:-45 },
  'thin artwork': { scaleX:0.01, scaleY:6, pivotX:8, pivotY:2.5, skewX:65 },
})) {
  for (const rotation of [-450.25,-90,-0.001,0,30,89.999,135,180,359.5]) {
    test(`local transform / ${label} / ${rotation} degrees`, () => {
      const layer = createLayer('rect',{ x:13, y:-9.5, rotation, ...fields })
      const matrix = transform(layer)
      const backward = inverse(matrix)
      assert.ok(backward)
      for (const point of [[layer.pivotX,layer.pivotY],[-50,50],[3.25,-19],[50,0]]) {
        const expected = place(layer,point)
        near(mapPoint(matrix,point), expected)
        near(mapPoint(backward,expected), point)
      }
    })
  }
}

for (const depth of [2,3,8,32,64,128]) {
  for (const order of ['parents first','leaves first','interleaved']) {
    test(`hierarchy / ${depth} levels / ${order}`, () => {
      const lock = Math.floor(depth/2)
      const chain = Array.from({length:depth}, (_,i) => createLayer('group',{
        id:String(i), parentId:i ? String(i-1) : null, x:i/4, y:3-i, pivotX:2, pivotY:-4,
        rotation:i%2 ? -17 : 11, scaleX:i%3 ? 1 : -1, locked:i === lock,
      }))
      const unrelated = createLayer('group',{id:'sibling',parentId:'0'})
      const input = order === 'leaves first' ? chain.toReversed() : order === 'interleaved'
        ? [...chain.filter((_,i) => i%2), ...chain.filter((_,i) => !(i%2))] : chain
      const siblingLast = order === 'interleaved'
      const rig = new Rig(siblingLast ? [...input,unrelated] : [unrelated,...input])
      const last = chain.at(-1).id
      assert.equal(rig.depth.get(last),depth-1)
      const expected = chain.map(l => l.id)
      expected.splice(siblingLast ? depth : 1,0,'sibling')
      assert.deepEqual(rig.ordered.map(l => l.id),expected)
      assert.deepEqual(rig.subtree(String(lock)), new Set(chain.slice(lock).map(l => l.id)))
      assert.deepEqual(rig.locked, rig.subtree(String(lock)))
      near(mapPoint(rig.world(last),[10,-7]), chain.reduceRight((p,l) => place(l,p), [10,-7]))
    })
  }
}

// Bind in a translated rest pose and move both the skeleton and its parent.
// Blend the two independently posed points plus the unassigned rest fraction
// in parent space. This avoids using the production inverse or skinning math.
for (const angle of [-135,-32,15,60,90,180]) {
  for (const [a,b] of [[1,0],[0,1],[0.5,0.5],[0.25,0.5],[0.1,0.05]]) {
    test(`skinning / ${angle} degrees / influences ${a} and ${b}`, () => {
      const root = createLayer('group',{id:'root',rotation:27,x:48,scaleX:-2})
      const art = createLayer('rect',{id:'art',parentId:'root',x:18,y:-14,width:80,height:40,
        rotation:17,scaleY:-1.25,mesh:newMesh(2,1)})
      const left = createLayer('bone',{id:'left',parentId:'root',x:-20,y:5})
      const right = createLayer('bone',{id:'right',parentId:'root',x:10,y:30})
      const layers = [art,left,root,right], rest = new Rig(layers)
      art.mesh.offsets[1] = [0.125,0.25]
      for (const [bone,weight] of [[left,a],[right,b]]) {
        bindBone(rest,art,bone.id)
        setWeight(art.mesh,bone.id,1,weight)
      }
      left.rotation = angle
      right.x += angle/5
      right.scaleY = 0.75
      root.rotation = -15
      root.y = 50
      validateRig(layers)
      const [x,y] = place(art,[10,-10])
      const p = place(left,[x+20,y-5]), q = place(right,[x-10,y-30])
      const expected = [x,y].map((v,i) => v*(1-a-b) + p[i]*a + q[i]*b)
      const posed = vertices(new Rig(layers),art)
      near(place(art,posed[1].point),expected)
      near(mapPoint(posed[1].matrix,[10,-10]),posed[1].point)
      near(posed[0].point,[-40,-20])
    })
  }
}

// Probe both halves of the final cell and the outer edges with known convex
// combinations of its four corners. The grid is deliberately non-affine.
for (const [columns,rows] of [[1,1],[1,8],[8,1],[3,5],[8,8]]) {
  for (const [label,dx,dy,weights] of [
    ['upper triangle',0.75,0.25,[0.25,0.5,0,0.25]],
    ['lower triangle',0.25,0.625,[0.375,0,0.375,0.25]],
    ['shared diagonal',0.25,0.25,[0.75,0,0,0.25]],
    ['right edge',1,0.625,[0,0.375,0,0.625]],
    ['bottom edge',0.5,1,[0,0,0.5,0.5]],
    ['last vertex',1,1,[0,0,0,1]],
  ]) {
    test(`warp / ${columns} by ${rows} / ${label}`, () => {
      const mesh = newMesh(columns,rows)
      const points = mesh.offsets.map((_,i) => [i*i - 7, (i*13)%17])
      const n = points.length
      const corners = [n-columns-3,n-columns-2,n-2,n-1]
      const expected = [0,1].map(axis => corners.reduce((sum,i,j) => sum + points[i][axis]*weights[j],0))
      near(warpPoint(mesh,points,columns-1+dx,rows-1+dy),expected)
    })
  }
}

for (const [requested,expected] of [
  [0,[0.5,0.25,0]], [0.125,[0.5,0.25,0.125]], [0.25,[0.5,0.25,0.25]],
  [0.625,[0.25,0.125,0.625]], [0.8125,[0.125,0.0625,0.8125]], [1,[0,0,1]],
]) {
  test(`weight redistribution / third bone takes ${requested}`, () => {
    const mesh = newMesh(1,1)
    const art = createLayer('ellipse',{mesh})
    const bones = ['a','b','c'].map(id => createLayer('bone',{id}))
    const rig = new Rig([art,...bones])
    for (const bone of bones) bindBone(rig,art,bone.id)
    setWeight(mesh,'a',0,0.5)
    setWeight(mesh,'b',0,0.25)
    setWeight(mesh,'c',0,requested)
    near(mesh.bindings.map(b => b.weights[0]),expected)
    for (const binding of mesh.bindings) assert.deepEqual(binding.weights.slice(1),[0,0,0])
    validateRig([art,...bones])
  })
}

for (const axis of ['scaleX','scaleY']) {
  for (const target of ['bone','artwork','ancestor']) {
    test(`binding rejects collapsed ${target} ${axis} without modifying the mesh`, () => {
      const art = createLayer('polygon',{mesh:newMesh()})
      const parent = createLayer('group')
      const bone = createLayer('bone',{parentId:parent.id})
      const layers = [bone,art,parent]
      bindBone(new Rig(layers),art,bone.id)
      setWeight(art.mesh,bone.id,3,0.7)
      const saved = structuredClone(art.mesh)
      const layer = {bone,artwork:art,ancestor:parent}[target]
      layer[axis] = 0
      assert.throws(() => bindBone(new Rig(layers),art,bone.id),/nonzero scale/)
      assert.deepEqual(art.mesh,saved)
    })
  }
}

// 1,000^102 is representable as a double. One more factor of 1,000 overflows.
function deepScene() {
  const project = createProject()
  const board = project.boards[0]
  for (let i = 0; i < 102; i++) {
    board.layers.push(createLayer('group',{id:String(i),parentId:i ? String(i-1) : null,scaleX:1000}))
  }
  const branch = createLayer('group',{id:'branch',parentId:'101'})
  const child = createLayer('rect',{id:'child',parentId:'branch'})
  board.layers.push(branch, child, createLayer('ellipse',{id:'sibling',parentId:'101'}))
  return { project, board, branch, child }
}

for (const prop of ['scaleX','x']) {
  test(`project import rejects overflow in a composed ${prop} even with finite layer fields`, () => {
    const {project,branch} = deepScene()
    branch[prop] = 1000
    assert.throws(() => parseProject(JSON.stringify(project)), /transforms overflow/)
  })
}

test('near-limit reflected transforms and intentional zero scales remain valid', () => {
  const {project,branch,child} = deepScene()
  branch.scaleX = -100
  child.scaleX = 0
  const rig = new Rig(parseProject(JSON.stringify(project)).boards[0].layers)
  assert.equal(rig.overflowed,false)
  near(rig.world('branch'),[-1e308,0,0,1,0,0])
  assert.equal(rig.world('child')[0],0)
  assert.equal(rig.byId.get('child').hidden,false)
})

test('a Bézier overshoot hides only its overflowing subtree and the next safe frame recovers', () => {
  const {project,board,branch} = deepScene()
  const clip = board.clips[0]
  setKey(clip,branch.id,'scaleX',0,1,{cubic:{_0:0.25,_1:1000,_2:0.75,_3:1000}})
  setKey(clip,branch.id,'scaleX',90,2)
  const source = JSON.stringify(project)
  const {layers} = parseProject(source).boards[0]
  const poses = sampleLayers(layers,clip,45)
  const rig = new Rig(poses)
  assert.equal(rig.overflowed,true)
  assert.deepEqual(rig.ordered.filter(l => l.hidden).map(l => l.id),['branch','child'])
  assert.ok(rig.ordered.every(l => rig.world(l.id).every(Number.isFinite)))
  assert.equal(inverse(rig.world('child')),null)
  assert.equal(rig.byId.get('child').parentId,'branch')
  assert.ok(poses.every(l => !l.hidden))
  for (const frame of [0,90]) {
    const recovered = new Rig(sampleLayers(layers,clip,frame))
    assert.equal(recovered.overflowed,false)
    assert.ok(recovered.ordered.every(l => !l.hidden))
  }
  assert.equal(JSON.stringify(project),source)
})

test('an overflowing bone leaves its weight at rest while independent bones still deform the mesh', () => {
  const {board,branch,child} = deepScene()
  child.type = 'bone'
  const art = createLayer('rect',{id:'art',mesh:newMesh(1,1)})
  const other = createLayer('bone',{id:'other'})
  const rest = new Rig([art,other,{...child,parentId:null}])
  for (const bone of [child,other]) {
    bindBone(rest,art,bone.id)
    setWeight(art.mesh,bone.id,0,0.5)
  }
  branch.scaleX = 1000
  other.x = 20
  const rig = new Rig([...board.layers,art,other])
  const [posed] = vertices(rig,art)
  near(posed.point,[-40,-50])
  near(posed.matrix,[1,0,0,1,10,0])
})
