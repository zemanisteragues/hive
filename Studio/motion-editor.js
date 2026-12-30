import { easePoints } from './model.js'
import { applySpring, checkSpring, intervals, springSamples } from './motion.js'

const $ = id => document.getElementById(id)
const clamp = (v, min, max) => Math.max(min, Math.min(max, v))
const round = n => Math.round(n * 1000) / 1000

// Use a graph with an overshoot margin. Hold the input scale steady while a
// handle moves and retain full authored precision until a control is edited.
export function editMotion(session, edit) {
  if (!session.keys.length || session.layer.locked) return
  const dialog = $('motion-editor'), form = $('motion-form'), mode = $('motion-mode')
  const plot = $('motion-plot'), handles = $('motion-handles'), hint = $('motion-hint'), apply = $('motion-apply')
  const fields = ['curve-x1','curve-y1','curve-x2','curve-y2'].map($)
  const start = easePoints(session.keys[0].easing) ?? easePoints('linear')
  fields.forEach((field, i) => { field.value = start[i] })
  const points = () => fields.map(field => field.valueAsNumber)
  const parameters = () => [$('spring-hz').valueAsNumber, $('spring-damping').valueAsNumber]
  const ranges = intervals(session)
  let drag = null, top, bottom
  mode.value = 'cubic'
  function draw() {
    const bake = mode.value === 'spring'
    $('motion-spring').disabled = $('motion-spring').hidden = !bake
    $('motion-cubic').disabled = $('motion-cubic').hidden = bake
    handles.style.display = bake ? 'none' : ''
    apply.textContent = bake ? 'Bake spring' : 'Apply'
    apply.disabled = true
    if (!form.checkValidity()) {
      hint.textContent = 'Check the highlighted fields.'
      return
    }
    const [x1, y1, x2, y2] = points()
    let samples
    if (bake) {
      try {
        const count = checkSpring(session, ranges)
        samples = [0, ...springSamples(ranges[0].frames, session.clip.fps, ...parameters()), 1]
        hint.textContent = 'Previewing ' + ranges[0].track.prop + '. Adds ' + count +
          ' linear key' + (count === 1 ? '' : 's') + ' across changing properties up to their next keys. Undo restores the original curves.'
      } catch (error) {
        hint.textContent = error.message
        $('motion-line').removeAttribute('d')
        return
      }
    } else {
      hint.textContent = 'Drag the handles or enter coordinates. Apply replaces the outgoing curve on every key of this layer at frame ' + session.frame + '.'
    }
    if (!drag) {
      top = Math.max(1.5, ...(samples ?? [y1,y2]))
      bottom = Math.min(-0.5, ...(samples ?? [y1,y2]))
    }
    const x = t => 15 + t * 290
    const y = v => 12 + 152 * (top - v) / (top - bottom)
    const point = (t,v) => round(x(t)) + ' ' + round(y(v))
    $('motion-grid').setAttribute('d', 'M15 ' + y(0) + 'H305M15 ' + y(1) + 'H305M15 12V164M305 12V164')
    const line = $('motion-line')
    if (samples) {
      line.setAttribute('d', 'M' + samples.map((v, i) => point(i / (samples.length - 1), v)).join('L'))
    } else {
      line.setAttribute('d', 'M' + point(0,0) + 'C' + [point(x1,y1),point(x2,y2),point(1,1)].join(' '))
      handles.querySelector('path').setAttribute('d', 'M' + point(0,0) + 'L' + point(x1,y1) + 'M' + point(1,1) + 'L' + point(x2,y2))
      for (const [i, circle] of handles.querySelectorAll('circle').entries()) {
        circle.setAttribute('cx', x(i ? x2 : x1))
        circle.setAttribute('cy', y(i ? y2 : y1))
      }
    }
    apply.disabled = false
  }
  plot.onpointerdown = event => {
    if (event.button !== 0 || !event.isPrimary || !event.target.hasAttribute('data-handle')) return
    event.preventDefault()
    plot.setPointerCapture(event.pointerId)
    drag = { pointer: event.pointerId, index: Number(event.target.dataset.handle), original: points() }
  }
  plot.onpointermove = event => {
    if (drag?.pointer !== event.pointerId) return
    const p = new DOMPoint(event.clientX,event.clientY).matrixTransform(plot.getScreenCTM().inverse())
    fields[drag.index].value = round(clamp((p.x - 15) / 290, 0, 1))
    fields[drag.index + 1].value = round(clamp(top - (p.y - 12) * (top - bottom) / 152, bottom, top))
    draw()
  }
  plot.onpointercancel = plot.onlostpointercapture = plot.onpointerup = event => {
    if (drag?.pointer !== event.pointerId) return
    if (event.type === 'pointercancel') fields.forEach((field,i) => { field.value = drag.original[i] })
    drag = null
    draw()
  }
  form.oninput = mode.onchange = draw
  form.onsubmit = event => {
    event.preventDefault()
    if (apply.disabled) return
    dialog.close()
    edit(() => {
      if (mode.value === 'spring') return applySpring(session, ...parameters())
      const [_0,_1,_2,_3] = points()
      for (const key of session.keys) key.easing = { cubic: { _0, _1, _2, _3 } }
    })
  }
  dialog.onclose = () => {
    plot.onpointerdown = plot.onpointermove = plot.onpointercancel = plot.onpointerup = plot.onlostpointercapture = null
    form.oninput = form.onsubmit = mode.onchange = null
    $('curve')?.focus({ preventScroll:true })
  }
  draw()
  dialog.showModal()
}
