// npm ci --prefix Examples/Piplo
// HIVE_BROWSER=chrome|firefox|webkit node --test Scripts/check-studio-media.mjs
import assert from 'node:assert/strict'
import { once } from 'node:events'
import { createServer } from 'node:http'
import { readFile } from 'node:fs/promises'
import { createRequire } from 'node:module'
import { spawnSync } from 'node:child_process'
import { after, before, test } from 'node:test'

const require = createRequire(new URL('../Examples/Piplo/package.json', import.meta.url))
const { chromium, firefox, webkit } = require('playwright-core')
const engine = process.env.HIVE_BROWSER ?? 'chrome'
const driver = { chrome: chromium, firefox, webkit }[engine]
const probe = spawnSync('ffprobe', ['-version']).status === 0
const decode = spawnSync('ffmpeg', ['-version']).status === 0
let browser, server, page

async function serve() {
  server = createServer(async (req, res) => {
    if (req.url === '/') return res.writeHead(200, { 'Content-Type':'text/html' }).end('<title>Media checks</title>')
    if (!/^\/[\w-]+\.js$/.test(req.url)) return res.writeHead(404).end()
    try {
      const data = await readFile(new URL('../Studio' + req.url, import.meta.url))
      res.writeHead(200, { 'Content-Type': 'text/javascript' }).end(data)
    } catch { res.writeHead(404).end() }
  })
  server.listen(0,'127.0.0.1')
  await once(server,'listening')
  return 'http://127.0.0.1:' + server.address().port
}

before(async () => {
  const hosted = process.env.HIVE_STUDIO_URL
  const url = hosted || await serve()
  browser = await driver.launch(engine === 'chrome' ? {channel:'chrome'} : {})
  page = await browser.newPage()
  const response = await page.goto(url)
  assert.equal(response.status(),200)
  if (hosted) await page.locator('#scene [data-layer]').first().waitFor()
  await page.evaluate(async () => {
    const base = document.querySelector('script[type=module]')?.src || location.href
    const { createProject, createLayer, setKey } = await import(new URL('model.js',base))
    const { exportMedia, supportsMedia } = await import(new URL('video.js',base))
    const board = createProject('Media test',128,96,24,24).boards[0]
    const clip = board.clips[0]
    const layer = createLayer('rect',{ width:32, height:32, y:48, x:20, fill:'#f00000' })
    board.layers.push(layer)
    setKey(clip,layer.id,'x',0,20)
    setKey(clip,layer.id,'x',24,108)
    window.fixture = { board,clip,exportMedia,supportsMedia }
  })
})

after(async () => {
  await browser?.close()
  if (server?.listening) await new Promise(resolve => server.close(resolve))
})

function inspect(tool, args, input) {
  const result = spawnSync(tool, ['-v','error','-i','pipe:0', ...args], { input, maxBuffer: 8 * 1024 * 1024 })
  assert.equal(result.status, 0, result.stderr.toString())
  assert.equal(result.stderr.toString(), '')
  return result.stdout
}

