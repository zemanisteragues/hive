import { id, limits } from './model.js'

// Same continuous unit-step response as Sources/Hive/Spring.swift. Time is
// measured from the authored key, independent of the display refresh rate.
export function spring(seconds, frequency, damping) {
  if (!Number.isFinite(seconds) || !Number.isFinite(frequency) || !Number.isFinite(damping) ||
      frequency <= 0 || damping < 0) return NaN
  if (seconds <= 0) return 0
  const t = 2 * Math.PI * frequency * seconds
  if (!Number.isFinite(t)) return NaN
  if (damping < 1) {
    const w = Math.sqrt((1 - damping) * (1 + damping))
    return 1 - Math.exp(-damping * t) * (Math.cos(w * t) + damping * Math.sin(w * t) / w)
  }
  if (damping === 1) return 1 - (1 + t) * Math.exp(-t)
  const fast = damping + Math.sqrt(damping - 1) * Math.sqrt(damping + 1)
  const slow = 1 / fast, start = Math.exp(-slow * t)
  return 1 - start + slow * start * Math.expm1(-(fast - slow) * t) / (fast - slow)
}

// Hive v1 has no spring easing field. Bake one ordinary linear key at each
// intermediate frame. A smooth endpoint correction preserves the next authored
// pose exactly, even for a short interval that ends before the spring settles.
export function springSamples(frames, fps, frequency, damping) {
  if (!Number.isInteger(frames) || frames < 2 || frames > 1200 ||
      !Number.isInteger(fps) || fps < 1 || fps > limits.fps ||
      !(frequency >= 0.05 && frequency <= 30 && damping >= 0 && damping <= 5) ||
      !Number.isFinite(frequency) || !Number.isFinite(damping)) throw Error('Invalid spring settings.')
  const end = spring(frames / fps, frequency, damping)
  return Array.from({ length: frames - 1 }, (_, index) => {
    const f = index + 1, u = f / frames
    return spring(f / fps, frequency, damping) + (1 - end) * u * u * (3 - 2 * u)
  })
}

export function intervals(session) {
  const result = []
  for (const track of session.tracks) {
    const index = track.keys.findIndex(k => k.frame === session.frame)
    const left = track.keys[index], right = track.keys[index + 1]
    if (!left || !right || left.value === right.value || right.frame - left.frame < 2) continue
    result.push({ track, index, left, right, frames: right.frame - left.frame })
  }
  return result
}

export function checkSpring(session, ranges) {
  if (!ranges.length) throw Error('Select a key with a different value at least two frames later.')
  if (ranges.some(range => range.frames > 1200)) throw Error('Choose intervals up to 1,200 frames each.')
  const count = ranges.reduce((n, r) => n + r.frames - 1, 0)
  if (count + session.clip.tracks.reduce((n,t) => n + t.keys.length, 0) > limits.keys) {
    throw Error('The spring would exceed 20,000 keys. Shorten the interval.')
  }
  return count
}

export function applySpring(session, frequency, damping) {
  if (!session.layer || session.layer.locked) throw Error('Select an unlocked layer.')
  const ranges = intervals(session)
  checkSpring(session, ranges)
  const tracks = ranges.map(({ track, index, left, right, frames }) => {
    const keys = springSamples(frames, session.clip.fps, frequency, damping).map((progress, i) => {
      const value = left.value + progress * (right.value - left.value)
      if (!Number.isFinite(value) || Math.abs(value) > limits.coordinate) throw Error('Spring exceeds the coordinate limit.')
      return { id: id(), frame: left.frame + i + 1, value, easing: { linear: {} } }
    })
    return { track, index, left, keys }
  })
  for (const { track, index, left, keys } of tracks) {
    left.easing = { linear: {} }
    track.keys.splice(index + 1, 0, ...keys)
  }
}
