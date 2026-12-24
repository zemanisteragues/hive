import type { CSSProperties } from 'react'
import { BookOpen, Check, ChevronRight, LockKeyhole, Star, Trophy } from 'lucide-react'
import { lessons, type Profile } from './course'
import { Icon } from './Icons'
import { Animation, type Players } from './Animation'

const stops = [[43, 54], [29, 147], [25, 257], [40, 362], [55, 462], [61, 574]] as const
const curves = ['C237 70 196 108 174 147', 'C157 178 141 210 150 257', 'C160 309 195 340 240 362',
  'C285 385 313 417 330 462', 'C347 503 365 527 366 574']
const route = (length: number) => 'M258 54 ' + curves.slice(0, length).join(' ')

function Leaves({ className }: { className: string }) {
  return <svg aria-hidden="true" className={'leaves ' + className} viewBox="0 0 80 50">
    <ellipse cx="41" cy="39" rx="30" ry="5" fill="#eff5f6" />
    <path fill="#73d9b7" d="M36 38Q24 11 41 7Q54 7 41 38" />
    <path fill="#a6e9cf" d="M33 39Q8 26 16 18Q29 13 37 38" />
    <path fill="#4cc7a4" d="M40 39Q52 13 64 21Q70 31 44 39" />
    <path stroke="#fcce61" strokeWidth="6" strokeLinecap="round" d="m7 29-1-1m60-16h.2"/>
  </svg>
}

export function Path({ profile, players, running, start, guide, chest }: {
  profile: Profile, players: Players, running: boolean, start: (index: number) => void,
  guide: () => void, chest: () => void
}) {
  const language = profile.language
  const done = profile.progress[language]
  const claimed = profile.chests[language]
  const completed = [0, 0, 1, 3, 4, 5][done]
  return <section className="path" aria-labelledby="path-title">
    <div className="section-row">
      <h2 id="path-title">Learning path</h2>
      <button className="guide" onClick={guide}><BookOpen size={19} strokeWidth={2.5} /> Guidebook</button>
    </div>
    <div className={'trail at-' + done} style={{ '--completed': 100 * done / lessons.length + '%' } as CSSProperties}>
      <svg className="road" aria-hidden="true" viewBox="0 0 600 630" preserveAspectRatio="none">
        <g fill="none" strokeWidth="10" strokeLinecap="round" strokeDasharray="4 18">
          <path d={route(5)} stroke="#e6e6f1" />
          <path d={route(completed)} stroke="#bcb0fc" />
        </g>
      </svg>
      <Leaves className="reeds" /><Leaves className="mint" />
      <svg viewBox="0 0 60 60" className="sparkles" aria-hidden="true">
        <path fill="#ffce55" d="M20 2Q22 19 36 21Q21 24 20 40Q17 24 3 21Q17 18 20 2"/>
        <path fill="#ffe5a1" d="M46 26Q47 36 57 38Q47 40 46 50Q44 40 35 38Q45 36 46 26"/>
      </svg>
      <Animation asset="Cafe" players={players} running={running}
        message={{ es: '¡Café!', fr: 'Café !', it: 'Caffè!' }[language]} />
      {stops.map(([x, y], stop) => {
        const style = { left: x + '%', top: y }
        if (stop === 3) return <button key="chest" style={style} onClick={chest}
          aria-label={claimed ? 'Reward collected' : 'Open treasure chest'}
          className={'chest ' + (claimed ? 'claimed' : done >= 3 ? 'ready' : '')}>
          <Icon name="chest" size={85} />{claimed && <Check size={22} strokeWidth={4} />}
        </button>

        const index = stop > 3 ? stop - 1 : stop
        const active = index === done
        const locked = index > done
        const lesson = lessons[index]
        const label = (active ? 'Start' : locked ? 'Locked' : 'Review') + ' lesson ' + (index + 1) + ', ' + lesson.title
        return <div key={index} style={style} className={'stop ' + (active ? 'current' : locked ? 'locked' : 'done')}>
          <button className="stone" aria-label={label} aria-current={active ? 'step' : undefined}
            onClick={() => start(index)}>
            {active ? <Star size={36} fill="currentColor" strokeWidth={2.5} /> :
              locked ? index === 4 ? <Trophy size={30} strokeWidth={3} /> : <LockKeyhole size={27} strokeWidth={3} /> :
              <Check size={36} strokeWidth={4.5} />}
          </button>
          {active && <button className={'tip ' + (index >= 3 ? 'before' : '')} onClick={() => start(index)}>
            <span><small>Lesson {index + 1}</small>{lesson.title}</span><ChevronRight size={22} strokeWidth={3} />
          </button>}
        </div>
      })}
    </div>
  </section>
}
