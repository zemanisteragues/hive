// Vite aliases the tour's hook to this control only in the scroll benchmark.
// Same modules and scenes. Mount every SVG and run at display cadence.
import { useEffect, useRef } from 'react'
import type { Mount, Player } from '../src/hive/player'

export function nearby(_node: Element, ready: (visible: boolean) => void) {
  ready(true)
  return () => {}
}

export function useCharacter(mount: Mount | undefined, running: boolean, register?: (player?: Player) => void) {
  const host = useRef<HTMLSpanElement>(null)
  const player = useRef<Player | undefined>(undefined)
  useEffect(() => {
    if (!mount) return
    const handle = mount(host.current!, { autoplay: false, renderer: 'svg' })
    player.current = handle
    register?.(handle)
    return () => {
      handle.destroy()
      player.current = undefined
      register?.()
    }
  }, [mount, register])
  useEffect(() => {
    if (running) player.current?.play()
    else player.current?.pause()
  }, [mount, running, register])
  return { host, player }
}
