import { useState, type ReactNode } from 'react'
import { ArrowDown, ArrowRight, ArrowUp, ChevronLeft, ChevronRight, Pause, Play } from 'lucide-react'
import { RateControl } from './Playback'
import { TourCharacter } from './TourCharacter'
import { Icon, type IconName } from './Icons'
import { courses, languages, lessons, type Language } from './course'
import pipMark from './art/pip.svg'
import './tour.css'

function Brand() {
  return <a className="tour-brand" href="#top"><img alt="" src={pipMark} />piplo</a>
}

function Start() {
  return <a className="tour-start" href="?">Start learning <ArrowRight strokeWidth={3} /></a>
}

function Stop({ slug, scene, children }: { slug: string, scene: ReactNode, children: ReactNode }) {
  return <section id={slug} data-scene={slug}>
    <svg aria-hidden="true" className="tour-wave" viewBox="0 0 1440 60" preserveAspectRatio="none">
      <path fill="currentColor" d="M0 22Q288 70 735 24T1440 30V60H0Z" />
    </svg>
    <div className="tour-inner">
      <div className="tour-copy">{children}</div>
      <div className="tour-scene">{scene}</div>
    </div>
  </section>
}

// All scenery and actor positions share a 560 × 480 artboard.
function Art({ children }: { children: ReactNode }) {
  return <svg viewBox="0 0 560 480" aria-hidden="true" className="tour-art" strokeLinecap="round" strokeLinejoin="round">
    {children}
  </svg>
}

function Actor({ asset, running, x, y, width }: {
  asset: 'Pip' | 'Cafe' | 'Travel' | 'Trophy', running: boolean, x: number, y: number, width: number
}) {
  return <div className="tour-actor" style={{ left: x / 5.6 + '%', top: y / 4.8 + '%', width: width / 5.6 + '%' }}>
    <TourCharacter asset={asset} running={running} />
  </div>
}

function Stamp({ name, x, y, size, rotation = 0 }: {
  name: IconName, x: number, y: number, size: number, rotation?: number
}) {
  return <g transform={`translate(${x} ${y}) rotate(${rotation} ${size / 2} ${size / 2})`}>
    <Icon name={name} size={size}/>
  </g>
}

function Spark({ x, y, size = 18, color = '#ffbf28' }: { x: number, y: number, size?: number, color?: string }) {
  return <path transform={`translate(${x} ${y}) scale(${size / 20})`}
    d="M-2-18Q0-24 2-18Q4-5 17-2Q23 0 17 2Q4 5 2 18Q0 24-2 18Q-4 5-17 2Q-23 0-17-2Q-4-5-2-18Z" fill={color}/>
}

function Cloud({ x, y, scale = 1, color = 'white' }: { x: number, y: number, scale?: number, color?: string }) {
  return <path transform={`translate(${x} ${y}) scale(${scale})`} fill={color}
    d="M5 43a5 5 0 0 1 0-10h10a15 15 0 0 1 21-13 25 25 0 0 1 49-1 17 17 0 0 1 26 14h18a5 5 0 1 1 0 10Z"/>
}

function Sprig({ x, y, flip = false }: { x: number, y: number, flip?: boolean }) {
  return <g transform={`translate(${x} ${y}) scale(${flip ? -1 : 1} 1)`}>
    <path d="M0 0Q-81-8-86-64Q-31-66 0 0" fill="#4fd4a4"/>
    <path d="M0 0Q-59-53-34-110Q7-93 0 0" fill="#92e575"/>
    <path d="M0 0Q-26-76 39-95Q43-35 0 0" fill="#16b799"/>
    <path d="M-3-6-62-47M0-8l23-59" fill="none" stroke="#109681" strokeWidth="7"/>
    <path d="M-3-10-22-85" fill="none" stroke="#59ca66" strokeWidth="7"/>
  </g>
}

