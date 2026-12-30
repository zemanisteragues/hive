import { exportPNG } from './render.js'
import { gifWriter } from './gif.js'
import { mp4, webm } from './containers.js'

const maxBytes = 192 * 1024 * 1024
const rate = 48000

async function configuration(board, clip, format, withAudio) {
  const width = Math.round(board.width), height = Math.round(board.height)
  const frames = clip.duration * (clip.loop === 'pingpong' ? 2 : 1)
  const { fps } = clip
  if (!['gif', 'mp4', 'webm'].includes(format)) throw Error('Choose GIF, MP4 or WebM.')
  if (![width,height,fps,frames].every(n => Number.isSafeInteger(n) && n > 0)) throw Error('Invalid export dimensions or timing.')
  const movie = { width, height, fps, frames }
  if (frames > 18000 || frames / fps > 300 || frames * width * height > 3e9) {
    throw Error('Shorten the clip or reduce the artboard size. Video exports support up to 5 minutes, 18,000 frames and 3 billion pixels in total.')
  }
  if (format === 'gif') {
    if (withAudio) throw Error('GIF does not include audio. Choose MP4 or WebM instead.')
    return movie
  }
  if (width % 2 || height % 2) throw Error('Use even artboard dimensions for video, or export GIF.')
  const isMp4 = format === 'mp4'
  const video = {
    codec: isMp4 ? 'avc1.420033' : 'vp8',
    width, height, framerate: fps, latencyMode: 'realtime',
    bitrate: Math.min(32000000, Math.max(400000, Math.round(width * height * fps * 0.22))),
    ...(isMp4 ? { avc: { format: 'avc' } } : {}),
  }
  if (!globalThis.VideoEncoder || !globalThis.VideoFrame || !(await VideoEncoder.isConfigSupported(video)).supported) {
    throw Error(format.toUpperCase() + ' encoding is unavailable at these settings. Try another format or browser.')
  }
  movie.videoConfig = video
  if (withAudio) {
    const sound = { codec: isMp4 ? 'mp4a.40.2' : 'opus', sampleRate: rate, numberOfChannels: 2, bitrate: 128000 }
    if (!isMp4) sound.opus = { frameDuration: 20000 }
    if ((isMp4 && (!globalThis.AudioDecoder || !globalThis.EncodedAudioChunk)) || !globalThis.AudioEncoder || !globalThis.OfflineAudioContext || !globalThis.AudioData ||
        !(await AudioEncoder.isConfigSupported(sound)).supported) {
      throw Error('This browser cannot encode audio in that format. Try a different format or remove the audio.')
    }
    movie.audioConfig = sound
  }
  return movie
}

export async function supportsMedia(board, clip, format, withAudio = false) {
  try { await configuration(board, clip, format, withAudio); return true }
  catch { return false }
}

function encoder(Codec, config, reserve) {
  const track = { samples: [] }
  let failure, wake
  const codec = new Codec({
    error(error) { failure = error; wake?.() },
    output(chunk, metadata) {
      if (failure) return
      try {
        reserve(chunk.byteLength)
        const description = metadata?.decoderConfig?.description
        if (description) track.config = new Uint8Array(description).slice()
        const data = new Uint8Array(chunk.byteLength)
        chunk.copyTo(data)
        track.samples.push({ data, time: chunk.timestamp, key: chunk.type === 'key' })
      } catch (error) { failure = error }
    },
  })
  codec.ondequeue = () => wake?.()
  codec.configure(config)
  return {
    async push(frame, options) {
      try {
        if (failure) throw failure
        codec.encode(frame, options)
      } finally { frame.close() }
      // Keep input memory bounded even when the browser encoder is slower than drawing.
      while (!failure && codec.encodeQueueSize > 3) await new Promise(resolve => { wake = resolve })
      wake = undefined
      if (failure) throw failure
    },
    async finish() {
      if (failure) throw failure
      await codec.flush()
      if (failure) throw failure
      if (!track.samples.length) throw Error('The browser returned an empty media track.')
      return track
    },
    close() { if (codec.state !== 'closed') codec.close() },
  }
}

// WebCodecs AAC output may start at timestamp zero even when the platform
// encoder inserts priming samples. Measure that delay with a private probe.
// The probe is discarded. Only the user's track goes into the final file.
async function aacDelay(config) {
  const writer = encoder(AudioEncoder, config, () => {})
  const impulse = 1024, count = 8192
  let track
  try {
    const data = new Float32Array(count * 2)
    data[impulse] = data[count + impulse] = 0.75
    await writer.push(new AudioData({ format: 'f32-planar', sampleRate: rate,
      numberOfChannels: 2, numberOfFrames: count, timestamp: 0, data }))
    track = await writer.finish()
  } finally { writer.close() }
  let loudest = 0, position = 0, delay = -1, failure
  const decoder = new AudioDecoder({
    error(error) { failure = error },
    output(frame) {
      try {
        const samples = new Float32Array(frame.numberOfFrames)
        frame.copyTo(samples, { format: 'f32-planar', planeIndex: 0 })
        for (let i = 0; i < samples.length; i++) {
          if (Math.abs(samples[i]) <= loudest) continue
          loudest = Math.abs(samples[i])
          delay = position + i - impulse
        }
        position += samples.length
      } catch (error) { failure = error }
      finally { frame.close() }
    },
  })
  try {
    decoder.configure({ codec: config.codec, sampleRate: rate, numberOfChannels: 2, description: track.config })
    for (const sample of track.samples) decoder.decode(new EncodedAudioChunk({
      data: sample.data, type: 'key', timestamp: sample.time,
    }))
    await decoder.flush()
    if (failure) throw failure
    if (loudest < 0.05 || delay < 0 || delay > 4096) throw Error('Could not align AAC sound. Try WebM.')
    return delay
  } finally { if (decoder.state !== 'closed') decoder.close() }
}

