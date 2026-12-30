// npm ci --prefix Examples/Piplo && node --test Scripts/check-seo.mjs
// Set HIVE_SITE_URL to check the same paths on a deployed origin.
import assert from 'node:assert/strict'
import { createHash } from 'node:crypto'
import { readdir, readFile } from 'node:fs/promises'
import { createRequire } from 'node:module'
import { relative } from 'node:path'
import { after, before, test } from 'node:test'
import { fileURLToPath } from 'node:url'

const { chromium } = createRequire(new URL('../Examples/Piplo/package.json', import.meta.url))('playwright-core')
const web = new URL('../web/', import.meta.url)
const publicOrigin = 'https://hive.vimanyusharma.com'
const deployed = process.env.HIVE_SITE_URL
const { origin } = new URL(deployed || 'https://hive.test')
const files = new Set((await readdir(web, { recursive: true, withFileTypes: true }))
  .filter(file => file.isFile()).map(file => '/' + relative(fileURLToPath(web), file.parentPath + '/' + file.name)))
const routes = new Map([...files].filter(file => file.endsWith('.html') && file !== '/404.html')
  .map(file => [file === '/index.html' ? '/' : file.slice(0, -5), file]))
const pages = new Map(routes)
pages.delete('/studio') // The editor is reachable via ordinary links and excluded from the sitemap.
const notFound = '/nonexistent-hive-page-for-testing'
const blocked = /\b(noindex|nofollow|none)\b/i
let browser, page
before(async () => {
  browser = await chromium.launch({ channel: 'chrome' })
  // Test the response a crawler sees before any scripts run.
  page = await browser.newPage({ javaScriptEnabled: false, serviceWorkers: 'block' })
  page.setDefaultTimeout(deployed ? 20000 : 5000)
  await page.route('**/*', route => {
    const url = new URL(route.request().url())
    if (url.origin !== origin) return route.abort()
    if (deployed) return route.continue()
    const file = routes.get(url.pathname) ?? url.pathname
    if (!files.has(file)) return route.fulfill({ status: 404, path: fileURLToPath(new URL('404.html', web)) })
    return route.fulfill({ path: fileURLToPath(new URL('.' + file, web)) })
  })
})
after(async () => { await browser?.close() })

async function text(path, mime) {
  if (!deployed) return readFile(new URL('.' + path, web), 'utf8')
  const response = await fetch(origin + path, { redirect: 'manual', signal: AbortSignal.timeout(15000) })
  assert.equal(response.status, 200, path)
  assert.match(response.headers.get('content-type'), mime, path)
  return response.text()
}

