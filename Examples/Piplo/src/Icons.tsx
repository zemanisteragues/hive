// A common 48-unit grid keeps the silhouettes aligned. No shared SVG IDs are
// needed, so several copies can sit next to one another in a lesson or dialog.
function tricolor(left: string) {
  return (
    <g>
      <rect x="1" y="7" width="46" height="35" rx="7" fill="#e2e8f4" />
      <path fill="#fafbff" d="M15 7h18v31H15z" />
      <path fill={left} d="M8 7h8.5v35H8a7 7 0 0 1-7-7V14a7 7 0 0 1 7-7Z" />
      <path fill="#ff495b" d="M31.5 7H40a7 7 0 0 1 7 7v21a7 7 0 0 1-7 7h-8.5Z" />
      <path fill="#241258" opacity=".14" d="M1 31a7 7 0 0 0 7 7h32a7 7 0 0 0 7-7v4a7 7 0 0 1-7 7H8a7 7 0 0 1-7-7Z" />
      <path d="M5 15q0-4 4-4h3" fill="none" stroke="#fff" opacity=".32" strokeWidth="3" />
    </g>
  )
}

const icons = {
  learn: (
    <g transform="rotate(-7 24 24)">
      <path fill="#573cc4" d="M2 12q0-3 3-3h38q3 0 3 3v26q0 4-4 4H29c-1 4-9 4-10 0H6q-4 0-4-4Z" />
      <path fill="#795aff" d="M2 12q0-3 3-3h38q3 0 3 3v23q0 4-4 4H28q-4 5-8 0H6q-4 0-4-4Z" />
      <path fill="#b3a1ff" d="M6 10h36v23q0 2-2 2H30q-4 0-6 3-2-3-6-3H8q-2 0-2-2Z" />
      <path fill="#ede8ff" d="M6 7Q6 5 8 5h7q5 0 9 4v26q-4-4-10-4H8q-2 0-2-2Z" />
      <path fill="#faf8ff" stroke="#e7dfff" d="M42 7q0-2-2-2h-7q-5 0-9 4v26q4-4 10-4h6q2 0 2-2Z" />
      <path fill="#c0aeff" d="M21 6.8 24 9l1.7-1.4v26L24 35l-3-2.3Z" />
      <path d="M11 13h6m-6 6h6m-6 6h4m15-2h7" fill="none" stroke="#a38bf9" strokeWidth="2.8" />
      <path fill="#ffa12d" d="M30 5h7v13l-3.5-3-3.5 3Z" />
      <path fill="#ffcd39" d="M30 5h5v10.8l-1.5-1.2-3.5 3Z" />
    </g>
  ),
  practice: (
    <g transform="rotate(-42 24 24)">
      <rect x="-1" y="19" width="50" height="11" rx="4" fill="#1773d9" />
      <rect x="-1" y="18" width="50" height="8" rx="4" fill="#59cdff" />
      <path d="M15 21h18" stroke="#a4edff" strokeWidth="2" />
      <path d="M3 19q0-5 4-5h4v23H7q-4 0-4-5Zm42 0q0-5-4-5h-4v23h4q4 0 4-5Z" fill="#2062ce" />
      <rect x="3" y="13" width="8" height="20" rx="3.5" fill="#2fa5f8" />
      <rect x="37" y="13" width="8" height="20" rx="3.5" fill="#2fa5f8" />
      <rect x="9" y="9" width="10" height="32" rx="4.5" fill="#1a66d9" />
      <rect x="29" y="9" width="10" height="32" rx="4.5" fill="#1a66d9" />
      <rect x="9" y="7" width="10" height="29" rx="4.5" fill="#39b8ff" />
      <rect x="29" y="7" width="10" height="29" rx="4.5" fill="#39b8ff" />
      <path d="M12.5 17v-4a2.5 2.5 0 0 1 2-2.5M32.5 17v-4a2.5 2.5 0 0 1 2-2.5" stroke="#a7edff" strokeWidth="3" fill="none" />
    </g>
  ),
  quests: (
    <g transform="rotate(8 24 24)">
      <rect x="7" y="7" width="34" height="39" rx="6" fill="#079b83" />
      <rect x="7" y="5" width="34" height="37" rx="6" fill="#21c89d" />
      <rect x="11" y="10" width="26" height="29" rx="3.5" fill="#c0f4dd" />
      <rect x="11" y="9" width="26" height="27" rx="3.5" fill="#f2fffb" />
      <path d="M15 19.5 17.5 22l4-5M15 28.5l2.5 2.5 4-5" fill="none" stroke="#0cbd8e" strokeWidth="3.3" />
      <path d="M26 20h6m-6 9h5" stroke="#78d9bc" strokeWidth="3" />
      <path d="M20 5a4 4 0 1 1 8 0h1q3 0 3 3v3q0 2-2 2H18q-2 0-2-2V8q0-3 3-3Z" fill="#138774" />
      <rect x="16" y="5" width="16" height="6" rx="2.5" fill="#16aa88" />
      <circle cx="24" cy="5" r="1.8" fill="#91ebc3" />
    </g>
  ),
  league: (
    <g>
      <path d="M13 10H6q-3 0-2.5 4Q5 26 18 26m17-16h7q3 0 2.5 4Q43 26 30 26" fill="none" stroke="#ee8624" strokeWidth="5" />
      <path d="M13 9H6q-3 0-2.5 4 1 7 6 9M35 9h7q3 0 2.5 4-1 7-6 9" fill="none" stroke="#ffbd2d" strokeWidth="4" />
      <path fill="#ed8124" d="M20.5 25h7v6q0 4 6 5v3h-19v-3q6-1 6-5Z" />
      <path fill="#ffc331" d="M22 29h4v3l1 4h-7l2-4Z" />
      <path fill="#fb9b1c" d="M10 6h28l-1.4 12C34 35 14 35 11.4 18Z" />
      <path fill="#ffcf2e" d="M10 6h24l-.8 9c-1 10-10 17-18 10-3-3-4-7-5.2-19Z" />
      <rect x="8" y="3" width="32" height="6" rx="3" fill="#ffbd22" />
      <path d="M12 5.5h16M14 13l.4 3" stroke="#fff5a9" strokeWidth="3" />
      <path fill="#fff8c0" d="m24 10 2.3 4.1L31 15l-3.3 3.5.6 4.5-4.3-2-4.3 2 .6-4.5L17 15l4.7-.9Z" />
      <rect x="11" y="36" width="26" height="9" rx="3" fill="#b45e2a" />
      <rect x="11" y="35" width="26" height="7" rx="3" fill="#e68631" />
      <rect x="17" y="37" width="14" height="5" rx="1.5" fill="#ffde5a" />
    </g>
  ),
  profile: (
    <g>
      <circle cx="24" cy="24" r="24" fill="#ded6ff" />
      <path fill="#3b223f" d="M6 28Q1 15 11 11q1-6 9-6C24 0 36 3 37 10q10 2 6 13 4 10-3 15H10q-8-5-4-10Z" />
      <path fill="#7855e3" d="M6 39.87C9 35 15 33 24 33s16 2 18 6.87a24 24 0 0 1-36 0Z" />
      <path fill="#ffb438" d="m16 35 8 3 8-3c1 8-16 10-16 0Z" />
      <rect x="19" y="28" width="10" height="11" rx="5" fill="#b65c3e" />
      <rect x="6.5" y="21" width="35" height="8" rx="4" fill="#e48855" />
      <path fill="#ed9e6b" d="M10 17Q10 9 24 9t14 8v7c0 7-7 12-14 12s-14-4-14-12Z" />
      <path fill="#452545" d="M9 21C6 7 16 6 25 7c12-2 16 5 14 14q-4-1-6-6-5 1-8-3-3 6-14 5Z" />
      <path fill="none" stroke="#64364e" strokeWidth="3" d="M13 11q2-3 6-3m6-1q4-1 6 1" />
      <path stroke="#452540" d="M18 21v2m12-2v2" strokeWidth="3.4" />
      <path d="M20 27q4 3 8 0c0 6-8 6-8 0Z" fill="#fff" />
      <path d="M14 26h1m18 0h1" stroke="#e4795c" strokeWidth="3.4" />
      <path d="M9 29h.2m29.6 0h.2" stroke="#ffdb54" strokeWidth="3" />
    </g>
  ),
  flame: (
    <g>
      <path fill="#f65326" d="M20 3q1-3 4-1 10 6 10 17 3-1 4-6c6 7 7 16 3 23-3 6-9 10-17 10S10 42 7 36C2 25 8 18 14 13Q19 9 20 3Z" />
      <path fill="#ff8625" d="M20 3q1-3 4-1c6 4 8 11 6 19q4-1 6-4c5 13-2 24-12 24-11 0-18-8-17-17 1-5 4-8 7-11Q19 9 20 3Z" />
      <path fill="#ffdb36" d="M22 18q1-3 3-1 2 3 2 8l.4 3q2-1 3.6-5 5 7 2 13c-4 9-18 8-19-2-1-7 6-9 8-16Z" />
      <path fill="#fff3a0" d="M25 28q5 9 1 13-6 2-6-4 0-2 5-9Z" />
      <path d="M12 24q1-3 4-5" fill="none" stroke="#ffb762" strokeWidth="3" />
    </g>
  ),
  gem: (
    <g>
      <path fill="#1769dc" d="M10 7h28q2 0 3 2l6 10q1 2-1 4L27 44q-3 3-6 0L2 23q-2-2-1-4L7 9q1-2 3-2Z" />
      <path fill="#25afff" d="M10 5h28q2 0 3 2l5.5 10q1 2-1 4l-19 20q-2.5 2-5 0l-19-20q-2-2-1-4L7 7q1-2 3-2Z" />
      <path d="M1 18 8 6.3l5 11.7Zm12 0 11-13 11 13Z" fill="#6edeff" />
      <path d="M9 5h15L13 18Zm26 13 5-12 6.7 12Z" fill="#45caff" />
      <path d="M1 18h12l10 24ZM35 18h12L25 42Z" fill="#2689f8" />
      <path d="M13 18h22L24 42Z" fill="#26b4ff" />
      <path d="M24 5h14q2 0 2.5 1L35 18Z" fill="#36b9ff" />
      <path fill="#e3fbff" d="m13 7 1.8 7.2L22 16l-7.2 1.8L13 25l-1.8-7.2L4 16l7.2-1.8Z" />
    </g>
  ),
  heart: (
    <g>
      <path fill="#d92951" d="M24 11C17 2 1 5 1 20q0 10 20 24 3 2 6 0Q47 30 47 20c0-15-16-18-23-9Z" />
      <path fill="#ff475a" d="M24 10C16 0 1 4 1 17c0 9 9 16 20.5 23q2.5 1.5 5 0C38 33 47 26 47 17 47 4 32 0 24 10Z" />
      <path fill="#ff6875" d="M24 10C16 0 1 4 1 17c0 7 6 13 13 16C8 20 19 9 27 12Z" />
      <path d="M8 16q1-5 6-5" fill="none" stroke="#ffb8b6" strokeWidth="4" />
    </g>
  ),
  xp: (
    <g transform="rotate(7 24 24)">
      <path fill="#ec821e" d="M22 4h11q4 0 2 5l-4 9h8q4 2 0 6L19 46q-5 3-5-3l3-13H8q-4 0-2-5L17 7q1-3 5-3Z" />
      <path fill="#ffca22" d="M22 2h11q4 0 2 4l-7 11h10q4 0 2 3L18 43q-5 3-3-3l5-14H8q-4 0-2-3L17 5q1-3 5-3Z" />
      <path fill="#ffaf20" d="m15 40 5-14H7l21-9h10L22 28Z" />
      <path d="m15 17 6-10h4" stroke="#fff39e" fill="none" strokeWidth="4" />
    </g>
  ),
  target: (
    <g>
      <circle cx="21" cy="27" r="20" fill="#d83652" />
      <circle cx="21" cy="24" r="20" fill="#ff5363" />
      <circle cx="21" cy="24" r="15" fill="#fff" />
      <circle cx="21" cy="24" r="10.5" fill="#ff5363" />
      <circle cx="21" cy="24" r="5" fill="#fff" />
      <path d="M21 25 39 8" stroke="#354590" strokeWidth="4" />
      <path fill="#00a894" d="M32 15V9l8-8 1 6 6 2-8 8Z" />
      <path d="M32 15V9l8-8 1 6Z" fill="#3cddb4" />
    </g>
  ),
  cards: (
    <g>
      <g transform="rotate(-16 24 24)">
        <rect x="6" y="5" width="25" height="33" rx="4" fill="#7753e8" />
        <rect x="6" y="3" width="25" height="32" rx="4" fill="#a281ff" />
        <path d="M10 11V8q0-1 1-1h5" stroke="#d8c8ff" strokeWidth="3" fill="none" />
      </g>
      <g transform="rotate(12 27 27)">
        <rect x="14" y="10" width="28" height="35" rx="5" fill="#2676db" />
        <rect x="14" y="8" width="28" height="33" rx="5" fill="#42b6ff" />
        <path d="m21 32 6-15q1-2 2 0l6 15m-11-5h8" fill="none" stroke="#fff" strokeWidth="4.5" />
      </g>
    </g>
  ),
  chest: (
    <g>
      <ellipse cx="24" cy="43.5" rx="21" ry="2.7" fill="#442174" opacity=".1" />
      <rect x="4" y="17" width="40" height="26" rx="5" fill="#c5681e" />
      <rect x="4" y="20" width="40" height="20" rx="4" fill="#ffbd23" />
      <path fill="#9c4a28" d="M10 22h28v15H10Z" />
      <path fill="#d97228" d="M10 25h28v5H10Zm0 7h28v5H10Z" />
      <path fill="#ed8736" d="M10 26h28v2H10Zm0 7h28v2H10Z" />
      <path d="M7 29h.1M41 29h.1M7 36h.1M41 36h.1" stroke="#ffef77" strokeWidth="2.5" />
      <path d="M2 17Q2 5 12 5h24q10 0 10 12v5q0 2-2 2H4q-2 0-2-2Z" fill="#b25824" />
      <path d="M2 16Q2 4 12 4h24q10 0 10 12v4q0 2-2 2H4q-2 0-2-2Z" fill="#ffbe22" />
      <path d="M7 17q0-10 7-10h20q7 0 7 10v1H7Z" fill="#ce612d" />
      <path d="M7 16q.4-9 7-9h20q6.6 0 7 9Z" fill="#ef883a" />
      <path d="M8 12q1-4 6-4h20q5 0 6 4Z" fill="#ffac51" />
      <path d="M10 4h7q-4 3-4 16H6Q6 7 10 4Zm28 0h-7q4 3 4 16h7q0-13-4-16Z" fill="#ffd334" />
      <path d="M5 19.5h38M9 13q.3-3 1.9-5" stroke="#fff189" fill="none" strokeWidth="2.5" />
      <rect x="16" y="15" width="16" height="18" rx="4" fill="#9e4b29" />
      <rect x="16" y="14" width="16" height="17" rx="4" fill="#ed8e16" />
      <rect x="16" y="13" width="16" height="16" rx="4" fill="#ffdc42" />
      <path d="M19 17q0-1 1-1h7" stroke="#fff6ac" fill="none" strokeWidth="2" />
      <circle cx="24" cy="20.8" r="3.1" fill="#443154" />
      <path d="M22.7 21h2.6l1 5h-4.6Z" fill="#443154" />
    </g>
  ),
  medal: (
    <g>
      <path fill="#6144ca" d="M13 25h22l7 18-9-2-5 6-4-13-4 13-5-6-9 2Z" />
      <path fill="#9271ff" d="m8 38 5-12h22l5 12-8-1-3 4-5-10-5 10-3-4Z" />
      <circle cx="24" cy="20" r="17.5" fill="#e98516" />
      <circle cx="24" cy="18" r="17" fill="#ffcf38" />
      <circle cx="24" cy="18" r="13" fill="#f59919" />
      <circle cx="24" cy="19" r="12" fill="#ffb624" />
      <path d="m24 8 3.3 6.4L35 16l-5.3 5.2.9 7.2L24 25l-6.6 3.4.9-7.2L13 16l7.7-1.6Z" fill="#fff6b5" />
      <path d="M12 12q2-5 8-7" stroke="#fff193" strokeWidth="2.5" fill="none" />
    </g>
  ),
  spain: (
    <g>
      <rect x="1" y="7" width="46" height="35" rx="7" fill="#fb3e4b" />
      <path fill="#ffca2b" d="M1 15h46v17H1Z" />
      <path fill="#da283b" d="M1 31a7 7 0 0 0 7 7h32a7 7 0 0 0 7-7v4a7 7 0 0 1-7 7H8a7 7 0 0 1-7-7Z" />
      <path d="M5 14q0-3 4-3h6" fill="none" stroke="#ff9293" strokeWidth="3" />
      <path fill="#ed3d4f" d="M10 21h8v5a4 4 0 0 1-8 0ZM10 17l2 1.2 2-2.2 2 2.2 2-1.2-1 3h-6Z" />
      <path fill="#fff4dd" d="M7 21h2v7H7Zm12 0h2v7h-2Zm-5 0h3v3h-3Zm-3 4h3v3h-3Z" />
      <circle cx="14" cy="24.5" r="1.25" fill="#4279c8" />
    </g>
  ),
  france: tricolor('#2657cf'),
  italy: tricolor('#16b184'),
}

export type IconName = keyof typeof icons

export function Icon({ name, size = 32, className }: { name: IconName; size?: number; className?: string }) {
  return (
    <svg
      aria-hidden="true"
      className={className}
      width={size}
      height={size}
      viewBox="0 0 48 48"
      strokeLinecap="round"
      strokeLinejoin="round"
    >
      {icons[name]}
    </svg>
  )
}
