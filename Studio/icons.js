// Draw toolbar icons on a consistent 24 px grid. Paths are application constants.
const paths = {
  down: 'm6 9 6 6 6-6', up: 'm6 15 6-6 6 6',
  select: 'm5 3 14 10-7 1-3.5 6Z', hand: 'M7 13V6a1.6 1.6 0 0 1 3.2 0v4-6a1.6 1.6 0 0 1 3.2 0v6-4.5a1.6 1.6 0 0 1 3.2 0V11 8a1.6 1.6 0 0 1 3.2 0v6c0 9-10 10-13 5l-4-6a1.7 1.7 0 0 1 2.5-2Z',
  rect: 'M5 4h14q1 0 1 1v14q0 1-1 1H5q-1 0-1-1V5q0-1 1-1Z',
  ellipse: 'M21 12a9 9 0 1 1-18 0 9 9 0 1 1 18 0Z',
  polygon: 'M12 2 21 9 18 20H6L3 9Z', star: 'm12 2 3 6.5 7 .9-5.1 5.1 1.3 7-6.2-3.4-6.2 3.4 1.3-7L2 9.4l7-.9Z',
  pen: 'M4 16 16 4q2.5-2.5 4 0 2 2 0 4L8 20l-5 1ZM14 6l4 4', path: 'M3 19C3 4 21 21 21 5M1 17h4v4H1ZM19 3h4v4h-4Z',
  text: 'M4 7V4h16v3M12 4v16M8 20h8',
  plus: 'M5 12h14M12 5v14', minus: 'M5 12h14',
  undo: 'm9 5-6 6 6 6M3 11h11q7 0 7 8', redo: 'm15 5 6 6-6 6M21 11H10q-7 0-7 8',
  save: 'M12 3v12m-5-5 5 5 5-5M4 15v5h16v-5', folder: 'M3 19V5h7l2 3h9v11ZM3 19l3-8h15',
  check: 'm5 12 4.5 4.5L19 7', help: 'M21 12a9 9 0 1 1-18 0 9 9 0 1 1 18 0ZM9 9a3 3 0 1 1 5 2c-1 1-2 1-2 3M12 17h.01',
  image: 'M3 4h18v16H3ZM3 17l6-6 4 4 3-3 5 5M16 8a1 1 0 1 1-2 0 1 1 0 1 1 2 0',
  landscape: 'M3 4h18v16H3ZM3 17l6-6 4 4 3-3 5 5M16 8a1 1 0 1 1-2 0 1 1 0 1 1 2 0',
  settings: 'M4 6h8m4 0h4M4 12h3m4 0h9M4 18h10m4 0h2M14 4v4M9 10v4M16 16v4',
  group: 'M3 3h7v7H3zM14 3h7v7h-7zM3 14h7v7H3zM14 14h7v7h-7z',
  bone: 'M6 20l-2-2 2-5L19 5 11 18zM17 5a2 2 0 1 0 4 0 2 2 0 1 0-4 0',
  board: 'M7 3v18M17 3v18M3 7h18M3 17h18', layers: 'm12 3 10 5-10 5L2 8ZM2 12l10 5 10-5M2 16l10 5 10-5',
  duplicate: 'M4 15V4h11M9 9h11v11H9Z', trash: 'M3 6h18M9 6V3h6v3M6 6l1 15h10l1-15M10 10v7M14 10v7',
  eye: 'M2 12q10-14 20 0Q12 26 2 12ZM15 12a3 3 0 1 1-6 0 3 3 0 1 1 6 0Z',
  hidden: 'M3 3l18 18M4.5 9Q3 10 2 12q6 9 14 6M9 6q7-2 13 6l-2 3',
  lock: 'M5 10h14v10H5ZM8 10V7a4 4 0 0 1 8 0v3', unlock: 'M5 10h14v10H5ZM8 10V7a4 4 0 0 1 8 0',
  timeline: 'M4 4v16M8 6h12v4H8ZM8 14h8v4H8Z', play: 'M7 4 20 12 7 20Z', pause: 'M7 5h3v14H7ZM15 5h3v14h-3Z',
  prev: 'M5 5v14M18 5 8 12l10 7Z', next: 'M19 5v14M6 5l10 7-10 7Z',
  loop: 'M4 11V9q0-3 3-3h13l-3-3m3 3-3 3M20 13v2q0 3-3 3H4l3 3m-3-3 3-3',
  pingpong: 'M3 8h18l-4-4m4 12H3l4 4', once: 'M4 12h16l-5-5m5 5-5 5',
  motion: 'M4 18C10 18 14 6 20 6M2 16h4v4H2ZM18 4h4v4h-4Z',
  keyplus: 'M12 2 22 12 12 22 2 12ZM12 9v6m-3-3h6', key: 'M12 4 20 12 12 20 4 12Z',
  record: 'M18 12a6 6 0 1 1-12 0 6 6 0 1 1 12 0Z', rotate: 'M6 19a9 9 0 1 0-2-10M4 4v5h5',
}

export function icon(name) {
  return `<svg class="icon ${name}" viewBox="0 0 24 24" aria-hidden="true"><path d="${paths[name]}"/></svg>`
}

export function decorate(root) {
  for (const el of root.querySelectorAll('[data-icon]')) {
    el.innerHTML = icon(el.dataset.icon)
    if (el.ariaLabel) el.title = el.ariaLabel
  }
}