function Hello({ running }: { running: boolean }) {
  return <>
    <Art>
      <circle cx="286" cy="243" r="220" fill="#eee9ff"/>
      <Cloud x={15} y={210} scale={1.3} color="#dfd6ff"/>
      <Cloud x={416} y={291} scale={1.05} color="#dfd6ff"/>
      <path d="M27 286C-26 130 257 141 275 85s-90-36-38-5 141 18 240-32" fill="none" stroke="#b19af9" strokeWidth="5" strokeDasharray="10 16"/>
      <g transform="translate(444 44) rotate(-23)">
        <path d="m0 0 85 6-64 36-1-19Z" fill="#8567f6"/>
        <path d="m20 23 65-17-47 26-17 10" fill="#5337c5"/>
        <path d="m29 26 56-20-39 44Z" fill="#aa95ff"/>
      </g>
      <Spark x={491} y={189} size={10} color="#f78362"/>
      <Spark x={49} y={198} size={11} color="#ff9578"/>
      <path fill="#58c7ff" d="M59 416Q134 332 292 332T530 416Q311 521 59 416Z"/>
      <path fill="#1da6ea" d="M59 416Q265 474 530 416Q311 521 59 416Z"/>
      <path fill="#90e6ff" d="M62 414q73-78 227-82t239 82q-83-63-235-62T62 414Z"/>
      <path fill="#5ddb9b" d="M86 405q19-20 72-50l52-15q15 0 2 8l-29 10q-18 7 7 11l48 3q31 2 16 13l-25 8q-22 2-7 13l36 8q14 5 6 18l-29 18-28-2 7-21-50-4q-32-2-36-17Z"/>
      <path fill="#4fd58f" d="M334 382q-17-7 12-12l30 1q11 0 4-8l-12-9 39-5q59 15 92 42l-34-5-17 12-61 1-23 26q-28 7-40-3l-16-17q-7-11 26-11Z"/>
      <path fill="#b5f1af" d="M131 370q37-21 79-30l-3 8-37 15ZM368 354l39-5q39 10 68 25l-75-8Z"/>
      <path d="M425 427h22m-28 10h-16M178 399h11" stroke="#9feaff" strokeWidth="6"/>
      <Cloud x={414} y={380} color="#d9f6ff"/>
      <Cloud x={1} y={368} scale={.98} color="#e6f4ff"/>
      <Spark x={105} y={326} size={18}/>
    </Art>
    <Actor running={running} asset="Pip" x={59} y={-5} width={431}/>
    <div className="tour-greeting" lang="es"><Icon name="spain" size={44}/>¡Hola!</div>
  </>
}

