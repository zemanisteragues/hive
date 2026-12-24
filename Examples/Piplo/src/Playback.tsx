import { createContext, useContext } from 'react'
import { ChevronDown } from 'lucide-react'
import type { Profile } from './course'

type Rate = Profile['frameRate']
export const Playback = createContext<{ rate: Rate, change: (rate: Rate) => void } | null>(null)

export function usePlayback() {
  const playback = useContext(Playback)
  if (!playback) throw Error('Missing playback settings')
  return playback
}

export function RateControl({ compact = false }: { compact?: boolean }) {
  const { rate, change } = usePlayback()
  return <label className="playback-rate">
    {!compact && 'Interaction limit'}
    <span>
      <select aria-label="Interaction limit" title="Maximum updates per second during interactions"
        value={rate} onChange={event => change(event.target.value === '60' ? 60 : 120)}>
        <option value="60">60 Hz</option>
        <option value="120">120 Hz</option>
      </select>
      <ChevronDown size={15} strokeWidth={3} aria-hidden="true"/>
    </span>
  </label>
}
