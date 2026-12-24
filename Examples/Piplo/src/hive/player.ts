export interface Player {
  readonly paused: boolean
  readonly state: string
  readonly time: number
  set(name: string, value: number): boolean
  fire(name: string): boolean
  play(): void
  pause(): void
  destroy(): void
}

export type Mount = (host: HTMLElement, options: { autoplay: boolean, renderer: 'svg' }) => Player
