# Hive website and search visibility

The public product site is the [web directory](../web/) on [hive.vimanyusharma.com](https://hive.vimanyusharma.com/). It is separate from the Piplo app and the examples server started by `./hive web`. Git contains the complete static site. The [Workers configuration](../wrangler.jsonc) serves it without a server-side rendering step.

## Where to edit

| Change | Source | Refresh |
| --- | --- | --- |
| Home copy, release links, signing status | [Homepage](../web/index.html) outside the generated metadata, gallery and comparison sections | Run both builders below |
| Browser editor | [Studio](../Studio/) | Run the site builder after changing the editor. The Windows app embeds these same sources. |
| Windows download | [Windows packaging](../Windows/README.md) and the [desktop preview section](../web/index.html) | Stage the verified Windows ZIP and adjacent checksum under `web/downloads/`. Check Windows and Mac downloads separately. |
| Sample descriptions and file sizes | [Home builder](../Scripts/build-home.mjs), [sample measurements](../web/samples/measurements.json) and [format sizes](../web/formats/sizes.json) | Run the home builder. It compares byte counts to the linked files. |
| URLs, titles, descriptions and share images | [Page catalog](../Scripts/site/pages.mjs) | Run the site builder |
| Individual guide or post | The matching HTML fragment under [docs](../Scripts/site/docs/) or [blog](../Scripts/site/blog/) | Run the site builder |
| Benchmark results | [Summary](../Scripts/site/benchmarks.html), [detailed report](../Scripts/site/benchmarks/expanded.html) and [raw measurements](../web/benchmarks/data/) | Keep the build, platform and timing method with each result. Update the Dataset distributions and dates in the site builder. Run the site and browser checks. |
| Guide list, blog cards or shared navigation | [Directory](../Scripts/site/directory.html), [overview](../Scripts/site/guides.html), [journal](../Scripts/site/journal.html), [header](../Scripts/site/header.html) or [footer](../Scripts/site/footer.html) | Run the site builder |
| Search and interactive demos | [Reading pages](../web/reading.js) or [homepage](../web/site.js) | Run the browser checks |

From the checkout, use Node 24 and Chrome. Regenerate the HTML, full-text index, static redirects, sitemap and crawler instructions together.

```sh
npm ci --prefix Examples/Piplo
node Scripts/build-home.mjs
node Scripts/build-site.mjs
node Scripts/build-home.mjs --check
node Scripts/build-site.mjs --check
node --test Scripts/check-seo.mjs Scripts/check-site.mjs
git diff --check
```

Commit changes to both source files and generated output. The two `--check` commands are read-only. Run `HIVE_EXTRA_BROWSERS=1 Scripts/ci-stage.sh browsers` for the broader suite, including Firefox and WebKit.

## Serve the editor

The homepage and shared navigation point to [Hive Studio](https://hive.vimanyusharma.com/studio). The editor is a JavaScript application with a `noindex` directive. Keep the link visible in the homepage HTML and keep the app out of the sitemap. Links to `/studio/` and `/studio.html` redirect to `/studio`.

Edit the [Studio source](../Studio/index.html), then run `node Scripts/build-site.mjs`. The builder writes `web/studio.html`, copies the editor modules to `web/studio/` and adjusts the stylesheet and icon paths to use the site's fonts and branding. Windows continues to use the original relative paths. Remove stale files in `web/studio/` if you rename or delete a module. Deploy the HTML, modules and styles together. Use the local Workers server below to check the production routes.

For an editor change, run `node --test Scripts/check-studio-model.mjs Scripts/check-studio-render.mjs Scripts/check-studio.mjs` and follow the [Windows checks](../Windows/README.md). From the homepage, test **Open editor**, add a shape, move to another frame, change its position and preview the motion. Save, reopen the `.hive` file and export SVG and PNG. The advanced sample projects on the homepage use Mac features outside Studio's supported subset.

## Check the benchmarks

The [benchmark overview](https://hive.vimanyusharma.com/benchmarks) has static tables and an optional live demo. The [interactive comparison](https://hive.vimanyusharma.com/benchmarks/expanded) loads its own results file. Its sentences are computed from that file. To record a new series, follow the README in the [script archive](../web/benchmarks/data/replication.zip), then update the date, versions and hardware in the [page source](../Scripts/site/benchmarks/expanded.html). Keep these experiments separate. The site tests recompute crowd medians from the downloads and compare them to the visible cells. See [the measurement commands](WebSpeed.md#compare-playback-and-cpu-locally) before recording a new release.

## Add a page

1. Add a permanent path such as `/docs/keyframes` to the catalog. Choose an accurate title, original description and representative image. Keep the public URLs free of query strings and fragments.
2. Add the matching fragment under `Scripts/site`. Use a single `article` with an ID matching the final path segment, one plain-text `h1`, then `h2` for sections. Keep the primary content and ordinary links in HTML. Give meaningful images alt text and include dimensions.
3. Link to the new path from the directory or journal with `data-entry`. The search box indexes the article body and the visible link. Update counts, related pages and previous/next navigation. Preserve existing links when replacing a page. If a URL must move, maintain a direct permanent redirect in the [site builder](../Scripts/build-site.mjs) and verify it resolves in one hop.
4. Regenerate and run the checks above. The catalog produces entries for every public page. [The 404 page](../web/404.html) is deliberately marked `noindex`. Keep application binaries and sample project files out of the sitemap. Leave assets crawlable so previews can render.
5. Inspect the rendered mobile and desktop layouts. Try a direct link with JavaScript disabled. With scripting enabled, old bookmarks such as `/blog#pip` should resolve to the permanent article and preserve the query string. Browsers handle fragments locally, so the reading script maps known entries.

The [canonical tags](https://developers.google.com/search/docs/crawling-indexing/consolidate-duplicate-urls), sitemap and [Cloudflare redirects](https://developers.cloudflare.com/workers/static-assets/redirects/) should point to the same pages. Open Graph and Twitter cards use the original PNGs. Keep metadata consistent with visible content. The app schema gets its version from the actual public download. An unpublished local build must never replace that value. Only add prices, bylines, dates or reviews when they can be verified on the page. Structured data alone cannot guarantee a rich result.

For a changed preview, retain the original PNG and regenerate its lossless WebP with the WebP command-line tools. For example, run `cwebp -metadata icc -exact -lossless -m 6 web/assets/Editor.png -o web/assets/Editor.webp`. The browser tests compare rendered pixels and require the optimized file to be smaller. An omitted color profile can change the result.

## Verify the host

Run the local Workers server from the checkout. Wrangler 4.177.0 was used to verify these routes. Leave the server running during the next command.

```sh
npx wrangler@4.177.0 dev --local --port 8741
```

In another terminal, run the hosted checks against the local server. This exercises actual HTTP statuses, content types, links and permanent redirects.

```sh
HIVE_SITE_URL=http://127.0.0.1:8741 node --test Scripts/check-seo.mjs Scripts/check-site.mjs
HIVE_STUDIO_URL=http://127.0.0.1:8741/studio node --test Scripts/check-studio.mjs
```

| Symptom | Check |
| --- | --- |
| Guide returns a directory listing or a missing page | Use the Workers routing configuration. A plain file server can treat `docs/` and `docs.html` differently. |
| The editor opens without controls or styles | Check for failed requests under `/studio/`. Regenerate from `Studio/` and verify that the host serves `/studio` as HTML, `/studio/main.js` as JavaScript and `/studio/styles.css` as CSS. |
| Page appears in the sitemap but the crawl fails | Follow an ordinary link from the homepage with scripts off. Add a link to the relevant directory and check the path’s case. |
| Old title or wrong social card | Check the catalog, run the builder and inspect the response HTML at the canonical URL. Check the PNG and its dimensions. External services may retain cached previews. |
| Search returns stale text | Rebuild the site and check that the new HTML and `reading-index.js` were deployed together. |
| Download version test fails | Check both download links, the visible version, ZIP, SHA-256 link and release status. Rebuild from the [verified release](Operations.md#prepare-a-release). |
| Unexpected 200 for a missing URL | Ensure the Worker uses `404-page` and the site includes `404.html`. A catch-all rewrite can hide broken links. |

After an authorized deployment, repeat the hosted tests against the public URL. Inspect the live homepage, a guide and a post with [Search Console](https://search.google.com/search-console/) and the [Rich Results Test](https://search.google.com/test/rich-results). Submit [sitemap.xml](https://hive.vimanyusharma.com/sitemap.xml) in the verified property and [Bing Webmaster Tools](https://www.bing.com/webmasters/). Review indexing, duplicate URLs, broken pages and real visitor performance after crawlers revisit. Never put account credentials in website files.
