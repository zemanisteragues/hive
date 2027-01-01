// node Scripts/build-site.mjs [--check]
// Generate static reading pages, the search index and discovery files. Keep the
// homepage's hand-authored body and its measured example sections independent.
import assert from 'node:assert/strict'
import { existsSync, mkdirSync, readdirSync, readFileSync, writeFileSync } from 'node:fs'
import { pages, imageDescriptions } from './site/pages.mjs'

const checking = process.argv[2] === '--check'
assert.equal(process.argv.length, checking ? 3 : 2, 'Usage: node Scripts/build-site.mjs [--check]')
const origin = 'https://hive.vimanyusharma.com'
const site = new URL('../web/', import.meta.url)
const template = path => readFileSync(new URL('./site/' + path + '.html', import.meta.url), 'utf8').trimEnd()
const escape = text => text.replaceAll('&', '&amp;').replaceAll('"', '&quot;').replaceAll('<', '&lt;')
const paths = Object.keys(pages)
const sections = { docs: 'Guides', blog: 'Blog', benchmarks: 'Benchmarks' }
const datasets = {
  '/benchmarks': ['crowd-updates.json', 'crowd-updates-firefox.json', 'crowd-updates-webkit.json',
    'crowd-updates-matched.json', 'patrol-adaptive.json', 'update-crowd.json', 'update-crowd-matched.json',
    'update-patrol.json', 'update-player-workloads.json', 'update-studio-playback.json', 'update-repeat.json',
    'update-rive-patrol.json', 'update-rive-grid.json', 'update-rive-stagger.json'],
  '/benchmarks/expanded': ['results.json', 'measurements.csv', 'browser-trials.csv'],
}
// The overview gained a later study. The interactive comparison is unchanged.
const revised = { '/benchmarks': '2027-01-01' }
const index = {}
const home = readFileSync(new URL('index.html', site), 'utf8')
const download = home.match(/data-zip href="\/(downloads\/Hive-(\d+\.\d+\.\d+)(?:-preview)?-macOS-arm64\.zip)"/)
assert.ok(download && existsSync(new URL(download[1], site)), 'Missing current Mac download')
const windows = home.match(/href="\/(downloads\/Hive-Windows-x64-preview\.zip)" download/)
const studioVersion = readFileSync(new URL('../Windows/VERSION', import.meta.url), 'utf8').trim()
assert.match(studioVersion, /^\d+\.\d+\.\d+$/)
assert.ok(home.includes('Version ' + studioVersion + ' · Windows 11 x64') && home.includes('>Windows ' + studioVersion + '</a>'),
  'Update the Windows version shown on the homepage')
assert.ok(windows, 'Missing Windows preview link')
if (checking) {
  for (const file of [download[1], windows[1]]) {
    assert.ok(existsSync(new URL(file, site)) && existsSync(new URL(file + '.sha256', site)),
      'Missing desktop ZIP or checksum for ' + file)
  }
}

function output(path, content) {
  const file = new URL(path, site)
  if (existsSync(file) && readFileSync(file, 'utf8') === content) return
  if (checking) throw Error('Out of date: web/' + path + '. Run node Scripts/build-site.mjs')
  mkdirSync(new URL('.', file), { recursive: true })
  writeFileSync(file, content)
}

// Windows embeds Studio/ unchanged. The website serves the same modules
// beneath /studio, sharing the homepage's fonts and icon.
function buildStudio() {
  const source = new URL('../Studio/', import.meta.url)
  const read = file => readFileSync(new URL(file, source), 'utf8')
  const modules = readdirSync(source).filter(file => file.endsWith('.js')).sort()
  assert.ok(modules.includes('main.js'), 'Missing Studio entry point')
  const html = read('index.html')
    .replaceAll('"./assets/hive.svg"', '"/hive.svg"')
    .replace('href="./styles.css"', 'href="/studio/styles.css"')
    .replace('src="./main.js"', 'src="/studio/main.js"')
    .replace('</noscript>', ' <a href="/">Back to Hive</a></noscript>')
  assert.match(html, /<meta name="robots" content="noindex">/)
  output('studio.html', html)
  for (const file of modules) output('studio/' + file, read(file))
  output('studio/styles.css', read('styles.css').replaceAll('./assets/', '/assets/') + `
@media (scripting: none) {
  body > :not(noscript) { display: none }
  noscript { padding: 1rem }
  noscript a { color: var(--accent) }
}
`)
  const built = readdirSync(new URL('studio/', site)).filter(file => file.endsWith('.js')).sort()
  assert.deepEqual(built, modules, 'Remove stale generated JavaScript from web/studio/')
}

