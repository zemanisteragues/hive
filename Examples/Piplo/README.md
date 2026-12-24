# Piplo

A language-learning home screen built with React, TypeScript and two interactive Hive artboards. Start a café lesson, tap Pip the red panda or the coffee cup, and follow the clip changes in **Hive live**.

![Piplo’s Spanish learning path with Pip outside the café](Piplo.png)

## Run locally

Use Node 24. From this directory, run

```sh
npm ci
npm run dev
```

Open [the home screen](http://127.0.0.1:5211/) or [the live inspector](http://127.0.0.1:5211/?live). On desktop the inspector appears next to the animated characters. On smaller screens, open **Profile → Hive live**. To use the page offline, run `npm run offline` and open `dist/Piplo.html` in the Hive repository root. This single file embeds the font, illustrations and JavaScript.

The demo starts on lesson three of a five-phrase Spanish unit. The flag switches courses. French and Italian start at lesson one. Use **Guidebook** to look up each phrase. After lesson three, tap the chest to collect gems. Practice a completed lesson to restore a heart.

Progress, rewards, display name and motion settings use local browser storage. The sample streak and classmates illustrate the interface. There is no account, server sync, calendar rollover or daily reset. The offline file and the development server have separate storage. **Settings → Reset demo progress** restores this browser’s starting state.

## Edit the animations

Open [Pip](art/Pip.hivepack) or [Cafe](art/Cafe.hivepack) in Hive. Keep the inputs and artboard proportions used by the application.

| Board | Input | Response |
| --- | --- | --- |
| Pip | `Hover` boolean | Switch between Hello and Listen |
| Pip | `Jump` trigger | Play Hop, then return to the appropriate pose |
| Cafe | `Tap` trigger | Play Bounce, then return to Idle |

On macOS, run `npm run export:hive` after saving. The [export script](../../Scripts/export-piplo.sh) loads the editable files, validates and regenerates [the standalone JS players and byte counts](src/hive/). Existing artwork is preserved. [Animation.tsx](src/Animation.tsx) mounts each player once, forwards pointer and keyboard actions, honors the system motion preference, pauses hidden tabs and destroys the player on unmount.

**Hive live** reads each player’s current state. It also samples browser animation callbacks for one second at a time. Hz measures callback frequency and the 95th percentile is the gap in milliseconds at or below which 95% of callbacks arrived. The callback clock runs while the inspector is open, including during a pause. It cannot establish rendered frame rate, GPU cost or a speed advantage over another runtime. Asset sizes refer to the editable files and raw JS modules, each of which includes its own player.

## Check the demo

- `npm test` checks lesson progression, rewards, answer options and stored profiles.
- `npm run test:browser` builds both formats, then tests desktop and mobile behaviors, Hive SVG playback, pause and resume, interactions and the offline file in installed Google Chrome.
- `npm run build` writes the hosted version to this directory’s `dist/`. Run `npm run start` to preview that build on port 5210. Development runs separately on port 5211.
