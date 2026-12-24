import { useCallback, useEffect, useRef, useState, type RefObject } from 'react'
import { Activity, Pause, Play } from 'lucide-react'
import mountPip from './hive/Pip.js'
import mountCafe from './hive/Cafe.js'
import type { Player } from './hive/player'
import sizes from './hive/assets.json'
import { RateControl } from './Playback'
import { useCharacter } from './useCharacter'

export type Players = RefObject<Partial<Record<'Pip' | 'Cafe', Player>>>
const assets = { Pip: mountPip, Cafe: mountCafe }

export function useMotion(override: boolean | null) {
  const [reduced, setReduced] = useState(() => matchMedia('(prefers-reduced-motion: reduce)').matches)
  const [visible, setVisible] = useState(!document.hidden)
  useEffect(() => {
    const query = matchMedia('(prefers-reduced-motion: reduce)')
    const preference = () => setReduced(query.matches)
    const visibility = () => setVisible(!document.hidden)
    query.addEventListener('change', preference)
    document.addEventListener('visibilitychange', visibility)
    return () => {
      query.removeEventListener('change', preference)
      document.removeEventListener('visibilitychange', visibility)
    }
  }, [])
  return (override ?? !reduced) && visible
}

// Hive owns the rendering surface and animation clock. React only handles user input and lifecycle.
export function Animation({ asset, players, running, message }: {
  asset: keyof typeof assets, players: Players, running: boolean, message: string
}) {
  const register = useCallback((value?: Player) => {
    if (value) players.current[asset] = value
    else delete players.current[asset]
  }, [asset, players])
  const { host, player } = useCharacter(assets[asset], running, register)
  const timer = useRef<number | undefined>(undefined)
  const [bubble, setBubble] = useState('')
  const panda = asset === 'Pip'

  useEffect(() => () => window.clearTimeout(timer.current), [])

  function react() {
    if (running) player.current?.fire(panda ? 'Jump' : 'Tap')
    setBubble(message)
    window.clearTimeout(timer.current)
    timer.current = window.setTimeout(() => setBubble(''), panda ? 1600 : 1000)
  }

  return (
    <button className={'character ' + asset} data-hive={asset}
      aria-label={panda ? 'Greet Pip' : 'Tap the coffee cup'}
      onPointerEnter={e => { if (panda && e.pointerType !== 'touch') players.current.Pip?.set('Hover', 1) }}
      onPointerLeave={() => { if (panda) players.current.Pip?.set('Hover', 0) }}
      onClick={react}>
      <span ref={host} className="stage" aria-hidden="true" />
      <span role="status" className="bubble">{bubble}</span>
    </button>
  )
}

function useStats(players: Players) {
  const [sample, setSample] = useState({ hz: '…', p95: '…', rates: { Pip: '…', Cafe: '…' } })
  const [clips, setClips] = useState({ Pip: '', Cafe: '' })
  const [backends, setBackends] = useState({ Pip: '', Cafe: '' })
  useEffect(() => {
    let frame = 0, start = 0, previous = 0
    let lastPip = '', lastCafe = ''
    let pipStart = 0, cafeStart = 0
    const deltas: number[] = []
    const reset = () => { previous = start = 0; deltas.length = 0 }
    function tick(now: number) {
      const { Pip, Cafe } = players.current
      const status = (p?: Player) => p && !p.paused ? p.state : 'Offscreen'
      const pip = status(Pip), cafe = status(Cafe)
      if (lastPip !== pip || lastCafe !== cafe) {
        lastPip = pip
        lastCafe = cafe
        setClips({ Pip: pip, Cafe: cafe })
        setBackends({ Pip: Pip?.renderer ?? '', Cafe: Cafe?.renderer ?? '' })
      }
      if (!start) {
        start = now
        pipStart = Pip?.updates ?? 0
        cafeStart = Cafe?.updates ?? 0
      }
      if (previous) deltas.push(now - previous)
      previous = now
      if (now - start >= 1000) {
        deltas.sort((a, b) => a - b)
        const rate = (p: Player | undefined, count: number) =>
          Math.round(1000 * ((p?.updates ?? count) - count) / (now - start)).toString()
        setSample({
          rates: { Pip: rate(Pip, pipStart), Cafe: rate(Cafe, cafeStart) },
          hz: (1000 * deltas.length / (now - start)).toFixed(1),
          p95: deltas[Math.ceil(deltas.length * .95) - 1].toFixed(1),
        })
        start = now
        pipStart = Pip?.updates ?? 0
        cafeStart = Cafe?.updates ?? 0
        deltas.length = 0
      }
      frame = requestAnimationFrame(tick)
    }
    document.addEventListener('visibilitychange', reset)
    frame = requestAnimationFrame(tick)
    return () => {
      cancelAnimationFrame(frame)
      document.removeEventListener('visibilitychange', reset)
    }
  }, [players])
  return { ...sample, ...clips, backends }
}

export function HiveStats({ players, running, toggle }: { players: Players, running: boolean, toggle: () => void }) {
  const sample = useStats(players)
  const kb = (bytes: number) => (bytes / 1000).toFixed(1) + ' kB'
  return <>
    <h2 id="dialog-title"><Activity /> Hive live</h2>
    <div className="stats-grid">
      <div><strong>{sample.hz} Hz</strong>Browser callbacks</div>
      <div><strong>{sample.p95} ms</strong>95th percentile gap</div>
    </div>
    <RateControl />
    <p>Last second of browser timing and player updates. Idle targets 30/s. Offscreen characters pause.</p>
    <table><thead><tr><th>Player</th><th>Clip</th><th title="Player updates per second">Upd/s</th><th title=".hivepack">Pack</th><th>JS</th></tr></thead>
      <tbody>{(['Pip', 'Cafe'] as const).map(asset => <tr key={asset}>
        <td>{asset}<small className="backend">{sample.backends[asset]}</small></td><td>{running ? sample[asset] || '…' : 'Paused'}</td>
        <td data-rate={asset}>{sample.rates[asset]}</td><td>{kb(sizes[asset].pack)}</td><td>{kb(sizes[asset].js)}</td>
      </tr>)}</tbody>
    </table>
    <p>Both characters share one {kb(sizes.runtime)} player. Sizes are before bundling or compression.</p>
    <div className="scene-links">
      <a href="?tour#guidebook">Mailbird ↗</a><a href="?tour#treasure">Gem shower ↗</a>
    </div>
    <button className="primary wide" onClick={toggle}>
      {running ? <><Pause size={19} /> Pause animations</> : <><Play size={19} /> Play animations</>}
    </button>
  </>
}
