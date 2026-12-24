# Piplo

A language-learning home screen and scrolling tour built with React, TypeScript and four interactive Hive artboards. Start a café lesson, tap Pip the red panda or the coffee cup, and follow the clip changes in **Hive live**.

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

The demo starts on lesson three of a five-phrase Spanish unit. The flag switches courses. French and Italian start at lesson one. Use **Guidebook** to look up each phrase. After lesson three, tap the chest to collect gems. Practice a completed lesson to restore a heart.

Progress, rewards, display name and motion settings use local browser storage. The sample streak and classmates illustrate the interface. There is no account, server sync, calendar rollover or daily reset. The offline file and the development server have separate storage. **Settings → Reset demo progress** restores this browser’s starting state.

## Edit the animations

Open [Pip](art/Pip.hivepack), [Cafe](art/Cafe.hivepack), [Travel](art/Travel.hivepack) or [Trophy](art/Trophy.hivepack) in Hive. Keep the inputs and artboard proportions used by the application.

| Board | Input | Response |
| --- | --- | --- |
| Pip | `Hover` boolean | Switch between Hello and Listen |
| Pip | `Jump` trigger | Play Hop, then return to the appropriate pose |
| Cafe, Travel, Trophy | `Tap` trigger | Play Bounce, then return to Idle |

On macOS, run `npm run export:hive` after saving. The [export script](../../Scripts/export-piplo.sh) loads the editable files, validates them and regenerates [the shared runtime, asset modules and byte counts](src/hive/). Existing artwork is preserved. Keep `runtime.js` beside all four asset modules.

[useCharacter.ts](src/useCharacter.ts) prepares each player when its stage approaches within 360 pixels of the viewport. The clock runs only while the stage is visible and motion is enabled. Returning to a scene resumes the previous pose. Hidden tabs pause, and the system’s reduced-motion preference applies until the learner explicitly changes the setting. The player targets 30 updates per second at rest and 60 in other states and transitions. Compatible artwork uses Canvas with automatic SVG fallback per clip.

**Hive live** shows the active renderer, clip and uncompressed file sizes. It samples browser animation callbacks for one second at a time. Hz measures callback frequency and the 95th percentile is the gap in milliseconds at or below which 95% of callbacks arrived. The callback clock runs while the inspector is open, including during a pause. It cannot establish rendered frame rate, GPU cost or a speed advantage over another runtime.

## Check the demo

- `npm test` checks lesson progression, rewards, answer options and stored profiles.
- `npm run test:browser` builds both formats and tests desktop, phone-sized and offline behavior in installed Google Chrome. Checks include Canvas pixels, SVG clocks, offscreen work and simulated 60–144 Hz displays.
- `npm run build` writes the hosted version to this directory’s `dist/`. Run `npm run start` to preview that build on port 5210. Development runs separately on port 5211.

## Repeat the scroll comparison

[Interactive results](../../Docs/PiploScroll.html) · [Recorded trials](../../Docs/PiploScroll.json)

On an Apple M4 at 1440 × 900, the optimized tour used a median 243 CPU ms/s across three scrolls. The same tour with all SVGs running used 582 CPU ms/s. The signed-out public Duolingo page used 472 CPU ms/s. The public page has different content and scripts, so the comparison cannot isolate its animation runtime.

Run `npm run bench:scroll` with Chrome installed and internet access. The benchmark opens [Duolingo’s public homepage](https://www.duolingo.com/) in a temporary signed-out browser. It also serves two local production builds of the tour. The control eagerly mounts every actor in SVG at display cadence. Both builds share the same Hive modules. This comparison tests the combined effect of scheduling, visibility and renderer choices.

Each page travels from the hero to the footer through 12 equally spaced stops. The order rotates over three rounds. A separate pass samples visible activity and offscreen player paints. Raw measurements and an interactive HTML report appear in `.build/piplo-scroll/full/` under the repository root. Use `npm run bench:scroll -- --smoke` for a shorter single round. A rerun may encounter a different public homepage.
