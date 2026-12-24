import { Check, ChevronRight } from 'lucide-react'
import { Icon } from './Icons'
import { standings, type Profile } from './course'

export function Week() {
  const today = (new Date().getDay() + 6) % 7
  return <div className="week" aria-label="This week">
    {['M', 'T', 'W', 'T', 'F', 'S', 'S'].map((day, i) =>
      <div key={i} className={i === today ? 'today' : i < today ? 'past' : ''}>
        {day}<span>{i <= today ? <Check size={17} strokeWidth={4} /> : null}</span>
      </div>)}
  </div>
}

export function Quests({ profile }: { profile: Profile }) {
  const quests = [
    { name: 'Earn 30 XP', count: profile.xp, goal: 30, icon: 'xp' },
    { name: 'Finish 3 lessons', count: profile.completed, goal: 3, icon: 'target' },
    { name: 'Get 5 answers right', count: profile.correct, goal: 5, icon: 'cards' },
  ] as const
  return <div className="quest-list">
    {quests.map(({ name, icon, count, goal }) => <div key={icon} className={'quest ' + icon}>
      <Icon name={icon} size={41} />
      <div>
        <div className="section-row"><span>{name}</span><small>{Math.min(count, goal)}/{goal}</small></div>
        <div className="track" role="progressbar" aria-label={name} aria-valuenow={Math.min(count, goal)} aria-valuemin={0} aria-valuemax={goal}>
          <div style={{ width: Math.min(100, 100 * count / goal) + '%' }} />
        </div>
      </div>
    </div>)}
  </div>
}

export function Progress({ profile, open }: { profile: Profile, open: (page: 'quests' | 'league' | 'streak') => void }) {
  const rank = standings(profile).findIndex(learner => learner.you) + 1
  return <aside className="progress" aria-label="Your progress">
    <button className="card streak" onClick={() => open('streak')}>
      <div className="heading">
        <Icon name="flame" size={62} />
        <div><h2>7 day streak!</h2><p>Keep the fire going</p></div>
        <ChevronRight size={23} strokeWidth={2.5} />
      </div>
      <Week />
    </button>
    <section className="card daily">
      <div className="section-row">
        <h2>Daily quests</h2><button className="link" onClick={() => open('quests')}>View all</button>
      </div>
      <Quests profile={profile} />
    </section>
    <button className="card heading league" onClick={() => open('league')}>
      <Icon name="league" size={55} />
      <div><h2>Gold League</h2><p>You’re in <b>#{rank}</b> this week</p></div>
      <ChevronRight size={23} strokeWidth={2.5} />
    </button>
  </aside>
}
