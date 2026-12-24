export const courses = {
  es: { title: 'Spanish', flag: 'spain', greeting: '¡Hola!' },
  fr: { title: 'French', flag: 'france', greeting: 'Bonjour !' },
  it: { title: 'Italian', flag: 'italy', greeting: 'Ciao!' },
} as const

export type Language = keyof typeof courses
export const languages = Object.keys(courses) as Language[]

export const lessons = [
  { title: 'Say hello', en: 'Hello!', es: '¡Hola!', fr: 'Bonjour !', it: 'Ciao!' },
  { title: 'Be polite', en: 'Thank you', es: 'Gracias', fr: 'Merci', it: 'Grazie' },
  { title: 'Order a drink', en: 'A coffee, please', es: 'Un café, por favor', fr: 'Un café, s’il vous plaît', it: 'Un caffè, per favore' },
  { title: 'Ask for water', en: 'A glass of water', es: 'Un vaso de agua', fr: 'Un verre d’eau', it: 'Un bicchiere d’acqua' },
  { title: 'Pay the bill', en: 'The bill, please', es: 'La cuenta, por favor', fr: 'L’addition, s’il vous plaît', it: 'Il conto, per favore' },
] as const

export const initialProfile = {
  name: 'Alex',
  language: 'es' as Language,
  progress: { es: 2, fr: 0, it: 0 },
  chests: { es: false, fr: false, it: false },
  xp: 20, gems: 420, hearts: 5, correct: 3, completed: 2,
  motion: null as boolean | null,
  frameRate: 120 as 60 | 120,
}
export type Profile = typeof initialProfile

export const storageKey = 'piplo:profile:1'
export function loadProfile(): Profile {
  try {
    const saved: Profile = JSON.parse(localStorage.getItem(storageKey) || 'null')
    if (saved && languages.includes(saved.language) && typeof saved.name === 'string'
      && (saved.motion === null || typeof saved.motion === 'boolean')
      && languages.every(id => Number.isInteger(saved.progress[id]) && saved.progress[id] >= 0
        && saved.progress[id] <= lessons.length && typeof saved.chests[id] === 'boolean')
      && [saved.xp, saved.gems, saved.hearts, saved.completed, saved.correct].every(n => Number.isSafeInteger(n) && n >= 0)
      && saved.hearts <= 5) {
      // A missing or invalid playback setting must never cost a learner their progress.
      return { ...saved, frameRate: saved.frameRate === 60 ? 60 : 120 }
    }
  } catch {
    // Storage may be unavailable or contain a partial save.
  }
  return initialProfile
}

export function choicesFor(index: number) {
  const order = [index, (index + 1) % lessons.length, (index + 2) % lessons.length]
  for (let i = order.length - 1; i > 0; i--) {
    const j = Math.floor(Math.random() * (i + 1))
    ;[order[i], order[j]] = [order[j], order[i]]
  }
  return order
}

export function answer(profile: Profile, index: number, correct: boolean): Profile {
  const language = profile.language
  const done = profile.progress[language]
  if (index < 0 || index > done || index >= lessons.length) return profile
  if (!correct) return { ...profile, hearts: Math.max(0, profile.hearts - 1) }
  const review = index < done
  return {
    ...profile,
    progress: { ...profile.progress, [language]: review ? done : done + 1 },
    xp: profile.xp + (review ? 5 : 10),
    hearts: Math.min(5, profile.hearts + (review ? 1 : 0)),
    completed: profile.completed + (review ? 0 : 1),
    correct: profile.correct + 1,
  }
}

export function claimChest(profile: Profile): Profile {
  const language = profile.language
  if (profile.progress[language] < 3 || profile.chests[language]) return profile
  return { ...profile, gems: profile.gems + 20, chests: { ...profile.chests, [language]: true } }
}

export function standings(profile: Profile) {
  return [
    { name: 'Maya', score: 510 },
    { name: 'Leo', score: 465 },
    { name: 'Lina', score: 430 },
    { name: profile.name, score: 400 + profile.xp, you: true },
    { name: 'Owen', score: 385 },
  ].sort((a, b) => b.score - a.score)
}
