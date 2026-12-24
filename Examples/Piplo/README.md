# Piplo

A language-learning home screen and scrolling tour built with React, TypeScript and six interactive Hive artboards. Start a café lesson, tap Pip the red panda or the coffee cup, and follow the clip changes in **Hive live**.

![Piplo’s Spanish learning path with Pip outside the café](Piplo.png)

## Run locally

Use Node 24. From this directory, run

```sh
npm ci
npm run dev
```

Open [the home screen](http://127.0.0.1:5211/) or [the live inspector](http://127.0.0.1:5211/?live). On desktop the inspector appears next to the animated characters. On smaller screens, open **Profile → Hive live**. To use the page offline, run `npm run offline` and open `dist/Piplo.html` in the Hive repository root. This single file embeds the font, illustrations and JavaScript.

Open [the tour](http://127.0.0.1:5211/?tour) or choose **Explore Piplo’s animated tour** below the learning path. Scroll through ten scenes, tap a character, preview a language or flip through the phrasebook. The preview leaves the saved course selection alone. **Start learning** returns to the dashboard. The tour’s extra code and artwork load on demand in the hosted build.

![Piplo tour showing Pip waving above a globe](Tour.png)

Open the [guidebook](http://127.0.0.1:5211/?tour#guidebook) and turn a page to send letters flying. Try [the treasure chest](http://127.0.0.1:5211/?tour#treasure) for a hinged lid, spinning coins and a cascade of jewels. The tour does not award gems.

![The treasure chest releases a shower of gems](Vault.png)

The demo starts on lesson three of a five-phrase Spanish unit. The flag switches courses. French and Italian start at lesson one. Use **Guidebook** to look up each phrase. After lesson three, tap the chest to collect gems. Practice a completed lesson to restore a heart.

Progress, rewards, display name and motion settings use local browser storage. The sample streak and classmates illustrate the interface. There is no account, server sync, calendar rollover or daily reset. The offline file and the development server have separate storage. **Settings → Reset demo progress** restores sample progress and preserves the motion and rate settings.

## Edit the animations

Open [Pip](art/Pip.hivepack), [Cafe](art/Cafe.hivepack), [Travel](art/Travel.hivepack), [Trophy](art/Trophy.hivepack), [Library](art/Library.hivepack) or [Vault](art/Vault.hivepack) in Hive. Keep the inputs and artboard proportions used by the application.

| Board | Input | Response |
| --- | --- | --- |
| Pip | `Hover` boolean | Switch between Hello and Listen |
| Pip | `Jump` trigger | Play Hop, then return to the appropriate pose |
| Cafe, Travel, Trophy | `Tap` trigger | Play Bounce, then return to Idle |
| Library | `Tap` trigger | Flight spreads the bird’s wings, sends the letters out and lands it on the book |
| Vault | `Tap` trigger | Treasure opens the lid, throws the gems upward and settles back to Idle |

The two new artboards each have a four-second idle loop and a 2.6-second action authored at 120 fps. Tapping during an action restarts it. On the dashboard the guidebook sends the bird flying on open. Collecting a reward triggers the gem shower. Further replays leave the balance alone.

| Board | Editable HivePack | Exported JS before bundling | Hosted JS chunk, gzip |
| --- | ---: | ---: | ---: |
| Library | 10,318 B | 102,169 B | 11.7 kB |
| Vault | 12,095 B | 149,119 B | 13.7 kB |

The hosted production build loads these two modules separately near the viewport or on dialog open. Vite’s gzip estimates exclude the shared runtime, app and font. The single-file offline build embeds both.

On macOS, run `npm run export:hive` after saving. The [export script](../../Scripts/export-piplo.sh) loads the editable files, validates them and regenerates [the shared runtime, asset modules and byte counts](src/hive/). Existing artwork is preserved. Keep `runtime.js` beside all six asset modules.

[useCharacter.ts](src/useCharacter.ts) prepares each player when its stage approaches within 360 pixels of the viewport. The clock runs only while the stage is visible and motion is enabled. Returning to a scene resumes the previous pose. Hidden tabs pause, and the system’s reduced-motion preference applies until the learner explicitly changes the setting. Opening a lesson, guidebook or reward dialog pauses the players behind it. Select a 60 or 120 Hz interaction limit in **Hive live**, **Settings** or the tour header. Actors target 30 updates per second at rest and up to the selected rate in other states and transitions. The default is 120. Compatible artwork uses Canvas with automatic SVG fallback per clip.

**Hive live** shows the active renderer, clip and uncompressed file sizes. It samples browser animation callbacks for one second at a time. Hz measures callback frequency and the 95th percentile is the gap in milliseconds at or below which 95% of callbacks arrived. The **Upd/s** column measures player advances in that same interval. The callback clock runs while the inspector is open, including during a pause. It cannot establish rendered frame rate, GPU cost or a speed advantage over another runtime.

## Check the demo

- `npm test` checks lesson progression, rewards, answer options and stored profiles.
- `npm run test:browser` builds both formats and tests desktop, phone-sized and offline behavior in installed Google Chrome. Checks include Canvas pixels, SVG clocks, offscreen work and simulated 60–240 Hz callbacks.
- `npm run bench:refresh -- --headed` measures actual browser callbacks and player updates in a visible Chrome window. See [results and limitations](../../Docs/RefreshRates.md).
- `npm run build` writes the hosted version to this directory’s `dist/`. Run `npm run start` to preview that build on port 5210. Development runs separately on port 5211.

## Repeat the scroll comparison

[Interactive results](../../Docs/PiploScroll.html) · [Recorded trials](../../Docs/PiploScroll.json)

These recorded results are from the earlier four-artboard build at `12a96a7`, before the new guidebook, chest and higher interaction cap. The test scrolls without firing actions. Run it again for the current build.

On an Apple M4 at 1440 × 900, the optimized tour used a median 243 CPU ms/s across three scrolls. The same tour with all SVGs running used 582 CPU ms/s. The signed-out public Duolingo page used 472 CPU ms/s. The public page has different content and scripts, so the comparison cannot isolate its animation runtime.

Run `npm run bench:scroll` with Chrome installed and internet access. The benchmark opens [Duolingo’s public homepage](https://www.duolingo.com/) in a temporary signed-out browser. It also serves two local production builds of the tour. The control eagerly mounts every actor in SVG at display cadence. Both builds share the same Hive modules. This comparison tests the combined effect of scheduling, visibility and renderer choices.

Each page travels from the hero to the footer through 12 equally spaced stops. The order rotates over three rounds. A separate pass samples visible activity and offscreen player paints. Raw measurements and an interactive HTML report appear in `.build/piplo-scroll/full/` under the repository root. Use `npm run bench:scroll -- --smoke` for a shorter single round. A rerun may encounter a different public homepage.