async function encodeAudio(audio, movie, reserve, signal, trim, volume) {
  if (audio.size > 32 * 1024 * 1024) throw Error('Choose an audio file under 32 MiB.')
  const length = Math.round(movie.frames * rate / movie.fps)
  const context = new OfflineAudioContext(2, length, rate)
  const source = context.createBufferSource()
  try {
    source.buffer = await context.decodeAudioData(await audio.arrayBuffer())
  } catch {
    throw Error('Could not decode this audio file. Try a shorter WAV file.')
  }
  signal?.throwIfAborted()
  const gain = context.createGain()
  gain.gain.value = volume
  source.connect(gain).connect(context.destination)
  source.start(0,trim)
  const buffer = await context.startRendering()
  signal?.throwIfAborted()
  const priming = movie.audioConfig.codec === 'opus' ? 0 : await aacDelay(movie.audioConfig)
  signal?.throwIfAborted()
  const writer = encoder(AudioEncoder, movie.audioConfig, reserve)
  try {
    for (let i = 0; i < length + priming; i += 9600) {
      signal?.throwIfAborted()
      const frames = Math.min(9600, length + priming - i)
      const data = new Float32Array(frames * 2)
      if (i < length) {
        for (let c = 0; c < 2; c++) buffer.copyFromChannel(data.subarray(c * frames, (c+1) * frames), c, i)
      }
      await writer.push(new AudioData({ format: 'f32-planar', sampleRate: rate, numberOfChannels: 2,
        numberOfFrames: frames, timestamp: Math.round(i * 1e6 / rate), data }))
    }
    const track = await writer.finish()
    track.priming = priming
    return track
  } finally { writer.close() }
}

// Render the exact source frames independently of vsync, playback speed or CPU load.
// GIF delays use centiseconds, with a 20 ms minimum for common viewers. Rounding
// absolute boundaries instead of individual delays prevents cumulative drift.
export async function exportMedia(sourceBoard, sourceClip, format, { signal, onProgress = () => {}, audio, trim = 0, volume = 1 } = {}) {
  signal?.throwIfAborted()
  // An in-flight export must keep its starting revision even if the editor changes.
  const { board, clip } = structuredClone({ board: sourceBoard, clip: sourceClip })
  const movie = await configuration(board, clip, format, !!audio)
  const { width, height, frames, fps } = movie
  let remaining = maxBytes
  function reserve(count) {
    remaining -= count
    if (remaining < 0) throw Error('The export exceeds 192 MiB. Try a smaller artboard or shorter clip.')
  }

  const gif = format === 'gif' ? gifWriter(width, height, clip.loop !== 'once') : null
  const delay = Math.max(2, Math.round(frames * 100 / fps))
  const count = gif ? Math.min(frames, Math.floor(delay / 2)) : frames
  const timestamp = index => Math.round(index * 1e6 / fps)
  const boundary = index => Math.round(index * delay / count)
  const canvas = document.createElement('canvas')
  canvas.width = width
  canvas.height = height
  const ctx = canvas.getContext('2d', { alpha: false, willReadFrequently: !!gif })
  if (!ctx) throw Error('Cannot allocate an export canvas at this size.')
  let writer
  try {
    onProgress(0)
    if (audio) movie.audio = await encodeAudio(audio, movie, reserve, signal, trim, volume)
    if (!gif) writer = encoder(VideoEncoder, movie.videoConfig, reserve)
    for (let i = 0; i < count; i++) {
      signal?.throwIfAborted()
      const index = Math.round(i * frames / count)
      const frame = index > clip.duration ? frames - index : index
      const image = await createImageBitmap(await exportPNG(board, clip, frame))
      try {
        signal?.throwIfAborted()
        ctx.fillStyle = 'white'
        ctx.fillRect(0, 0, width, height)
        ctx.drawImage(image, 0, 0)
      } finally { image.close() }
      if (gif) {
        const pixels = ctx.getImageData(0, 0, width, height).data
        reserve(gif.append(pixels, boundary(i+1) - boundary(i)))
      } else {
        const data = new VideoFrame(canvas, { timestamp: timestamp(i), duration: timestamp(i+1) - timestamp(i) })
        await writer.push(data, { keyFrame: i % (fps * 2) === 0 })
      }
      onProgress((i+1) / count)
    }
    signal?.throwIfAborted()
    if (gif) return gif.finish()
    movie.video = await writer.finish()
    signal?.throwIfAborted()
    const samples = movie.video.samples
    if (samples.length !== frames || !samples[0].key || samples.some((s,i) => Math.abs(s.time - timestamp(i)) > 1)) {
      throw Error('The browser dropped or reordered frames. Reduce the frame rate or try a different format.')
    }
    return format === 'webm' ? webm(movie) : mp4(movie)
  } finally {
    writer?.close()
    canvas.width = 0
  }
}
