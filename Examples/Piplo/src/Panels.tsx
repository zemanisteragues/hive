import { useEffect, useRef, useState, type ReactNode } from 'react'
import { Activity, BookOpen, Check, ChevronRight, LockKeyhole, Settings, X } from 'lucide-react'
import { Icon } from './Icons'
import { Quests, Week } from './Progress'
import { answer, choicesFor, claimChest, courses, initialProfile, lessons, standings, type Profile } from './course'
import { RateControl } from './Playback'
import { HiveStats, type Players } from './Animation'
import Journey from './Journey'
import pipMark from './art/pip.svg'

export type Page = 'quests' | 'league' | 'profile' | 'settings' | 'stats' | 'practice' |
  'hearts' | 'streak' | 'gems' | 'guide' | 'reward' | 'reset' | { lesson: number }

function Dialog({ close, children }: { close: () => void, children: ReactNode }) {
  const ref = useRef<HTMLDialogElement>(null)
  useEffect(() => {
    const dialog = ref.current!
    dialog.showModal()
    return () => dialog.close()
  }, [])
  return <dialog ref={ref} aria-labelledby="dialog-title"
    onCancel={close} onClick={e => { if (e.target === ref.current) close() }}>
    <div className="panel">
      <button className="close" aria-label="Close" onClick={close}><X size={22} strokeWidth={3} /></button>
      {children}
    </div>
  </dialog>
}

type ProfileActions = {
  profile: Profile,
  update: (profile: Profile) => void,
  close: () => void,
}

function Lesson({ index, profile, update, close }: ProfileActions & { index: number }) {
  const language = profile.language
  const [options] = useState(() => choicesFor(index))
  const [chosen, select] = useState<number | null>(null)
  const [result, setResult] = useState<'retry' | 'success' | null>(null)
  const [review] = useState(() => index < profile.progress[language])
  const current = lessons[index]
  if (index > profile.progress[language]) return <>
    <h2 id="dialog-title"><LockKeyhole /> {current.title}</h2>
    <p>Finish “{lessons[index - 1].title}” to unlock this lesson.</p>
    <button className="primary wide" onClick={close}>Back to the path</button>
  </>
  function check() {
    if (chosen === null) return
    if (result === 'success') return close()
    if (result === 'retry') {
      setResult(null)
      select(null)
      return
    }
    const correct = chosen === index
    update(answer(profile, index, correct))
    setResult(correct ? 'success' : 'retry')
  }

  return <div className="lesson">
    <small className="eyebrow">{review ? 'Review' : 'Lesson ' + (index + 1)} · {current.title}</small>
    <h2 id="dialog-title">How do you say this in {courses[language].title}?</h2>
    <div className="prompt"><img src={pipMark} width="46" alt="Pip" />“{current.en}”</div>
    <div className="options" lang={language}>
      {options.map((option, i) => <button key={option} disabled={!!result} aria-pressed={chosen === option}
        className={chosen === option ? (result ?? 'chosen') : ''} onClick={() => select(option)}>
        <span aria-hidden="true">{i + 1}</span>{lessons[option][language]}
      </button>)}
    </div>
    <div className="feedback" role="status">
      {result === 'success' && <span className="correct">
        {profile.progress[language] === lessons.length && !review ? 'Unit complete!' : 'That’s right!'} +{review ? 5 : 10} XP
      </span>}
      {result === 'retry' && <span className="incorrect">Almost! Try “{current[language]}”.</span>}
    </div>
    <button className="primary wide" disabled={chosen === null} onClick={check}>
      {result === 'success' ? 'Done' : result === 'retry' ? 'Try again' : 'Check'}
    </button>
  </div>
}

