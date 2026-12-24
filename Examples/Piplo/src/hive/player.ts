export interface Player {
  readonly paused: boolean
  readonly state: string
  readonly time: number
  readonly renderer: 'svg' | 'canvas'
  readonly updates: number
  readonly frameRate: number
  setFrameRates(idle: number, active?: number): boolean
  set(name: string, value: number): boolean
  fire(name: string): boolean
  reset(): void
  play(): void
  pause(): void
  destroy(): void
}

export type Mount = (host: HTMLElement, options: { autoplay: boolean, renderer: 'canvas' | 'svg' }) => Player
