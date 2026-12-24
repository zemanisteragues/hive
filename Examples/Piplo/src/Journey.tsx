import { useCallback, useEffect, useRef, useState } from 'react'
import type { Mount, Player } from './hive/player'
import { nearby, useCharacter } from './useCharacter'

const art = {
  Library: { load: () => import('./hive/Library.js'), label: 'Send the mailbird flying' },
  Vault: { load: () => import('./hive/Vault.js'), label: 'Replay the gem shower' },
}

function replay(player?: Player) {
  if (!player) return
  // The action accepts Tap from Idle. A second tap should start a fresh take.
  if (player.state !== 'Idle') player.reset()
  player.fire('Tap')
}

export default function Journey({ asset, running, cue = 0, interactive = true }: {
  asset: keyof typeof art, running: boolean, cue?: number, interactive?: boolean
}) {
  const { load, label } = art[asset]
  const [mount, setMount] = useState<Mount>()
  const [failed, setFailed] = useState(false)
  const button = useRef<HTMLButtonElement>(null)
  const pending = useRef(cue)
  const playOnMount = useRef(running && cue > 0)
  const register = useCallback((p?: Player) => {
    if (p && playOnMount.current) replay(p)
  }, [])
  const { host, player } = useCharacter(mount, running, register)

  // Load the module near the viewport. Keep a pending phrase change or
  // reward claim until the player registers, even on a slow connection.
  useEffect(() => {
    if (mount || failed) return
    let active = true
    const stop = nearby(button.current!, near => {
      if (!near) return
      load().then(module => {
        if (active) setMount(() => module.default)
      }, () => { if (active) setFailed(true) })
    })
    return () => { active = false; stop() }
  }, [load, mount, failed])

  useEffect(() => {
    if (cue === pending.current) return
    playOnMount.current = running && cue > 0
    if (playOnMount.current) replay(player.current)
    pending.current = cue
  }, [cue, running, player])

  return <button ref={button} className="journey-art" data-hive={asset}
    disabled={!failed && (!interactive || !running || !mount)}
    aria-label={failed ? 'Retry loading illustration' : interactive ? label : 'Treasure chest'}
    onClick={() => failed ? setFailed(false) : replay(player.current)}>
    {failed && 'Retry loading illustration'}
    <span className="stage" ref={host} aria-hidden="true"/>
  </button>
}