export function Panels({ page, open, players, running, ...actions }: ProfileActions & {
  page: Page, open: (page: Page) => void, players: Players, running: boolean
}) {
  const { profile, update, close } = actions
  const { language } = profile
  const done = profile.progress[language]
  const toggle = () => update({ ...profile, motion: !running })
  const launch = (index: number) => open({ lesson: index })
  const next = () => launch(done < lessons.length ? done : 0)
  const button = <button className="primary wide" onClick={next}>{done === lessons.length ? 'Review' : 'Continue'} <ChevronRight /></button>
  function content() {
    if (typeof page === 'object') return <Lesson index={page.lesson} {...actions} />
    switch (page) {
      case 'guide': return <>
        <h2 id="dialog-title"><BookOpen /> Café guidebook</h2>
        <div className="guide-art">
          <Journey asset="Library" running={running} cue={1} />
        </div>
        <p>Five phrases in {courses[language].title} for your next café visit.</p>
        <div className="list">{lessons.map(lesson => <div key={lesson.en}>
          <b lang={language}>{lesson[language]}</b><span>{lesson.en}</span></div>)}</div>
        {button}
      </>
      case 'reward': {
        const collected = profile.chests[language]
        return <>
          <h2 id="dialog-title"><Icon name={collected ? 'gem' : 'chest'} size={40} /> {collected ? 'Reward collected' : 'Treasure chest'}</h2>
          <div className="reward-art">
            <Journey asset="Vault" running={running} interactive={collected} cue={collected ? 1 : 0} />
          </div>
          <p>{collected ? '20 gems from this chest are in your collection.' : done >= 3 ?
            'You finished three café lessons. Your 20 gems are ready!' :
            'Complete lesson 3 to collect 20 gems.'}</p>
          {collected ? <button className="primary wide" onClick={close}>Done</button> :
            done >= 3 ? <button className="primary wide" onClick={() => update(claimChest(profile))}>Collect 20 gems</button> : button}
        </>
      }
      case 'streak': return <>
        <h2 id="dialog-title"><Icon name="flame" size={43} /> 7 day streak!</h2>
        <p>Today is checked off. Come back tomorrow to practice your café phrases.</p>
        <Week />{button}
      </>
      case 'gems': return <>
        <h2 id="dialog-title"><Icon name="gem" size={40} /> {profile.gems} gems</h2>
        <p>Each language has a treasure chest after the third lesson. Open it to collect 20 gems.</p>
        <button className="primary wide" onClick={() => open('reward')}>Check my chest</button>
      </>
      case 'hearts': return <>
        <h2 id="dialog-title"><Icon name="heart" size={40} /> {profile.hearts} of 5 hearts</h2>
        <p>A missed answer costs one heart. Get one back with a review. You can keep learning even at zero hearts.</p>
        <button className="primary wide" onClick={() => open('practice')}>Practice</button>
      </>
      case 'quests': return <>
        <h2 id="dialog-title"><Icon name="quests" /> Daily quests</h2>
        <p>New lessons earn 10 XP. Review a phrase for 5 XP and another correct answer.</p>
        <Quests profile={profile} />{button}
      </>
      case 'league': return <>
        <h2 id="dialog-title"><Icon name="league" size={42} /> Gold League</h2>
        <p>Weekly practice standings with sample classmates.</p>
        <div className="list">{standings(profile).map(({name, score, you}, i) =>
          <div className={you ? 'you' : ''} key={i}><b>#{i + 1} · {name}{you && ' (you)'}</b><span>{score} XP</span></div>
        )}</div>{button}
      </>
      case 'practice': return <>
        <h2 id="dialog-title"><Icon name="practice" /> Practice</h2>
        <p>{done ? 'Review any completed lesson for 5 XP and a heart.' : 'Complete your first lesson to start reviewing.'}</p>
        {done ? <div className="list">
          {lessons.slice(0, done).map(({ title }, i) => <button key={i} onClick={() => launch(i)}>{title}<ChevronRight size={20}/></button>)}
        </div> : button}
      </>
      case 'profile': return <>
        <h2 id="dialog-title"><Icon name="profile" size={45} /> Profile</h2>
        <p>{courses[language].title} · {done} of 5 café lessons complete</p>
        <form onSubmit={e => {
          e.preventDefault()
          const name = String(new FormData(e.currentTarget).get('name')).trim()
          if (name) { update({ ...profile, name }); close() }
        }}>
          <label>First name<input name="name" defaultValue={profile.name} required pattern=".*\S.*" maxLength={24} /></label>
          <button className="primary wide">Save name</button>
        </form>
        <div className="list">
          <button onClick={() => open('settings')}><Settings size={21} />Settings<ChevronRight size={18} /></button>
          <button onClick={() => open('stats')}><Activity size={21} />Hive live<ChevronRight size={18} /></button>
        </div>
      </>
      case 'settings': return <>
        <h2 id="dialog-title"><Settings /> Settings</h2>
        <p>This front page uses sample streak and league data. Progress stays in this browser.</p>
        <RateControl />
        <p>Animations idle at 30 updates per second. Your display and browser determine the top speed.</p>
        <div className="list">
          <button role="switch" aria-checked={running} onClick={toggle}>Hive animations <span className="switch" /></button>
          <button onClick={() => open('reset')}>Reset demo progress<ChevronRight size={19} /></button>
        </div>
      </>
      case 'reset': return <>
        <h2 id="dialog-title">Reset demo progress?</h2>
        <p>This clears your local name, rewards and lessons across all three languages.</p>
        <button className="primary wide" onClick={() => { update({ ...initialProfile, motion: profile.motion, frameRate: profile.frameRate }); close() }}>
          <Check size={20} /> Reset progress
        </button>
      </>
      case 'stats': return <HiveStats players={players} running={running} toggle={toggle} />
    }
  }
  return <Dialog key={typeof page === 'string' ? page : page.lesson} close={close}>{content()}</Dialog>
}
