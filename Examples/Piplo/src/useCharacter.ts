import { useEffect, useRef } from 'react'
import { usePlayback } from './Playback'
import type { Mount, Player } from './hive/player'

type Handler = (visible: boolean) => void

// One observer per boundary, shared by all actors. Mount just ahead of the
// viewport, but don't advance the clock until the artwork is actually visible.
function boundary(rootMargin: string) {
  let observer: IntersectionObserver | undefined
  const handlers = new Map<Element, Handler>()
  return (element: Element, handler: Handler) => {
    if (!window.IntersectionObserver) {
      handler(true)
      return () => {}
    }
    observer ??= new IntersectionObserver(entries => {
      for (const entry of entries) {
        handlers.get(entry.target)?.(entry.isIntersecting && entry.intersectionRatio > 0)
      }
    }, { rootMargin, threshold: [0, 0.00001] })
    handlers.set(element, handler)
    observer.observe(element)
    return () => {
      handlers.delete(element)
      observer?.unobserve(element)
      if (!handlers.size) {
        observer?.disconnect()
        observer = undefined
      }
    }
  }
}

export const nearby = boundary('360px 0px')
const onscreen = boundary('0px')

export function useCharacter(mount: Mount | undefined, running: boolean, register?: (p?: Player) => void) {
  const host = useRef<HTMLSpanElement>(null)
  const player = useRef<Player | undefined>(undefined)
  const { rate } = usePlayback()
  const currentRate = useRef(rate)
  useEffect(() => {
    currentRate.current = rate
    player.current?.setFrameRates(30, rate)
  }, [rate])
  const allow = useRef<(enabled: boolean) => void>(() => {})
  useEffect(() => {
    if (!mount) return
    const create = mount
    const node = host.current!
    let enabled = false
    let visible = false
    function prepare() {
      if (player.current) return
      // Hive falls back to SVG for clips requiring grouped transparency.
      const p = create(node, { renderer: 'canvas', autoplay: false })
      p.setFrameRates(30, currentRate.current)
      player.current = p
      register?.(p)
    }
    function sync() {
      if (visible) prepare()
      const p = player.current
      if (!p) return
      if (enabled && visible) p.play()
      else p.pause()
    }
    allow.current = value => { enabled = value; sync() }
    const stopPreload = nearby(node, near => { if (near) prepare() })
    const stopVisibility = onscreen(node, value => { visible = value; sync() })
    return () => {
      allow.current = () => {}
      stopPreload()
      stopVisibility()
      player.current?.destroy()
      player.current = undefined
      register?.()
    }
  }, [mount, register])
  useEffect(() => { allow.current(running) }, [mount, register, running])
  return { host, player }
}
