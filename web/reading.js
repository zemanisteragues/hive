// Every guide and post is in the HTML. With scripting off the links are plain anchors.
(() => {
  const $ = selector => document.querySelector(selector)
  const articles = [...document.querySelectorAll('main article')]
  const journal = $('#journal')
  const title = document.title
  const entries = [...document.querySelectorAll('[data-entry]')].map(link => {
    const article = document.getElementById(link.hash.slice(1))
    // Exclude navigation to the next article from full-text matches.
    const body = [...article.children].filter(el => !el.matches('.follow, .back'))
    const text = [link, ...body].map(el => el.textContent).join(' ').toLowerCase()
    const numbers = new Set(text.match(/\d+(?:[.,]\d+)*/g))
    return { link, article, text, numbers }
  })
  const search = $('#search')
  const clear = $('.finder button')
  const result = $('.matches')
  function filter() {
    const terms = search.value.toLowerCase().trim().split(/\s+/).filter(Boolean)
    let count = 0
    for (const { link, text, numbers } of entries) {
      // A search for frame 17 should not match a 177,201-byte file.
      link.hidden = !terms.every(term => /^\d+$/.test(term) ? numbers.has(term) : text.includes(term))
      if (!link.hidden) count++
    }
    clear.hidden = !search.value
    result.textContent = !terms.length ? '' : !count
      ? 'No matches. Try a word like “Pip” or clear your search.'
      : count + (count === 1 ? ' match' : ' matches')
  }
  function resetSearch() {
    search.value = ''
    filter()
    search.focus()
  }
  $('.finder').hidden = false
  search.oninput = filter
  clear.onclick = resetSearch
  search.onkeydown = event => {
    if (event.key === 'Escape') resetSearch()
    if (event.key === 'Enter') entries.find(entry => !entry.link.hidden)?.link.click()
  }
  filter()

  const video = $('#timing video')
  if (video) {
    const markers = [...document.querySelectorAll('[data-frame]')]
    const descriptions = ['Nia looks back.', 'At the top of the jump.', 'Moss catches his boot.',
      'Moss hits the road.', 'Moss lifts his head.']
    const caption = $('#moment')
    // Some hosts serve the complete MP4 even for Range requests. In that case
    // Chrome can play it but cannot seek. Fetch this short clip once on demand
    // and let the browser seek within the local Blob for the rest of the page.
    const original = video.src
    let clip
    async function loadClip() {
      const response = await fetch(original)
      if (!response.ok) throw new Error('Video unavailable')
      return URL.createObjectURL(await response.blob())
    }
    $('.cues').hidden = false
    markers.forEach((button, i) => {
      const frame = Number(button.dataset.frame)
      button.setAttribute('aria-label', 'Frame ' + frame + '. ' + descriptions[i])
      button.onclick = async () => {
        video.pause()
        const time = (frame + 0.5) / 30
        for (const marker of markers) marker.setAttribute('aria-pressed', String(marker === button))
        if (!video.seekable.length || video.seekable.end(0) < time) {
          caption.textContent = 'Frame ' + frame + ' · Loading…'
          try {
            clip ??= loadClip()
            const url = await clip
            // Playback or a different frame may have been selected meanwhile.
            if (button.getAttribute('aria-pressed') !== 'true') return
            if (video.src !== url) {
              video.src = url
              video.preload = 'auto'
            }
          } catch {
            clip = null
            if (button.getAttribute('aria-pressed') !== 'true') return
            button.setAttribute('aria-pressed', 'false')
            caption.textContent = 'Could not load this frame. Try again or use the video controls.'
            return
          }
        }
        if (video.readyState === 0) {
          video.onloadedmetadata = () => {
            video.onloadedmetadata = null
            video.currentTime = time
          }
        } else {
          video.currentTime = time
        }
        caption.textContent = 'Frame ' + frame + ' · ' + descriptions[i]
      }
    })
    video.onplay = () => {
      video.onloadedmetadata = null
      for (const marker of markers) marker.setAttribute('aria-pressed', 'false')
      caption.textContent = 'Choose a frame to pause the chase.'
    }
  }

  let player, animation
  async function showPip() {
    if (player) return
    try {
      const { default: mount } = await import('/players/Pip.js')
      if ($('#pip').hidden || player) return
      player = mount($('#pip-stage'), { autoplay: false, label: 'Pip' })
    } catch {
      $('.pip-controls p').textContent = 'Preview unavailable. Open the sample in Hive to try Hover and Jump.'
      return
    }
    $('.pip-controls p').textContent = 'Set Hover, then press Jump. Try switching Hover off while Pip is in the air.'
    $('.pip-view img').hidden = true
    $('#pip-test').hidden = false
    // Only run the player during a requested interaction. Stop after the landing and crossfade.
    let hover = false
    const status = $('#pip-state')
    function animate() {
      cancelAnimationFrame(animation)
      let previous = performance.now()
      let remaining = 1.55
      function tick(now) {
        const step = Math.max(0, Math.min(0.1, (now - previous) / 1000))
        previous = now
        remaining -= step
        player.advance(step)
        const state = 'State · ' + player.state
        if (status.textContent !== state) status.textContent = state
        if (remaining > 0) animation = requestAnimationFrame(tick)
      }
      animation = requestAnimationFrame(tick)
    }
    $('#hover').onclick = () => {
      hover = !hover
      $('#hover').setAttribute('aria-pressed', String(hover))
      $('#hover').textContent = hover ? 'Hover on' : 'Hover off'
      player.set('Hover', Number(hover))
      animate()
    }
    $('#jump').onclick = () => {
      player.fire('Jump')
      animate()
    }
  }

  function read(navigating) {
    const requested = articles.find(article => '#' + article.id === location.hash)
    const active = requested || (journal ? null : articles[0])
    // A skip link should keep the active article open.
    $('.skip').href = active ? '#' + active.id : '#main'
    if (journal) {
      journal.hidden = !!active
      if (active?.id !== 'timing') video.pause()
      if (active?.id === 'pip') showPip()
      else if (player) {
        cancelAnimationFrame(animation)
        player.destroy()
        player = null
        $('#pip-test').hidden = true
        $('.pip-view img').hidden = false
        $('#hover').setAttribute('aria-pressed', 'false')
        $('#hover').textContent = 'Hover off'
        $('#pip-state').textContent = 'State · Hello'
      }
    }
    for (const { link, article } of entries) {
      article.hidden = article !== active
      if (article === active) {
        link.setAttribute('aria-current', 'location')
        if (journal) article.querySelector('h2').setAttribute('aria-level', '1')
      } else link.removeAttribute('aria-current')
    }
    document.title = active ? active.querySelector('h2').textContent + ' — ' + title.split(' — ')[0] : title
    if (navigating || requested) {
      const target = requested || (journal && location.hash === '#journal' ? journal : null)
      if (target) {
        if (navigating) target.focus({ preventScroll: true })
        target.scrollIntoView({ block: 'start', behavior: 'instant' })
      } else if (navigating && !location.hash) {
        window.scrollTo({ top: 0, behavior: 'instant' })
      }
    }
  }
  read(false)
  window.addEventListener('hashchange', () => read(true))
})()
