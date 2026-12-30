// GIF89a. Each frame gets a local, frequency-weighted palette so that changing
// fills retain their colors. The renderer has already composited transparency.
const little = n => [n & 255, n >> 8]
const text = value => new TextEncoder().encode(value)

function indexed(pixels) {
  const bins = new Array(32768)
  const keys = new Uint16Array(pixels.length / 4)
  for (let i = 0; i < pixels.length; i += 4) {
    const r = pixels[i], g = pixels[i + 1], b = pixels[i + 2]
    const key = (r >> 3) << 10 | (g >> 3) << 5 | (b >> 3)
    keys[i / 4] = key
    const bin = bins[key] ??= { sum: [0,0,0], count: 0, index: 0 }
    bin.sum[0] += r
    bin.sum[1] += g
    bin.sum[2] += b
    bin.count++
  }

  const palette = new Uint8Array(256 * 3)
  let index = 0
  function partition(colors, slots) {
    const sum = [0,0,0], low = [255,255,255], high = [0,0,0]
    let count = 0
    for (const bin of colors) {
      count += bin.count
      for (let c = 0; c < 3; c++) {
        const value = bin.sum[c] / bin.count
        sum[c] += bin.sum[c]
        low[c] = Math.min(low[c], value)
        high[c] = Math.max(high[c], value)
      }
    }
    if (slots === 1 || colors.length === 1) {
      palette.set(sum.map(value => Math.round(value / count)), index * 3)
      for (const bin of colors) bin.index = index
      index++
      return
    }
    const range = high.map((max, c) => max - low[c])
    const axis = range.indexOf(Math.max(...range))
    colors.sort((a,b) => a.sum[axis] / a.count - b.sum[axis] / b.count)
    let cut = 0, total = 0
    while (cut < colors.length - 1 && total < count / 2) total += colors[cut++].count
    // Reserve enough entries on each side to preserve every distinct bin if it fits.
    const left = Math.max(1, Math.min(cut, Math.max(Math.floor(slots / 2), slots - colors.length + cut)))
    partition(colors.slice(0,cut), left)
    partition(colors.slice(cut), slots - left)
  }
  const colors = bins.filter(Boolean)
  partition(colors, Math.min(256, colors.length))
  const indices = new Uint8Array(keys.length)
  for (let i = 0; i < keys.length; i++) indices[i] = bins[keys[i]].index
  return { palette, indices }
}

function compressed(indices) {
  // 8-bit LZW, clear code 256 and end code 257. A GIF data block holds 255 bytes.
  const output = new Uint8Array(indices.length * 2 + 32)
  const codes = new Map()
  let size = 9, next = 258, current = indices[0], buffer = 0, bits = 0, offset = 0
  function write(code) {
    buffer |= code << bits
    bits += size
    while (bits >= 8) {
      output[offset++] = buffer & 255
      buffer >>>= 8
      bits -= 8
    }
    // The decoder creates its first dictionary entry after reading two codes.
    if (size < 12 && next === 1 << size) size++
  }
  write(256)
  for (let i = 1; i < indices.length; i++) {
    const value = indices[i], pair = current * 256 + value
    if (codes.has(pair)) {
      current = codes.get(pair)
      continue
    }
    write(current)
    if (next < 4096) codes.set(pair, next++)
    else {
      write(256)
      codes.clear()
      size = 9
      next = 258
    }
    current = value
  }
  write(current)
  write(257)
  if (bits) output[offset++] = buffer
  const blocks = new Uint8Array(offset + Math.ceil(offset / 255) + 1)
  let position = 0
  for (let start = 0; start < offset; start += 255) {
    const chunk = output.subarray(start, Math.min(start + 255, offset))
    blocks[position++] = chunk.length
    blocks.set(chunk, position)
    position += chunk.length
  }
  return blocks
}

export function gifWriter(width, height, repeat) {
  const extent = [...little(width), ...little(height)]
  const parts = [text('GIF89a'), Uint8Array.of(...extent, 0x70, 0, 0)]
  if (repeat) parts.push(Uint8Array.of(33,255,11), text('NETSCAPE2.0'), Uint8Array.of(3,1,0,0,0))
  return {
    append(pixels, delay) {
      const { palette, indices } = indexed(pixels)
      const data = compressed(indices)
      parts.push(Uint8Array.of(33,249,4,4,...little(delay),0,0, 44,0,0,0,0,...extent,0x87), palette, Uint8Array.of(8), data)
      return data.length + palette.length + 19
    },
    finish() { return new Blob([...parts, Uint8Array.of(59)], { type: 'image/gif' }) },
  }
}