async function run(t,format,{ audio=false, loop='loop',fps=24,duration=24 }={}) {
  const result = await page.evaluate(async ({format, audio, loop, fps, duration}) => {
    const { board, clip, exportMedia, supportsMedia } = window.fixture
    const timeline = { ...clip, loop, fps, duration }
    if (format !== 'gif' && !await supportsMedia(board,timeline,format,audio)) return null
    let wav
    if (audio) {
      // A half-second PCM file with a single timing pulse at 100 ms.
      const data = new Uint8Array(44 + 48000)
      const word = (offset,value) => data.set(new TextEncoder().encode(value),offset)
      const number = (offset,value,size=4) => {
        for (let i=0;i<size;i++) data[offset+i] = value >> (8*i)
      }
      word(0,'RIFF'); number(4,data.length - 8); word(8,'WAVEfmt '); number(16,16)
      number(20,1,2); number(22,1,2); number(24,48000); number(28,96000)
      number(32,2,2); number(34,16,2); word(36,'data'); number(40,48000)
      number(44 + 2 * 4800, 25000, 2)
      wav = new Blob([data],{type:'audio/wav'})
    }
    const progress=[]
    const blob = await exportMedia(board,timeline,format,{ audio:wav,onProgress:p => progress.push(p) })
    const content = await new Promise((resolve,reject)=>{
      const reader = new FileReader()
      reader.onload = () => resolve(reader.result.split(',')[1])
      reader.onerror = () => reject(reader.error)
      reader.readAsDataURL(blob)
    })
    return { content, type:blob.type, progress }
  },{ format, audio, loop, fps, duration })
  if (!result) return t.skip('Codec unavailable on this browser and OS')
  const file = Buffer.from(result.content,'base64')
  assert.equal(result.type, format === 'gif' ? 'image/gif' : 'video/' + format)
  assert.ok(file.length > 250)
  assert.equal(result.progress[0],0)
  assert.equal(result.progress.at(-1),1)
  assert.ok(result.progress.every((p,i) => !i || p > result.progress[i-1]))
  if (format === 'gif') {
    assert.equal(file.subarray(0,6).toString(),'GIF89a')
    assert.equal(file.includes(Buffer.from('NETSCAPE2.0')),loop !== 'once')
  } else if (format === 'mp4') assert.equal(file.subarray(4,8).toString(),'ftyp')
  else assert.equal(file.readUInt32BE(),0x1a45dfa3)

  const frames = duration * (loop === 'pingpong' ? 2 : 1)
  const expected = format === 'gif' ? Math.min(frames,Math.floor(Math.round(frames*100/fps)/2)) : frames
  assert.equal(result.progress.length,expected + 1)
  if (probe) {
    const data = JSON.parse(inspect('ffprobe',['-count_frames','-show_streams','-show_format','-of','json'],file))
    const video = data.streams.find(s => s.codec_type === 'video')
    assert.equal(video.codec_name, {gif:'gif',mp4:'h264',webm:'vp8'}[format])
    assert.equal(video.width,128)
    assert.equal(video.height,96)
    assert.equal(Number(video.nb_read_frames),expected)
    let seconds = Number(data.format.duration ?? video.duration)
    // GIF has no container duration and stdin is a non-seekable stream.
    if (format === 'gif') {
      const { packets } = JSON.parse(inspect('ffprobe',['-show_entries','packet=duration_time','-of','json'],file))
      seconds = packets.reduce((sum, packet) => sum + Number(packet.duration_time), 0)
    }
    assert.ok(Math.abs(seconds - frames / fps) <= 0.0051, 'Unexpected duration ' + seconds)
    if (format !== 'gif') {
      const [n,d] = video.r_frame_rate.split('/').map(Number)
      assert.ok(Math.abs(n / d - fps) < 0.01, video.r_frame_rate)
    }
    const sound = data.streams.find(s => s.codec_type === 'audio')
    assert.equal(Boolean(sound),audio)
    if (audio) {
      assert.equal(sound.codec_name,format === 'mp4' ? 'aac' : 'opus')
      assert.equal(sound.channels,2)
      assert.equal(sound.sample_rate,'48000')
    }
  }
  if (decode) {
    const rgb = inspect('ffmpeg',['-map','0:v','-fps_mode','passthrough','-pix_fmt','rgb24','-f','rawvideo','pipe:1'],file)
    assert.equal(rgb.length,128 * 96 * 3 * expected)
    const green = (frame,x) => rgb[((frame*96+48)*128+x)*3+1]
    assert.ok(green(0,20)<32 && green(0,108)>220)
    const end = loop === 'pingpong' ? expected / 2 : expected - 1
    assert.ok(green(end,20)>220 && green(end,108)<32)
    if (loop === 'pingpong') assert.ok(green(expected - 1,20)<32)
    if (audio) {
      const pcm = inspect('ffmpeg',['-map','0:a','-f','s16le','pipe:1'],file)
      assert.ok(Math.abs(pcm.length / 4 - frames / fps * 48000) < 1100,'Unexpected audio length ' + pcm.length / 4)
      let peak = 0, index = -1
      for (let i = 0; i < pcm.length; i += 4) {
        const magnitude = Math.abs(pcm.readInt16LE(i))
        if (magnitude > peak) { peak = magnitude; index = i / 4 }
      }
      assert.ok(peak > 1000 && Math.abs(index - 4800) < 48, 'Unexpected pulse at sample ' + index)
    }
  }
}

for (const format of ['gif','mp4','webm']) {
  test(format + ' frame count, timing and motion', t => run(t,format))
  if (format !== 'gif') test(format + ' audio and ping-pong timing', t => run(t,format,{audio:true,loop:'pingpong',duration:31,fps:30}))
}
test('GIF high frame rates preserve duration and play-once behavior', t => run(t,'gif',{fps:60,loop:'once'}))

test('cancellation and invalid media leave the active project intact', async () => {
  const messages = await page.evaluate(async () => {
    const {board,clip,exportMedia,supportsMedia} = window.fixture
    const initial = JSON.stringify(board)
    const controller = new AbortController()
    const rejected = await exportMedia(board,clip,'gif',{signal:controller.signal,onProgress:value => {
      if (value > 0) controller.abort()
    }}).then(() => 'unexpected success',error => error.name)
    return [rejected,initial === JSON.stringify(board),
      await supportsMedia(board,clip,'gif',true), await supportsMedia({...board,width:129},clip,'mp4'),
      await supportsMedia(board,{...clip,duration:1e6},'webm')]
  })
  assert.deepEqual(messages,['AbortError',true,false,false,false])
})
