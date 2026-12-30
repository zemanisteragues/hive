// SVG input is decoded as a standalone image and flattened onto a bounded
// canvas. Never append imported markup to the page or to an exported SVG.
const side = 4096
export async function imageLayer(file, board) {
  if (!file.size || file.size > 8 * 1024 * 1024) throw Error('Choose an image up to 8 MiB.')
  const ext = file.name.split('.').at(-1).toLowerCase()
  const mime = {svg:'image/svg+xml',jpg:'image/jpeg',jpeg:'image/jpeg',png:'image/png',webp:'image/webp'}[ext]
  if (!mime) throw Error('Choose a PNG, JPEG, WebP or SVG image.')
  if (ext === 'svg') {
    const source = await file.text()
    if (/<!DOCTYPE|<!ENTITY/i.test(source)) throw Error('Choose a static SVG without external references.')
    const doc = new DOMParser().parseFromString(source,'image/svg+xml')
    if (doc.documentElement.localName !== 'svg' || doc.querySelector('script,foreignObject,animate,animateTransform,set,iframe,parsererror')) {
      throw Error('Only static SVG artwork is supported. Export a still and try again.')
    }
  }
  const image = new Image()
  const url = URL.createObjectURL(new Blob([file],{type:mime}))
  try {
    image.src = url
    await image.decode()
    const w = image.naturalWidth, h = image.naturalHeight
    if (!w || !h || w > side || h > side) throw Error('Choose an image up to 4096 × 4096.')
    const canvas = document.createElement('canvas')
    canvas.width = w
    canvas.height = h
    canvas.getContext('2d').drawImage(image,0,0,w,h)
    const data = canvas.toDataURL('image/png')
    if (!data.startsWith('data:image/png;base64,')) throw Error('Image conversion failed.')
    const scale = Math.min(1,board.width/w,board.height/h)
    return { name:file.name.slice(0,160),width:w*scale,height:h*scale,x:board.width/2,y:board.height/2,
      fill:'none',imageData:data.split(',')[1] }
  } finally { URL.revokeObjectURL(url) }
}

export function imageSource(data) {
  if (typeof data !== 'string' || data.length < 64 || data.length % 4 || !/^[A-Za-z0-9+/]+={0,2}$/.test(data)) {
    throw Error('Invalid image data.')
  }
  if (data.startsWith('iVBORw0KGgo')) {
    const header = atob(data.slice(0,32))
    const end = atob(data.slice(-20))
    if (header.slice(8,16) !== '\x00\x00\x00\x0dIHDR' || !end.endsWith('\x00\x00\x00\x00IEND\xaeB\x60\x82')) {
      throw Error('Incomplete embedded PNG. Reimport the original image.')
    }
    const bytes = new DataView(Uint8Array.from(header,c => c.charCodeAt(0)).buffer)
    if ([16,20].every(i => bytes.getUint32(i) > 0 && bytes.getUint32(i) <= side)) {
      return 'data:image/png;base64,' + data
    }
  }
  throw Error('Studio opens embedded PNGs up to 4096 × 4096. Reimport the original image.')
}

// The outer SVG can render successfully even when an embedded PNG is broken.
// Verify decoded pixels before replacing a document or committing its draft.
export async function checkedImages(project) {
  const seen = new Set()
  for (const board of project.boards) for (const layer of board.layers) {
    if (layer.type !== 'image' || seen.has(layer.imageData)) continue
    const image = new Image()
    image.src = imageSource(layer.imageData)
    try { await image.decode() }
    catch { throw Error('Unreadable embedded PNG. Reimport the original image.') }
    finally { image.removeAttribute('src') }
    seen.add(layer.imageData)
  }
  return project
}
