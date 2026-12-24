# Midnight Sprint

Nia sprints past a haunted house, looks back at Moss and vaults a pumpkin. Moss catches his boot on the pumpkin, lands face-first and shakes off the stars as Nia escapes.

[![Play Midnight Sprint](Chase.png)](Chase.mp4)

Open [Chase.hivepack](Chase.hivepack) in Hive or choose **File → Open Midnight Sprint example**. Press Space to play. The 960 × 540 scene loops every 6.4 seconds at 30 fps, cutting back to the start after Moss blinks.

## Explore the timeline

| Frame | What to look for |
| --- | --- |
| 47 | Expand **Nia · runner** and **Moss · zombie** to compare the arm swings and leg poses. Nia glances over her shoulder. |
| 88 | Nia reaches the top of her jump. The shadow under her shrinks. |
| 108 | Moss catches his boot on the pumpkin. The camera begins to slow down. |
| 125 | Moss hits the road. Open **Impact and stars** to adjust the dust and sparks. |
| 166 | Moss lifts his head as the stars circle. Nia has left the frame. |

All 283 layers, including groups, are editable. The artwork uses vector paths and shapes with 174 tracks and 4,350 keys. The scene has one timeline, **The chase**, and no state machine inputs.

## Use the animation

| File | Size | Use |
| --- | ---: | --- |
| [Chase.hivepack](Chase.hivepack) | 67,264 bytes | Edit in Hive or load with the [SwiftUI player](../../Docs/iOS.md). |
| [Chase.js](Chase.js) | 294,595 bytes | Import the browser module with its built-in player. The gzip-compressed module is 46,078 bytes. |
| [Chase.html](Chase.html) | 294,476 bytes | Open directly in a browser for standalone playback. |
| [Chase.riv](Chase.riv) | 175,065 bytes | Play the timeline with a Rive runtime. Verified in Rive Web Canvas 2.61.0. |

Use [the web starter](../Web/README.md) for playback controls and frame scrubbing, or share the [MP4](Chase.mp4) or [animated GIF](Chase.gif). Run `Scripts/export-chase.sh` from the repository root on macOS to regenerate the previews and web bundle. It uses Swift, FFmpeg and Python 3.