function Flight({ night, running }: { night?: boolean, running: boolean }) {
  return <>
    <Art>
      <circle cx="266" cy="236" r="211" fill={night ? '#453b99' : '#a5e6ff'}/>
      {night ? <>
        <path d="M400 4a70 70 0 1 0 72 109A79 79 0 0 1 400 4" fill="#ffdf78"/>
        <path d="M391 16a61 61 0 0 0 66 100 78 78 0 0 1-66-100" fill="#fff1ad"/>
      </> : <>
        <circle cx="91" cy="113" r="60" fill="#ffdc62"/>
        <circle cx="91" cy="113" r="48" fill="#ffbd30"/>
        <Cloud x={8} y={122} scale={1.08}/>
      </>}
      <Spark x={267} y={45} size={15} color="#fff"/>
      <Cloud x={356} y={123} scale={1.38} color={night ? '#7667d9' : 'white'}/>
      <path d="M56 326q24-44 52-26 16-38 60-15 25-38 80-28 51 0 79 39 20-25 67-4 31-24 65 8 32-4 52 26Z" fill={night ? '#7161c9' : '#d5f6ff'}/>
      <g fill={night ? '#5a4fb7' : '#71c3f5'}>
        <path d="M71 350v-23h20v-29l33-23 30 23v29h15v-52h31v-15h42v42h28v-10h44v32h68v-35h37v-31h38v49h33v45Z"/>
        <path d="M390 336v-91h16v-41l6-13 7 13v36h13v95Z"/>
      </g>
      <g fill={night ? '#2f286e' : '#479ee4'}>
        <path d="M42 390v-44h44v-33l23-19 25 17v38h15v-66h23v66h34v-37h49v37h18v-86l27-21 25 21v37h28v23h37v-18h59v-18h18v40h42v63Z"/>
        <path d="M347 363v-47q3-23 22-26v-13h8v13q23 5 23 27v46Zm-59-106v-37h19v37"/>
        <path d="M144 288l15-34 17 34Zm143-64 11-26 11 26Z"/>
      </g>
      <path d="M97 318v8m14-8v8m47-28v10m75 17v8m57-52v8m16-8v8m-16 13v8m16-8v8m60 13v8m14-8v8m70-21v8" stroke={night ? '#ffd76a' : '#abedff'} strokeWidth="7"/>
      <ellipse cx="276" cy="391" rx="245" ry="60" fill={night ? '#6052b9' : '#79ccfa'}/>
      <path d="M21 374q0-28 30-25 6-40 53-35 29 2 37 37 21-13 42-1 32-34 77-13 37-32 73 1 30-25 47 0 26-38 76-23 32 6 34 32 39-5 43 23 1 36-259 36T21 374Z" fill={night ? '#8977e0' : '#cff4ff'}/>
      <Cloud x={85} y={343} scale={1.4} color={night ? '#7768d5' : '#a2e8ff'}/>
      <Cloud x={225} y={331} scale={2.05} color={night ? '#aea5ff' : 'white'}/>
      <Spark x={46} y={242} size={14} color={night ? '#fff' : '#609fee'}/>
      <Spark x={514} y={95} size={11}/>
    </Art>
    <Actor asset="Travel" running={running} x={60} y={11} width={440}/>
  </>
}

function CafeScene({ running }: { running: boolean }) {
  return <>
    <div className="tour-storefront"/>
    <Art>
      <path d="M41 392q0-52 240-52t240 52v16q0 49-240 49T41 408Z" fill="#df713d"/>
      <ellipse cx="281" cy="392" rx="240" ry="52" fill="#ffc680"/>
      <ellipse cx="281" cy="392" rx="225" ry="42" fill="#ffa45c"/>
      <Spark x={38} y={166}/>
      <Spark x={520} y={277} size={13} color="#ff8b45"/>
    </Art>
    <Actor running={running} asset="Cafe" x={82} y={78} width={395}/>
  </>
}

function Trail({ running }: { running: boolean }) {
  return <>
    <Art>
      <circle cx="270" cy="235" r="216" fill="#afeee5"/>
      <circle cx="420" cy="98" r="57" fill="#ffe275"/>
      <Cloud x={358} y={89}/>
      <Cloud x={53} y={55} scale={1.23}/>
      <path d="M47 307Q56 196 104 129q23-36 57 0l33 42q37-99 83-43l94 116 59-97q25-29 47 4 28 45 30 156Z" fill="#85d9b3"/>
      <path d="M54 224q87 34 155 9t170-18q71 0 122 62l-58 102H96Z" fill="#54caa0"/>
      <ellipse cx="282" cy="354" rx="247" ry="94" fill="#b0e990"/>
      <ellipse cx="260" cy="343" rx="225" ry="85" fill="#c8f3a1"/>
      <path d="M99 127q28-38 60-1l20 27q-18-7-31 5-14 11-23-7-14-11-41 1Z" fill="#f5ffed"/>
      <path d="M314 426C134 404 61 326 172 291S366 322 444 180" stroke="#fff" strokeWidth="12" strokeDasharray="9 20" fill="none"/>
      <Sprig x={97} y={372}/>
      <Sprig x={465} y={317} flip/>
      <g transform="translate(282 391)">
        <ellipse cy="13" rx="95" ry="48" fill="#5841bd"/>
        <ellipse rx="95" ry="48" fill="#8d70f3"/>
        <path d="M-73 3q2-23 46-29" stroke="#b7a4ff" strokeWidth="9" fill="none"/>
      </g>
      <g transform="translate(119 313)">
        <ellipse cy="10" rx="50" ry="28" fill="#5841bd"/>
        <ellipse rx="50" ry="28" fill="#8d70f3"/>
        <path d="m-16 0 12 10 22-19" stroke="white" strokeWidth="10" fill="none"/>
      </g>
      <g transform="translate(442 189)">
        <ellipse cy="9" rx="45" ry="27" fill="#5841bd"/>
        <ellipse rx="45" ry="27" fill="#8d70f3"/>
        <path d="M0-17 6-6 22-5 10 4 13 15 0 10-13 15-10 4-22-5-6-6Z" fill="white"/>
      </g>
      <Spark x={131} y={204} color="#fff"/>
      <Spark x={495} y={159}/>
    </Art>
    <Actor running={running} asset="Pip" x={83} y={40} width={405}/>
  </>
}

