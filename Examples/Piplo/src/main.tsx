import { lazy, StrictMode, Suspense, useEffect, useRef, useState } from 'react'
import { createRoot } from 'react-dom/client'
import { Activity, ArrowRight, Check, ChevronDown, Settings, X } from 'lucide-react'
import pipMark from './art/pip.svg'
import './styles.css'
import { Icon } from './Icons'
import { Animation, HiveStats, useMotion, type Players } from './Animation'
import { courses, languages, lessons, loadProfile, storageKey, type Language } from './course'
import { Panels, type Page } from './Panels'
import { Progress } from './Progress'
import { Playback } from './Playback'
import { Path } from './Path'

function CourseMenu({ language, change }: { language: Language, change: (id: Language) => void }) {
  const [expanded, expand] = useState(false)
  const menu = useRef<HTMLDivElement>(null)
  const trigger = useRef<HTMLButtonElement>(null)
  const course = courses[language]
  useEffect(() => {
    if (!expanded) return
    const click = (event: PointerEvent) => { if (!menu.current?.contains(event.target as Node)) expand(false) }
    document.addEventListener('pointerdown', click)
    return () => document.removeEventListener('pointerdown', click)
  }, [expanded])
  return <div className="languages" ref={menu}
    onKeyDown={e => { if (e.key === 'Escape') { expand(false); trigger.current?.focus() } }}
    onBlur={e => { if (!e.currentTarget.contains(e.relatedTarget)) expand(false) }}>
    <button ref={trigger} className="course" aria-expanded={expanded} aria-label={'Course, ' + course.title} onClick={() => expand(!expanded)}>
      <Icon name={course.flag} size={36} /> <span>{course.title}</span><ChevronDown size={18} strokeWidth={3} />
    </button>
    {expanded && <div className="menu">
      {languages.map(id => <button key={id} aria-pressed={language === id}
        onClick={() => { change(id); expand(false); trigger.current?.focus() }}>
        <Icon name={courses[id].flag} size={30} />{courses[id].title}{language === id && <Check size={18} />}
      </button>)}
    </div>}
  </div>
}

const nav = ['learn', 'practice', 'quests', 'league', 'profile'] as const
const desktop = matchMedia('(min-width: 961px)')
const tour = new URLSearchParams(location.search).has('tour')
const Tour = lazy(() => import('./Tour').then(module => ({ default: module.Tour })))

function App() {
  const [profile, update] = useState(loadProfile)
  const [page, open] = useState<Page | null>(() => new URLSearchParams(location.search).has('live') ? 'stats' : null)
  const [wide, setWide] = useState(desktop.matches)
  const inspecting = wide && page === 'stats'
  const [local, saved] = useState(true)
  const players: Players = useRef({})
  const running = useMotion(profile.motion)
  const dashboardRunning = running && (!page || page === 'stats')
  const { language } = profile
  const done = profile.progress[language]
  const finished = done === lessons.length
  const start = (lesson: number) => open({ lesson })
  useEffect(() => {
    const sync = () => setWide(desktop.matches)
    desktop.addEventListener('change', sync)
    return () => desktop.removeEventListener('change', sync)
  }, [])
  useEffect(() => {
    if (!inspecting) return
    const dismiss = (event: KeyboardEvent) => { if (event.key === 'Escape') open(null) }
    document.addEventListener('keydown', dismiss)
    return () => document.removeEventListener('keydown', dismiss)
  }, [inspecting])
  useEffect(() => {
    try {
      localStorage.setItem(storageKey, JSON.stringify(profile))
      saved(true)
    } catch {
      saved(false)
    }
  }, [profile])

  const playback = {
    rate: profile.frameRate,
    change: (frameRate: typeof profile.frameRate) => update(current => ({ ...current, frameRate })),
  }

  const content = tour ? <Suspense fallback={<p role="status">Opening Piplo…</p>}>
    <Tour running={running} toggle={() => update({ ...profile, motion: !running })} />
  </Suspense> : <div className="app">
    <aside className="sidebar">
      <a className="logo" href="#learn" aria-label="Piplo home"><img src={pipMark} alt="" /><span>piplo</span></a>
      <nav aria-label="Main navigation">
        {nav.map(id => <button key={id} aria-current={id === 'learn' ? 'page' : undefined}
          onClick={() => id === 'learn' ? window.scrollTo({ top: 0 }) : open(id)}>
          <Icon name={id} size={34} /><span>{id}</span>
        </button>)}
      </nav>
      <div className="utilities">
        <button aria-label="Settings" onClick={() => open('settings')}><Settings size={25} strokeWidth={2.5} /><span>Settings</span></button>
        <button className="live" aria-label="Hive live" aria-expanded={page === 'stats'} onClick={() => open(inspecting ? null : 'stats')}>
          <Activity size={22} strokeWidth={2.5} /><span>Hive live</span><i className={running ? 'on' : ''} />
        </button>
      </div>
    </aside>

    <main id="learn">
      <header>
        <CourseMenu language={language} change={language => update({ ...profile, language })} />
        <div className="balances">
          <button className="flame" aria-label="7 day streak" onClick={() => open('streak')}><Icon name="flame" size={32} />7</button>
          <button className="gem" aria-label={profile.gems + ' gems'} onClick={() => open('gems')}><Icon name="gem" size={32} />{profile.gems}</button>
          <button className="heart" aria-label={profile.hearts + ' hearts'} onClick={() => open('hearts')}><Icon name="heart" size={32} />{profile.hearts}</button>
          <button className="avatar" aria-label="My profile" onClick={() => open('profile')}><Icon name="profile" size={46} /></button>
        </div>
      </header>
      {!local && <div role="alert">Your browser is blocking storage. Progress will last until this page closes.</div>}
      <div className="dashboard">
        <div className="course-column">
          <section className="hero" aria-labelledby="unit">
            <div className="unit-info">
              <div className="eyebrow">Section 1 <i /> Unit 2</div>
              <h1 id="unit">At the café</h1>
              <p>{finished ? 'Unit complete!' : 'Lesson ' + (done + 1) + ' of 5'}</p>
              <button className="primary" onClick={() => start(finished ? 0 : done)}>
                {finished ? 'Review' : 'Continue'} <ArrowRight size={22} strokeWidth={3} />
              </button>
            </div>
            <Animation asset="Pip" players={players} running={dashboardRunning} message={courses[language].greeting} />
          </section>
          <Path profile={profile} players={players} running={dashboardRunning} start={start}
            guide={() => open('guide')} chest={() => open('reward')} />
          <a className="tour-link" href="?tour">Explore Piplo’s animated tour <ArrowRight size={19} /></a>
        </div>
        {inspecting ? <aside className="panel card monitor" role="dialog" aria-labelledby="dialog-title">
          <button className="close" aria-label="Close" onClick={() => open(null)}><X size={22} strokeWidth={3} /></button>
          <HiveStats players={players} running={running} toggle={() => update({ ...profile, motion: !running })} />
          <p className="hint">Hover over Pip or tap either character to watch the active clip change.</p>
        </aside> : <Progress profile={profile} open={open} />}
      </div>
    </main>
    {page && !inspecting && <Panels page={page} open={open} close={() => open(null)} profile={profile} update={update} players={players} running={running} />}
  </div>
  return <Playback value={playback}>{content}</Playback>
}

createRoot(document.getElementById('root')!).render(<StrictMode><App /></StrictMode>)