test('robots allows crawling and the XML sitemap covers every indexable page once', async () => {
  const robots = await text('/robots.txt', /^text\/plain/i)
  assert.match(robots, /^user-agent:\s*\*\s*$/im)
  const sitemaps = [...robots.matchAll(/^sitemap:[ \t]*(\S+)/gim)].map(m => m[1])
  assert.ok(sitemaps.includes(publicOrigin + '/sitemap.xml'), 'No sitemap in robots.txt')
  const xml = await text('/sitemap.xml', /^(application|text)\/xml/i)
  const entries = await page.evaluate(source => {
    const doc = new DOMParser().parseFromString(source, 'application/xml')
    const root = doc.documentElement
    if (doc.querySelector('parsererror') || root.localName !== 'urlset' ||
        root.namespaceURI !== 'http://www.sitemaps.org/schemas/sitemap/0.9') throw Error('Invalid XML sitemap')
    return [...root.querySelectorAll('url > loc')].map(loc => loc.textContent.trim())
  }, xml)
  for (const path of ['/', '/docs', '/blog', '/benchmarks', '/benchmarks/expanded']) assert.ok(pages.has(path), path)
  assert.deepEqual(entries.sort(), [...pages.keys()].map(path => publicOrigin + path).sort())
  // Hosts may append rules for unrelated agents. Check the site's search crawler groups.
  for (const group of robots.split(/(?=^user-agent:)/im)) {
    if (!/^user-agent:\s*(\*|googlebot|bingbot)\s*$/im.test(group)) continue
    for (const [, prefix] of group.matchAll(/^disallow:[ \t]*(\/[^\s#]*)/gim)) {
      for (const path of pages.keys()) assert.ok(!path.startsWith(prefix), 'Blocked by robots.txt ' + path)
    }
  }
})

async function checkArchive(url, section) {
  const checksum = await page.locator(section + ' a[download][href$=".sha256"]').evaluate(link => link.href)
  assert.equal(checksum, url.href + '.sha256')
  async function bytes(path) {
    if (!deployed) return readFile(new URL('.' + path, web))
    const response = await fetch(origin + path, { redirect: 'manual', signal: AbortSignal.timeout(30000) })
    assert.equal(response.status, 200, path)
    return Buffer.from(await response.arrayBuffer())
  }
  const archive = await bytes(url.pathname)
  const digest = createHash('sha256').update(archive).digest('hex')
  const manifest = (await bytes(url.pathname + '.sha256')).toString().trim().split(/\s+/)
  assert.deepEqual(manifest, [digest, url.pathname.split('/').pop()])
  return archive.length
}

test('both Mac download buttons serve the advertised ZIP and its matching checksum', async () => {
  await page.goto(origin + '/')
  const buttons = await page.locator('a[data-zip][download]').evaluateAll(links => links.map(link => link.href))
  assert.equal(buttons.length, 2)
  assert.equal(buttons[0], buttons[1])
  const url = new URL(buttons[0])
  assert.equal(url.origin, origin)
  assert.match(url.pathname, /^\/downloads\/Hive-\d+\.\d+\.\d+(-preview)?-macOS-arm64\.zip$/)
  if (url.pathname.includes('-preview-')) {
    assert.match(await page.locator('#mac').innerText(), /preview/i)
    assert.match(await page.locator('#mac').innerText(), /unnotarized|hasn[’']t been notarized/i)
  }
  const length = await checkArchive(url, '#mac')
  assert.equal(await page.locator('#zipSize').innerText(), (length / 1e6).toFixed(2) + ' MB')
})

test('Windows test download has its own checksum and visible prerequisites and signing status', async () => {
  await page.goto(origin + '/')
  const section = page.locator('#windows')
  const copy = await section.innerText()
  for (const item of ['Windows 11 x64', '.NET Framework 4.8', 'WebView2', 'unsigned', 'HiveStudio.exe']) {
    assert.ok(copy.includes(item), 'Missing Windows information: ' + item)
  }
  const zip = new URL(await section.locator('a[href$=".zip"][download]').evaluate(link => link.href))
  assert.equal(zip.href, origin + '/downloads/Hive-Windows-x64-preview.zip')
  const version = (await readFile(new URL('../Windows/VERSION',web),'utf8')).trim()
  assert.ok(copy.includes('Test preview ' + version), 'Outdated Windows preview version')
  await checkArchive(zip, '#windows')
})

test('the static Open editor link reaches a noindex editor with a JavaScript fallback', async () => {
  await page.goto(origin + '/')
  const link = page.locator('.hero a.primary[href="/studio"]')
  assert.equal((await link.innerText()).trim(), 'Open editor')
  await link.click()
  await page.waitForURL(origin + '/studio')
  assert.equal(await page.locator('meta[name="robots"]').getAttribute('content'), 'noindex')
  assert.equal(await page.locator('noscript').count(), 1)
  assert.ok(await page.locator('noscript a[href="/"]').isVisible())
  assert.equal(await page.locator('script[type="module"][src="/studio/main.js"]').count(), 1)
  assert.equal(await page.locator('link[rel="stylesheet"][href="/studio/styles.css"]').count(), 1)
})

test('a missing page stays out of search', async () => {
  assert.ok(files.has('/404.html'), 'Missing 404.html')
  const response = await page.goto(origin + notFound)
  assert.equal(response.status(), 404)
  assert.match(await page.evaluate(() => document.querySelector('meta[name="robots"]')?.content ?? ''), /\bnoindex\b/i)
})

function readPage() {
  const all = selector => [...document.querySelectorAll(selector)]
  function one(selector) {
    const list = all(selector)
    if (list.length !== 1) throw Error('Expected one ' + selector + ', found ' + list.length)
    return list[0]
  }
  const meta = {}
  for (const key of ['description', 'og:title', 'og:description', 'og:url', 'og:type', 'og:site_name',
    'og:image', 'og:image:alt', 'twitter:card', 'twitter:title', 'twitter:description', 'twitter:image']) {
    meta[key] = one('head meta[' + (key.startsWith('og:') ? 'property' : 'name') + '="' + key + '"]').content.trim()
    if (!meta[key]) throw Error('Empty ' + key)
  }
  const blocks = all('script[type="application/ld+json"]').flatMap(tag => JSON.parse(tag.textContent))
  if (!blocks.length || !blocks.every(b => /^https?:\/\/schema\.org\/?$/.test(b['@context']))) {
    throw Error('Expected schema.org JSON-LD')
  }
  return {
    title: one('title').textContent.trim(), meta,
    canonical: one('head link[rel="canonical"]').getAttribute('href'),
    robots: all('meta[name="robots"],meta[name="googlebot"]').map(tag => tag.content).join(' '),
    lang: document.documentElement.lang,
    heading: one('h1').innerText.trim(),
    copy: one('main').innerText.trim(),
    schema: blocks.flatMap(block => block['@graph'] ?? block),
    ids: all('[id]').map(el => el.id),
    links: all('a[href]:not([rel~="nofollow"])').map(el => el.href),
    missingAlt: all('img:not([alt])').map(el => el.src),
    assets: all('script[src], img[src], video[src], video[poster], link[rel="icon"], link[rel="stylesheet"], link[rel$="preload"]')
      .flatMap(el => el.poster ? [el.src, el.poster] : [el.src || el.href]),
    dimensions: ['width', 'height'].map(key => document.querySelector('meta[property="og:image:' + key + '"]')?.content)
  }
}

function checkSchema(path, { schema, canonical, heading, links, copy }) {
  const typed = type => schema.find(node => [node['@type']].flat().includes(type))
  if (path === '/') {
    assert.ok(typed('WebSite')?.name, 'WebSite missing')
    const app = typed('SoftwareApplication')
    assert.ok(app?.name && app.operatingSystem, 'SoftwareApplication missing name or operating system')
    const zip = new URL(app.downloadUrl)
    assert.equal(zip.origin, publicOrigin)
    assert.ok(links.includes(origin + zip.pathname), 'SoftwareApplication should link to the visible download')
    assert.ok(app.softwareVersion && copy.includes(app.softwareVersion) && zip.pathname.includes(app.softwareVersion),
      'The visible version, structured data and downloadable ZIP should agree')
    assert.equal(typed('WebApplication')?.url, publicOrigin + '/studio')
    assert.ok(links.includes(origin + '/studio'))
    const windows = schema.find(item => item.operatingSystem === 'Windows 11')
    assert.equal(windows?.downloadUrl, publicOrigin + '/downloads/Hive-Windows-x64-preview.zip')
    assert.ok(links.includes(origin + new URL(windows.downloadUrl).pathname))
  } else {
    const crumbs = typed('BreadcrumbList')?.itemListElement
    assert.ok(crumbs?.length >= 2, 'Expected a breadcrumb trail')
    for (const [index, crumb] of crumbs.entries()) {
      assert.equal(crumb.position, index + 1)
      assert.ok(crumb.name)
      if (index === crumbs.length - 1 && !crumb.item) continue
      const url = new URL(crumb.item?.['@id'] ?? crumb.item)
      assert.equal(url.origin, publicOrigin)
      assert.ok(pages.has(url.pathname), url.href)
      if (index === crumbs.length - 1) assert.equal(url.href, canonical)
    }
    if (path.startsWith('/blog/')) assert.equal(typed('BlogPosting')?.headline, heading)
    if (path.startsWith('/docs/')) assert.equal(typed('TechArticle')?.headline, heading)
    if (path.startsWith('/benchmarks')) {
      const dataset = typed('Dataset')
      assert.equal(dataset?.name, heading.replace(/\s+/g, ' '))
      assert.equal(dataset.url, canonical)
      assert.equal(dataset.distribution.length, path === '/benchmarks' ? 5 : 3)
      for (const { contentUrl, encodingFormat } of dataset.distribution) {
        const url = new URL(contentUrl)
        assert.equal(url.origin, publicOrigin)
        assert.ok(links.includes(origin + url.pathname), 'Missing visible data link ' + url.pathname)
        assert.equal(encodingFormat, url.pathname.endsWith('.csv') ? 'text/csv' : 'application/json')
      }
    }
  }
  assert.ok(schema.some(node => node.url === canonical || node['@id']?.split('#')[0] === canonical),
    'Structured data should identify ' + canonical)
}

async function checkImages({ meta, dimensions }, sizes) {
  for (const image of new Set([meta['og:image'], meta['twitter:image']])) {
    const url = new URL(image)
    assert.equal(url.origin, publicOrigin)
    if (!sizes.has(image)) {
      const size = await page.evaluate(async src => {
        const img = new Image()
        img.src = src
        await img.decode()
        return [img.naturalWidth, img.naturalHeight]
      }, origin + url.pathname)
      sizes.set(image, size)
    }
    if (image === meta['og:image'] && dimensions.some(Boolean)) {
      assert.deepEqual(dimensions.map(Number), sizes.get(image), 'Incorrect Open Graph image size')
    }
  }
}

test('canonical URLs, social previews, structured data and crawlable links work without JavaScript', async t => {
  const crawled = new Map(), titles = new Set(), descriptions = new Set()
  const sizes = new Map()
  for (const path of pages.keys()) {
    await t.test(path, async () => {
      const response = await page.goto(origin + path)
      assert.equal(response.status(), 200)
      assert.equal(page.url(), origin + path, 'Canonical page redirected')
      assert.doesNotMatch(response.headers()['x-robots-tag'] ?? '', blocked)
      const info = await page.evaluate(readPage)
      crawled.set(path, info)
      const { title, meta, canonical } = info
      assert.equal(canonical, publicOrigin + path)
      assert.equal(meta['og:url'], canonical)
      assert.doesNotMatch(info.robots, blocked)
      assert.ok(title && !titles.has(title), 'Empty or duplicate title')
      titles.add(title)
      assert.ok(!descriptions.has(meta.description), 'Duplicate description')
      descriptions.add(meta.description)
      assert.ok(info.lang && info.heading && info.copy.length > info.heading.length, 'Missing page text')
      if (path === '/') assert.ok(info.links.some(link => link.endsWith('.hivepack')), 'Missing static example links')
      assert.deepEqual(info.missingAlt, [], 'Missing image alt attribute')
      assert.equal(meta['twitter:card'], 'summary_large_image')
      checkSchema(path, info)
      await checkImages(info, sizes)
    })
  }
  if (crawled.size === pages.size) await checkLinks(crawled)
})

async function checkLinks(crawled) {
  const reached = new Set(['/']), assets = new Set()
  // Follow anchors from the homepage. A URL present only in the sitemap is an orphan.
  for (const path of reached) {
    const { links, assets: resources } = crawled.get(path)
    for (const href of [...links, ...resources]) {
      const url = new URL(href)
      if (url.origin !== origin && url.origin !== publicOrigin) continue
      const target = url.pathname
      if (pages.has(target)) {
        reached.add(target)
        if (url.hash) assert.ok(crawled.get(target).ids.includes(decodeURIComponent(url.hash.slice(1))),
          'Broken fragment from ' + path + ' to ' + href)
      } else {
        assert.ok(routes.has(target) || files.has(target) && !target.endsWith('.html'),
          'Broken or noncanonical link from ' + path + ' to ' + href)
        assets.add(target)
      }
    }
  }
  assert.deepEqual(reached, new Set(pages.keys()))
  if (deployed) {
    for (const target of assets) {
      const response = await fetch(origin + target, { method: 'HEAD', redirect: 'manual', signal: AbortSignal.timeout(15000) })
      assert.equal(response.status, 200, target)
    }
  }
}

test('permanent aliases resolve in a single hop without dropping the query', async () => {
  const aliases = new Map([['/index', '/'], ['/index.html', '/']])
  for (const path of routes.keys()) {
    if (path === '/') continue
    aliases.set(path + '.html', path)
    aliases.set(path + '/', path)
  }
  const rules = await readFile(new URL('_redirects', web), 'utf8')
  for (const [alias, path] of aliases) {
    assert.ok(rules.split('\n').includes(alias + ' ' + path + ' 301'), alias)
    if (!deployed) continue
    const response = await fetch(origin + alias + '?ref=alias', {
      method: 'HEAD', redirect: 'manual', signal: AbortSignal.timeout(15000),
    })
    assert.equal(response.status, 301, alias)
    assert.equal(new URL(response.headers.get('location'), origin).href, origin + path + '?ref=alias', alias)
  }
})

test('optimized previews are smaller and match the original pixels', async () => {
  await page.goto(origin + '/')
  const previews = [...files].filter(name => name.startsWith('/assets/') && name.endsWith('.webp'))
  assert.ok(previews.length > 0)
  for (const file of previews) {
    const png = file.replace(/\.webp$/, '.png')
    const sizes = await Promise.all([file, png].map(name => readFile(new URL('.' + name, web)).then(data => data.length)))
    assert.ok(sizes[0] < sizes[1], file)
    const equal = await page.evaluate(async urls => {
      async function pixels(url) {
        const img = new Image()
        img.src = url
        await img.decode()
        const canvas = document.createElement('canvas')
        canvas.width = img.naturalWidth
        canvas.height = img.naturalHeight
        const ctx = canvas.getContext('2d')
        ctx.drawImage(img, 0, 0)
        return ctx.getImageData(0, 0, canvas.width, canvas.height)
      }
      const [a, b] = await Promise.all(urls.map(pixels))
      if (a.width !== b.width || a.height !== b.height) return false
      for (let i = 0; i < a.data.length; i++) {
        if (a.data[i] !== b.data[i]) return false
      }
      return true
    }, [origin + file, origin + png])
    assert.equal(equal, true, file)
  }
})