function Celebration({ treasure = false, running }: { treasure?: boolean, running: boolean }) {
  return <>
    <Art>
      <circle cx="276" cy="240" r="212" fill={treasure ? '#ffde79' : '#eeeaff'}/>
      {Array.from({ length: 12 }, (_, i) =>
        <path key={i} transform={`rotate(${i * 30} 276 240)`} fill={treasure ? '#ffefad' : '#ded4ff'}
          d="M276 240 254 50Q277 44 304 50Z"/>
      )}
      <path d="M26 195q31-3 13-27t18-15m410 181q39 1 22 25t19 12M387 67q1-37 24-20t19-14" stroke="#f86479" strokeWidth="11" fill="none"/>
      <path d="m36 262 12 10m119 147 16 8m308-277 9-17M225 47l7-16" stroke="#17c8a4" strokeWidth="12"/>
      <path d="m53 363 8 15m463-164 13 20m-135 178 17 5M307 48l-2-15" stroke="#a589ff" strokeWidth="13"/>
      <Spark x={57} y={82} size={13}/>
      <Spark x={112} y={321} size={26} color="#fff"/>
      <Spark x={403} y={103} size={17} color="#fff"/>
      {treasure ? <>
        <Stamp name="gem" x={70} y={145} size={78} rotation={-23}/>
        <Stamp name="gem" x={423} y={47} size={101} rotation={19}/>
        <Stamp name="gem" x={225} y={16} size={61} rotation={-10}/>
      </> : <>
        <Stamp name="xp" x={99} y={23} size={95} rotation={-14}/>
        <Stamp name="target" x={441} y={61} size={103} rotation={17}/>
        <Stamp name="medal" x={17} y={290} size={108} rotation={-18}/>
      </>}
    </Art>
    <Actor running={running} asset="Trophy" x={treasure ? 115 : 65} y={treasure ? 39 : 47} width={430}/>
    {treasure && <Art>
      <Stamp name="chest" x={24} y={228} size={213} rotation={-6}/>
      <Stamp name="gem" x={178} y={354} size={96} rotation={14}/>
      <Spark x={111} y={235} color="#fff"/>
    </Art>}
  </>
}

