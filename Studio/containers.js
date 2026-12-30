// Small, non-streaming muxers for Studio's constrained WebCodecs outputs.
// Video frames arrive in display order. Audio is always 48 kHz stereo.
// Chunk payloads are kept separate until the final Blob to bound peak memory.
const bytes = (...values) => Uint8Array.of(...values)
const zeros = length => new Uint8Array(length)
const text = value => new TextEncoder().encode(value)
const u16 = value => bytes(value >>> 8, value)
const u32 = value => bytes(value >>> 24, value >>> 16, value >>> 8, value)
const byteCount = parts => parts.reduce((size, part) => size + part.length, 0)

function join(...parts) {
  const result = new Uint8Array(byteCount(parts))
  let offset = 0
  for (const part of parts) {
    result.set(part, offset)
    offset += part.length
  }
  return result
}

function float64(n) {
  const data = zeros(8)
  new DataView(data.buffer).setFloat64(0, n)
  return data
}

const box = (name, ...parts) => join(u32(8 + byteCount(parts)), text(name), ...parts)
const full = (name, flags, ...parts) => box(name, u32(flags), ...parts)
const matrix = join(u32(65536), zeros(12), u32(65536), zeros(12), u32(1 << 30))
const sampleEntry = join(zeros(6), u16(1))

function avcEntry({ width, height, video }) {
  if (!video.config) throw Error('The H.264 encoder did not provide an AVC configuration.')
  return box('avc1', sampleEntry, zeros(16), u16(width), u16(height),
    u32(72 << 16), u32(72 << 16), zeros(4), u16(1), zeros(32), u16(24), u16(65535),
    box('avcC', video.config))
}

function aacEntry(track) {
  function descriptor(tag, ...parts) {
    if (byteCount(parts) >= 128) throw Error('Unsupported AAC configuration.')
    return join(bytes(tag, byteCount(parts)), ...parts)
  }
  const decoder = descriptor(4, bytes(0x40,0x15,0,0,0), u32(128000), u32(128000),
    descriptor(5, track.config ?? bytes(0x11,0x90)))
  return box('mp4a', sampleEntry, zeros(8), u16(2), u16(16), zeros(4), u32(48000 * 65536),
    full('esds', 0, descriptor(3, bytes(0,2,0), decoder, descriptor(6, bytes(2)))))
}

function mp4Track(movie, track, offset, duration) {
  const sound = track === movie.audio
  const id = sound ? 2 : 1
  const timescale = sound ? 48000 : movie.fps
  const delta = sound ? 1024 : 1
  const { samples } = track
  const header = full('tkhd', 7, zeros(8), u32(id), zeros(4), u32(duration), zeros(12),
    u16(sound ? 256 : 0), zeros(2), matrix, u32(sound ? 0 : movie.width * 65536), u32(sound ? 0 : movie.height * 65536))
  const media = full('mdhd', 0, zeros(8), u32(timescale), u32(samples.length * delta), u16(0x55c4), zeros(2))
  const handler = full('hdlr', 0, zeros(4), text(sound ? 'soun' : 'vide'), zeros(12), text('Hive\0'))
  const info = sound ? full('smhd', 0, zeros(4)) : full('vmhd', 1, zeros(8))
  const data = box('dinf', full('dref', 0, u32(1), full('url ', 1)))
  const sync = samples.flatMap((sample, i) => sample.key ? [u32(i + 1)] : [])
  const table = box('stbl',
    full('stsd', 0, u32(1), sound ? aacEntry(track) : avcEntry(movie)),
    full('stts', 0, u32(1), u32(samples.length), u32(delta)),
    full('stsc', 0, u32(1), u32(1), u32(samples.length), u32(1)),
    full('stsz', 0, u32(0), u32(samples.length), ...samples.map(sample => u32(sample.data.length))),
    full('stco', 0, u32(1), u32(offset)),
    sound ? zeros(0) : full('stss', 0, u32(sync.length), ...sync))
  // Compensate for AAC encoder priming and crop padding to the timeline.
  const skip = track.priming ?? 0
  const edit = sound ? box('edts', full('elst', 0, u32(1), u32(duration), u32(skip), u32(65536))) : zeros(0)
  return box('trak', header, edit, box('mdia', media, handler, box('minf', info, data, table)))
}

