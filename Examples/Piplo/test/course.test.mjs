import assert from 'node:assert/strict'
import test from 'node:test'
import {
  answer, choicesFor, claimChest, initialProfile, lessons, loadProfile, storageKey,
} from '../src/course.ts'

test('only the next lesson can advance a course, up to the last lesson', () => {
  let profile = { ...initialProfile, language: 'fr' }
  for (let index = 0; index < lessons.length; index++) {
    for (const invalid of [-1, index + 1]) {
      assert.equal(answer(profile, invalid, true), profile)
      assert.equal(answer(profile, invalid, false), profile)
    }
    const next = answer(profile, index, true)
    assert.deepEqual(next, {
      ...profile,
      progress: { ...profile.progress, fr: index + 1 },
      xp: profile.xp + 10,
      correct: profile.correct + 1,
      completed: profile.completed + 1,
    })
    profile = next
  }
  assert.equal(answer(profile, lessons.length, true), profile)
})

test('mistakes cost one heart and cannot take the balance below zero', () => {
  let profile = initialProfile
  for (let hearts = 4; hearts >= 0; hearts--) {
    profile = answer(profile, profile.progress.es, false)
    assert.deepEqual(profile, { ...initialProfile, hearts })
  }
  assert.deepEqual(answer(profile, 0, false), profile)
})

test('a review earns five XP and restores one heart without repeating completion', () => {
  const profile = { ...initialProfile, hearts: 4 }
  const reviewed = answer(profile, 0, true)
  assert.deepEqual(reviewed, {
    ...profile, xp: profile.xp + 5, correct: profile.correct + 1, hearts: 5,
  })
  assert.equal(answer(reviewed, 0, true).hearts, 5)
})

test('each language unlocks its own chest after three lessons and pays out once', () => {
  let profile = initialProfile
  for (const language of ['es', 'fr', 'it']) {
    profile = { ...profile, language }
    const before = profile
    for (let index = profile.progress[language]; index < 3; index++) {
      assert.equal(claimChest(profile), profile)
      profile = answer(profile, index, true)
    }
    profile = claimChest(profile)
    assert.deepEqual(profile.progress, { ...before.progress, [language]: 3 })
    assert.deepEqual(profile.chests, { ...before.chests, [language]: true })
    assert.equal(profile.gems, before.gems + 20)
    assert.equal(claimChest(profile), profile)
  }
})

test('every lesson offers the answer and two distinct, valid alternatives', () => {
  for (const index of lessons.keys()) {
    const choices = choicesFor(index)
    assert.equal(choices.length, 3)
    assert.equal(new Set(choices).size, 3)
    assert.ok(choices.includes(index))
    assert.ok(choices.every(id => Number.isInteger(id) && id >= 0 && id < lessons.length))
  }
})

test('saved progress and settings load, with a fallback for invalid or inaccessible storage', t => {
  const original = Object.getOwnPropertyDescriptor(globalThis, 'localStorage')
  let data
  const storage = { getItem: key => key === storageKey ? data : null }
  Object.defineProperty(globalThis, 'localStorage', { configurable: true, value: storage })
  t.after(() => {
    if (original) Object.defineProperty(globalThis, 'localStorage', original)
    else delete globalThis.localStorage
  })

  const earned = claimChest(answer(initialProfile, 2, true))
  const saved = { ...earned, language: 'it', name: 'Sam', motion: false }
  data = JSON.stringify(saved)
  assert.deepEqual(loadProfile(), saved)

  for (const rate of [undefined, 60, 120, 0, "60", 240]) {
    data = JSON.stringify({ ...saved, frameRate: rate })
    assert.deepEqual(loadProfile(), { ...saved, frameRate: rate === 60 ? 60 : 120 })
  }

  for (data of [
    null, '{', '{}',
    JSON.stringify({ ...saved, language: 'unknown' }),
    JSON.stringify({ ...saved, hearts: 6 }),
    JSON.stringify({ ...saved, xp: -1 }),
    JSON.stringify({ ...saved, progress: { ...saved.progress, es: lessons.length + 1 } }),
  ]) {
    assert.deepEqual(loadProfile(), initialProfile)
  }
  storage.getItem = () => { throw new Error('Storage unavailable') }
  assert.deepEqual(loadProfile(), initialProfile)
})