function Study({ running }: { running: boolean }) {
  return <>
    <Art>
      <circle cx="283" cy="234" r="214" fill="#d9ccff"/>
      <g transform="rotate(-13 272 230)">
        <rect x="73" y="50" width="372" height="342" rx="26" fill="#5e42c6"/>
        <rect x="73" y="42" width="372" height="332" rx="26" fill="#8360e7"/>
        <rect x="88" y="66" width="342" height="291" rx="16" fill="#d8d2ff"/>
        <rect x="88" y="57" width="342" height="291" rx="16" fill="#fff"/>
        <path d="M130 105h90m-90 42h267m-267 38h267m-267 38h267" stroke="#e6ddff" strokeWidth="14"/>
        <path d="M130 105h90" stroke="#a58df5" strokeWidth="14"/>
        <path d="M349 52h47v73l-24-15-23 15Z" fill="#ff6376"/>
        <path d="M349 52h29v56l-6-4-23 15Z" fill="#ff8792"/>
        {[119, 180, 241, 302].map(y => <g key={y}>
          <circle cx="110" cy={y} r="12" fill="#7256ca"/>
          <path d={`M58 ${y}h55`} stroke="#462f97" strokeWidth="18"/>
          <path d={`M58 ${y-4}h55`} stroke="#9c8cf1" strokeWidth="12"/>
        </g>)}
      </g>
      <Stamp name="cards" x={383} y={55} size={144} rotation={6}/>
      <Spark x={55} y={318}/>
      <Spark x={480} y={326} color="#fff"/>
    </Art>
    <Actor running={running} asset="Cafe" x={72} y={88} width={408}/>
  </>
}

function Hearts({ running }: { running: boolean }) {
  return <>
    <Art>
      <path d="M272 116C370-32 544 60 494 221Q464 330 272 449 60 312 42 208C11 54 180-16 272 116Z" fill="#ffe2ea"/>
      <path d="M89 158q19-66 79-65" fill="none" stroke="white" strokeWidth="21"/>
      <Stamp name="heart" x={27} y={221} size={79} rotation={-21}/>
      <Stamp name="heart" x={391} y={23} size={108} rotation={12}/>
      <Stamp name="heart" x={436} y={301} size={91} rotation={22}/>
      <Spark x={100} y={355} size={22} color="#ff7e99"/>
      <Spark x={501} y={178}/>
      <Spark x={131} y={192}/>
      <Spark x={219} y={44} size={12} color="#ffa8ba"/>
    </Art>
    <Actor running={running} asset="Pip" x={73} y={17} width={423}/>
  </>
}

function Friends({ running }: { running: boolean }) {
  return <>
    <Art>
      <circle cx="276" cy="232" r="211" fill="#9074ff"/>
      <Cloud x={52} y={56} scale={1.22} color="#ae96ff"/>
      <Cloud x={334} y={120} scale={1.53} color="#ae96ff"/>
      <ellipse cx="272" cy="391" rx="253" ry="50" fill="#5331bf"/>
      <Sprig x={91} y={379}/>
      <Sprig x={467} y={329} flip/>
      <Spark x={42} y={208} color="#fff"/>
      <Spark x={485} y={84} size={20}/>
      <Spark x={360} y={40} size={11} color="#fff"/>
      <Spark x={439} y={127} size={13} color="#fff"/>
    </Art>
    <Actor running={running} asset="Pip" x={-2} y={55} width={390}/>
    <Actor running={running} asset="Cafe" x={309} y={199} width={244}/>
  </>
}

function Phrasebook({ language }: { language: Language }) {
  const [index, setIndex] = useState(1)
  const move = (step: number) => setIndex((index + step + lessons.length) % lessons.length)
  return <div className="tour-book">
    <button onClick={() => move(-1)} aria-label="Previous phrase"><ChevronLeft /></button>
    <div aria-live="polite" aria-atomic="true">
      <b lang={language}>{lessons[index][language]}</b>
      <span>{lessons[index].en}</span>
    </div>
    <button onClick={() => move(1)} aria-label="Next phrase"><ChevronRight /></button>
  </div>
}