function schema(path, headline, image) {
  const { title, description } = pages[path]
  const url = origin + path
  const [, section, slug] = path.split('/')
  const website = { '@type': 'WebSite', '@id': origin + '/#website', name: 'Hive', url: origin + '/', inLanguage: 'en' }
  const page = {
    '@type': path === '/' || slug || datasets[path] ? 'WebPage' : 'CollectionPage',
    '@id': url + '#webpage', url, name: title, description, image, inLanguage: 'en',
    isPartOf: { '@id': website['@id'] },
  }
  const graph = [website, page]
  if (path === '/') {
    const app = {
      '@type': 'SoftwareApplication', '@id': url + '#app', name: 'Hive', url, description,
      applicationCategory: 'DesignApplication', operatingSystem: 'macOS 14 or later',
      processorRequirements: 'Apple silicon', softwareVersion: download[2],
      downloadUrl: origin + '/' + download[1], screenshot: image,
      featureList: ['Vector drawing', 'Keyframe animation', 'Interactive state machines', 'JavaScript export'],
    }
    const editor = {
      '@type': 'WebApplication', '@id': url + '#studio', name: 'Hive Studio', url: origin + '/studio',
      applicationCategory: 'DesignApplication', browserRequirements: 'Requires JavaScript', softwareVersion: studioVersion,
      featureList: ['Vector drawing', 'Keyframe animation', 'Multiple timelines', 'Interactive states',
        'Animated SVG export', 'PNG export', 'GIF export', 'MP4 and WebM export with supported codecs'],
    }
    const desktop = {
      '@type': 'SoftwareApplication', '@id': url + '#windows', name: 'Hive Studio for Windows',
      url: url + '#windows', applicationCategory: 'DesignApplication', operatingSystem: 'Windows 11',
      processorRequirements: 'x64', softwareRequirements: '.NET Framework 4.8+ and WebView2 Evergreen',
      softwareVersion: studioVersion, downloadUrl: origin + '/' + windows[1], featureList: editor.featureList,
    }
    graph.push(app, editor, desktop)
    page.mainEntity = [app, editor, desktop].map(item => ({ '@id': item['@id'] }))
  } else {
    const crumbs = [['Hive', '/'], [sections[section], '/' + section]]
    if (slug) crumbs.push([headline, path])
    page.breadcrumb = { '@id': url + '#breadcrumbs' }
    graph.push({
      '@type': 'BreadcrumbList', ...page.breadcrumb,
      itemListElement: crumbs.map(([name, route], i) => ({
        '@type': 'ListItem', position: i + 1, name, item: origin + route,
      })),
    })
    if (datasets[path]) {
      page.mainEntity = { '@id': url + '#dataset' }
      graph.push({
        '@type': 'Dataset', ...page.mainEntity, name: headline, url, description, image,
        datePublished: '2026-12-30', ...(revised[path] && { dateModified: revised[path] }), creator: { '@type': 'Organization', name: 'Hive', url: origin + '/' },
        variableMeasured: ['Browser CPU time (ms/s)', 'Playback clock updates per second'],
        distribution: datasets[path].map(file => {
          const resource = 'benchmarks/data/' + file
          assert.ok(existsSync(new URL(resource, site)), 'Missing benchmark data ' + file)
          return { '@type': 'DataDownload', name: file, contentUrl: origin + '/' + resource,
            encodingFormat: file.endsWith('.csv') ? 'text/csv' : 'application/json' }
        }),
      })
    } else if (slug) {
      page.mainEntity = { '@id': url + '#article' }
      graph.push({
        '@type': section === 'blog' ? 'BlogPosting' : 'TechArticle', ...page.mainEntity,
        mainEntityOfPage: { '@id': page['@id'] }, url, headline, description, image, inLanguage: 'en',
      })
    } else {
      page.hasPart = paths.filter(p => p.startsWith(path + '/')).map(p => ({
        '@type': 'WebPage', name: pages[p].title, url: origin + p,
      }))
    }
  }
  return JSON.stringify({ '@context': 'https://schema.org', '@graph': graph }, null, 2)
    .replaceAll('<', '\\u003c').replaceAll('\n', '\n    ')
}