export function mp4(movie) {
  const { video, audio } = movie
  const duration = Math.round(48000 * video.samples.length / movie.fps)
  const ftyp = box('ftyp', text('isom'), u32(512), text('isomiso2avc1mp41'))
  const mvhd = full('mvhd', 0, zeros(8), u32(48000), u32(duration), u32(65536), u16(256),
    zeros(10), matrix, zeros(24), u32(audio ? 3 : 2))
  const frames = video.samples.map(sample => sample.data)
  const sound = audio?.samples.map(sample => sample.data) ?? []
  const header = offset => box('moov', mvhd, mp4Track(movie, video, offset, duration),
    audio ? mp4Track(movie, audio, offset + byteCount(frames), duration) : zeros(0))
  const moov = header(ftyp.length + header(0).length + 8)
  return new Blob([ftyp, moov, u32(8 + byteCount(frames) + byteCount(sound)), text('mdat'), ...frames, ...sound],
    { type: 'video/mp4' })
}

// EBML IDs contain their own marker. Element sizes use a length marker and
// reserve an all-ones payload for unknown lengths.
function integer(value, length = 1) {
  while (value >= 256 ** length) length++
  const out = zeros(length)
  for (let i = length - 1; i >= 0; i--) {
    out[i] = value % 256
    value = Math.floor(value / 256)
  }
  return out
}

function tag(id, length) {
  let size = 1
  while (length >= 128 ** size - 1) size++
  return join(integer(id), integer(length + 128 ** size, size))
}

const element = (id, ...parts) => join(tag(id, byteCount(parts)), ...parts)
const uint = (id, value) => element(id, integer(value))

export function webm({ width, height, fps, video, audio }) {
  const header = element(0x1a45dfa3, uint(0x4286,1), uint(0x42f7,1), uint(0x42f2,4), uint(0x42f3,8),
    element(0x4282, text('webm')), uint(0x4287,4), uint(0x4285,2))
  const ticks = 10000 // 100 µs per tick
  const duration = video.samples.length / fps
  const info = element(0x1549a966, uint(0x2ad7b1,1e9 / ticks), element(0x4489,float64(duration * ticks)),
    element(0x4d80,text('Hive')), element(0x5741,text('Hive Studio')))
  const visuals = element(0xae, uint(0xd7,1), uint(0x73c5,1), uint(0x83,1), element(0x86,text('V_VP8')),
    uint(0x23e383, Math.round(1e9 / fps)), element(0xe0,uint(0xb0,width),uint(0xba,height)))
  // Some encoders clamp the first timestamp to zero. OpusHead still records
  // the exact number of leading samples the decoder must discard.
  const pre = audio?.config?.length >= 12 ? audio.config[10] + 256 * audio.config[11] :
    Math.max(0, Math.round(-(audio?.samples[0]?.time ?? 0) * 48000 / 1e6))
  const delay = Math.round(pre * 1e6 / 48000)
  const sound = !audio ? zeros(0) : element(0xae, uint(0xd7,2), uint(0x73c5,2), uint(0x83,2),
    element(0x86,text('A_OPUS')), uint(0x56aa,delay * 1000), uint(0x56bb,80000000),
    element(0x63a2, audio.config ?? join(text('OpusHead'), bytes(1,2,pre,pre >> 8,128,187,0,0,0,0,0))),
    element(0xe1, element(0xb5,float64(48000)), uint(0x9f,2)))
  const tracks = element(0x1654ae6b, visuals, sound)
  const ordered = video.samples.map(sample => ({ ...sample, track: 1 }))
  if (audio) {
    for (const [i, sample] of audio.samples.entries()) {
      if (i * 20000 >= duration * 1e6 + delay) break
      ordered.push({ ...sample, track: 2, time: i * 20000 })
    }
    ordered.sort((a,b) => a.time - b.time || a.track - b.track)
  }
  const segment = [info, tracks], cues = []
  let start = 0, cluster = [], offset = byteCount(segment)
  function flush() {
    if (!cluster.length) return
    const size = byteCount(cluster)
    const prefix = tag(0x1f43b675, size)
    segment.push(prefix, ...cluster)
    offset += prefix.length + size
  }
  for (const { data, time, track, key } of ordered) {
    const tick = Math.round(time * ticks / 1e6)
    const seekable = track === 1 && key
    if (!cluster.length || seekable || tick - start > 32767) {
      flush()
      start = tick
      cluster = [uint(0xe7, start)]
      if (seekable) cues.push(element(0xbb, uint(0xb3,tick), element(0xb7,uint(0xf7,1),uint(0xf1,offset))))
    }
    const discard = track === 2 ? Math.round((time - delay + 20000 - duration * 1e6) * 1000) : 0
    const prefix = join(bytes(0x80 | track), u16(tick - start), bytes(key && discard <= 0 ? 128 : 0))
    if (discard > 0) {
      cluster.push(element(0xa0,element(0xa1,prefix,data),element(0x75a2,integer(discard,8))))
    } else cluster.push(tag(0xa3, data.length + 4), prefix, data)
  }
  flush()
  segment.push(element(0x1c53bb6b,...cues))
  return new Blob([header, tag(0x18538067, byteCount(segment)), ...segment], { type: 'video/webm' })
}