export function Tour({ running, toggle }: { running: boolean, toggle: () => void }) {
  const [language, setLanguage] = useState<Language>('es')
  return <div className="tour" id="top">
    <header>
      <div className="tour-bar">
        <Brand />
        <RateControl compact />
        <button className="tour-motion" aria-label={running ? 'Pause animations' : 'Play animations'} onClick={toggle}>
          {running ? <Pause size={18} fill="currentColor" /> : <Play size={18} fill="currentColor" />}
          <span>{running ? 'Pause' : 'Play'} animations</span>
        </button>
        <Start />
      </div>
    </header>

    <main>
      <Stop slug="hello" scene={<Hello running={running} />}>
        <h1>Big adventures<br/>start with<br/>a little <em>hello.</em></h1>
        <p>Join Pip for five quick café lessons in Spanish, French or Italian. Your first coffee order is just a few words away.</p>
        <div className="tour-actions">
          <Start />
          <a href="#languages">Take the tour <ArrowDown size={20} strokeWidth={3}/></a>
        </div>
      </Stop>

      <Stop slug="languages" scene={<Flight running={running} />}>
        <h2>Where will you <em>say hello?</em></h2>
        <p>Try a greeting in each language. On the learning path, use the flag to switch courses whenever you like.</p>
        <div className="tour-flags" role="group" aria-label="Preview a language">
          {languages.map(id => <button key={id} aria-pressed={id === language} onClick={() => setLanguage(id)}>
            <Icon name={courses[id].flag} size={31}/>{courses[id].title}
          </button>)}
        </div>
        <div className="tour-sample" aria-live="polite" lang={language}>{courses[language].greeting}</div>
      </Stop>

      <Stop slug="order" scene={<CafeScene running={running} />}>
        <h2>One coffee, <em>please.</em></h2>
        <p>Take a seat at Pip’s café. Learn to greet your server, order a drink, ask for water and get the bill. A little thank you goes a long way, too.</p>
        <div className="tour-order"><Icon name={courses[language].flag} size={38}/>
          <span lang={language}>{lessons[2][language]}</span>
        </div>
      </Stop>

      <Stop slug="path" scene={<Trail running={running} />}>
        <h2>Follow the <em>stars.</em></h2>
        <p>Each stop on your path teaches one phrase. Match the words to their meaning and the next lesson lights up.</p>
      </Stop>

      <Stop slug="quests" scene={<Celebration running={running} />}>
        <h2>Turn three lessons into <em>a quest.</em></h2>
        <p>Each new lesson earns you 10 XP. Finish three to reach your 30 XP goal and watch your progress fill up.</p>
        <div className="tour-quest">
          <Icon name="xp" size={49}/>
          <strong>Earn 30 XP</strong><span>30/30</span><i/>
        </div>
      </Stop>

      <Stop slug="guidebook" scene={<Study running={running} />}>
        <h2>Need a word?<br/><em>Take a peek.</em></h2>
        <p>Keep all five phrases close with the café guidebook. Flip through a few in {courses[language].title} right here.</p>
        <Phrasebook language={language}/>
      </Stop>

      <Stop slug="hearts" scene={<Hearts running={running} />}>
        <h2>Give it <em>another go.</em></h2>
        <p>A wrong answer costs a heart. Read the hint, try again and win a heart back by reviewing a lesson you’ve finished.</p>
      </Stop>

      <Stop slug="treasure" scene={<Celebration running={running} treasure />}>
        <h2>Find a little <em>treasure.</em></h2>
        <p>After lesson three, tap the chest on your path to collect 20 gems. A fresh chest awaits you in each language.</p>
      </Stop>

      <Stop slug="return" scene={<Flight running={running} night />}>
        <h2>A good place to <em>pause.</em></h2>
        <p>Learn one phrase before bed or all five on your lunch break. This browser remembers your place in each course.</p>
      </Stop>

      <Stop slug="start" scene={<Friends running={running} />}>
        <h2>Meet you at<br/><em>the café?</em></h2>
        <p>Pip’s saved you a seat.</p>
        <Start />
      </Stop>
    </main>
    <footer>
      <div className="tour-bar">
        <Brand />
        <span>Animated with Hive</span>
        <a href="#top">Back to top <ArrowUp size={20} strokeWidth={3}/></a>
      </div>
    </footer>
  </div>
}