function metadata(path, headline) {
  const data = pages[path]
  const url = origin + path
  const image = '/assets/' + data.image + '.png'
  const png = readFileSync(new URL(image.slice(1), site))
  assert.ok(png.toString('ascii', 1, 4) === 'PNG' && imageDescriptions[data.image])
  const values = {
    title: data.title, description: data.description, image: origin + image, 'image:alt': imageDescriptions[data.image],
  }
  const openGraph = {
    type: path.split('/')[2] && !datasets[path] ? 'article' : 'website', url, site_name: 'Hive', locale: 'en_US', ...values,
    'image:width': png.readUInt32BE(16), 'image:height': png.readUInt32BE(20), 'image:type': 'image/png',
  }
  const tags = (attr, prefix, pairs) => Object.entries(pairs).map(([key, value]) =>
    `    <meta ${attr}="${prefix}:${key}" content="${escape(String(value))}" />`).join('\n')
  return `    <title>${escape(data.title)}</title>
    <meta name="description" content="${escape(data.description)}" />
    <meta name="robots" content="index, follow, max-image-preview:large, max-snippet:-1, max-video-preview:-1" />
    <meta name="theme-color" content="#101014" />
    <link rel="canonical" href="${url}" />
${tags('property', 'og', openGraph)}
${tags('name', 'twitter', { card: 'summary_large_image', ...values })}
    <script type="application/ld+json">
    ${schema(path, headline, origin + image)}
    </script>`
}

function render(path) {
  const [, section, slug] = path.split('/')
  assert.ok(sections[section])
  const body = template(slug ? section + '/' + slug : { docs: 'guides', blog: 'journal', benchmarks: 'benchmarks' }[section])
  const heading = body.match(/<h1>(.*?)<\/h1>/)?.[1].replace(/<[^>]+>/g, '')
  assert.ok(heading, 'Missing primary heading on ' + path)
  if (path === '/benchmarks/expanded') {
    return `<!doctype html>
<!-- Generated by Scripts/build-site.mjs from Scripts/site/. -->
<html lang="en">
  <head>
    <meta charset="utf-8" />
    <meta name="viewport" content="width=device-width,initial-scale=1" />
${metadata(path, heading)}
    <link rel="icon" type="image/svg+xml" href="/hive.svg" />
    <link rel="stylesheet" href="/benchmarks/expanded.css" />
    <script type="module" src="/benchmarks/expanded.js"></script>
  </head>
  <body>
${body}
  </body>
</html>
`
  }
  if (slug) {
    // Index the article only. Exclude next/previous links and visual markup.
    index[path] = body.split('<div class="follow">')[0].replace(/<a class="back".*?<\/a>/g, '')
      .replace(/<[^>]+>/g, ' ').replace(/\s+/g, ' ').trim().toLowerCase()
  }
  const content = section === 'docs'
    ? template('directory').replace(`data-entry href="${path}"`, `data-entry aria-current="page" href="${path}"`)
      + '\n      <div class="guides">\n' + body + '\n      </div>'
    : body
  const header = template('header').replace(`href="/${section}"`,
    `href="/${section}" aria-current="${slug ? 'location' : 'page'}"`)
  return `<!doctype html>
<!-- Generated by Scripts/build-site.mjs from Scripts/site/. -->
<html lang="en">
  <head>
    <meta charset="utf-8" />
    <meta name="viewport" content="width=device-width,initial-scale=1" />
${metadata(path, heading)}
    <link rel="icon" type="image/svg+xml" href="/hive.svg" />
    <link rel="preload" href="/assets/manrope-latin-wght-normal.woff2" as="font" type="font/woff2" crossorigin />
    <link rel="stylesheet" href="/style.css" />
    <link rel="stylesheet" href="/reading.css" />
${section === 'benchmarks'
    ? '    <link rel="stylesheet" href="/benchmarks.css" />\n    <script type="module" src="/benchmarks.js"></script>'
    : '    <script type="module" src="/reading.js"></script>'}
  </head>
  <body id="top" class="reading ${section}">
    <a class="skip" href="#${slug || 'main'}">Skip to content</a>
${header}
    <main class="frame" id="main">
${content}
    </main>
${template('footer')}
  </body>
</html>
`
}

const head = /^    <title>[\s\S]*?(?=^    <link rel="icon")/m
buildStudio()
assert.match(home, head)
output('index.html', home.replace(head, () => metadata('/') + '\n'))
for (const path of paths.filter(route => route !== '/')) output(path.slice(1) + '.html', render(path))
output('reading-index.js', '// Generated by Scripts/build-site.mjs\nexport default ' + JSON.stringify(index, null, 2) + '\n')
// Serve extensionless URLs and collapse old file links in one permanent hop.
const redirects = ['/index.html / 301', '/index / 301', '/studio.html /studio 301', '/studio/ /studio 301']
for (const path of paths.filter(route => route !== '/')) redirects.push(path + '.html ' + path + ' 301', path + '/ ' + path + ' 301')
output('_redirects', redirects.join('\n') + '\n')
output('robots.txt', `User-agent: *
Allow: /

Sitemap: ${origin}/sitemap.xml
`)
output('sitemap.xml', `<?xml version="1.0" encoding="UTF-8"?>
<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">
${paths.map(path => '  <url><loc>' + origin + path + '</loc></url>').join('\n')}
</urlset>
`)
console.log(`${checking ? 'Verified' : 'Generated'} ${paths.length} public pages and discovery files.`)
