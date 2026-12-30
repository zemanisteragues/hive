# Exporting motion from Hive Studio

Keep a saved `.hive` copy with your layers and keyframes. Use media files for sharing and playback. Studio renders the active artboard and timeline locally, beginning at frame zero. It captures the scene when export begins, so later edits belong to the next export.

## Choose a format

| Format | Best for | Timing and color |
| --- | --- | --- |
| MP4 | Video players and presentations | H.264 video with optional AAC audio. Both canvas dimensions must be even numbers. |
| WebM | Browser playback | VP8 video with optional Opus audio. Both canvas dimensions must be even numbers. |
| GIF | Short, silent animations | Up to 256 colors per frame. A local palette adapts to each frame. A minimum 20 ms frame delay limits playback to 50 frames per second. |
| SVG | Scalable motion | Supports browser animation. Test the resulting SVG in your intended viewer. |
| PNG | A single still at the playhead | Useful for thumbnails or inspecting individual poses. |

Video and GIF use a white matte behind transparent artwork. GIF time is stored in hundredths of a second. Studio rounds cumulative frame boundaries to limit timing error. For a 30 fps animation, alternating 30 and 40 ms GIF frame delays are expected.

For a two-second loop at 30 fps, set the timeline duration to 60. Video includes frames 0 through 59. The end pose at frame 60 is the boundary of the next iteration. Ping-pong adds the return journey from frame 60 through frame 1. This produces 120 frames or four seconds. Play-once GIFs omit the repeat instruction. MP4 and WebM contain a single traversal, and the player controls repeating.

## Sound and timing

Choose **Export → Video, audio & GIF**. Select a local audio file you have permission to use, up to 32 MiB and ten minutes long. Set the start in the recording using the waveform and the trim slider. Set the volume, then choose **Done** and press Play. Open the same dialog again to export or remove the audio.

The selected file, start and volume are associated with this timeline during the current session. These settings are not written to the project, autosave or recovery files. Keep the original audio and note the settings before switching projects or closing the app.

Audio starts at the beginning of the export and plays forward, including during a ping-pong return. Studio mixes to 48 kHz stereo, cuts sound at the timeline end and fills any gap after a shorter recording with silence. The source file is unchanged. A stereo WAV is a good fallback when the current browser cannot decode a compressed file. Keep the original audio with your project files.

Studio checks codec support on the actual browser and operating system. An available H.264 encoder does not guarantee an AAC encoder. If MP4 works silently but fails with sound, try WebM with sound on the same device. Windows uses the WebView2 runtime installed on the PC. If a target browser cannot play your result, try the other video format.

## Troubleshooting

- **Odd dimensions.** Change a 961 × 601 artboard to 960 × 600 or use a format that supports odd dimensions.
- **Export too large.** GIF and video share ceilings of 18,000 source frames, five minutes and three billion rendered pixels across the full traversal. The encoder also limits encoded data to 192 MiB and input audio to 32 MiB. A device may run out of memory earlier. Reduce artboard dimensions or duration, or export shorter sections separately.
- **Missing frames.** Studio checks video sample counts and timestamps. If the encoder drops or reorders samples, retry at a lower frame rate or resolution and check other programs using the GPU.
- **Playback speed.** A slow export can still produce a correctly timed movie. Studio renders source frames directly and supplies explicit timestamps. Verify the saved movie in a player before publishing.

## Developer checks

Run `npm ci --prefix Examples/Piplo` from the repository root. Follow the [Studio setup guide](Studio.md) to install the browser engines. Install `ffprobe` and `ffmpeg` on the command path for independent file inspection. Without these tools, the tests still check container signatures, progress, cancellation and unsupported formats.

```sh
node --test Scripts/check-studio-media.mjs
HIVE_BROWSER=webkit node --test Scripts/check-studio-media.mjs
HIVE_BROWSER=firefox node --test Scripts/check-studio-media.mjs
```

The tests report unavailable codec combinations as skipped. With FFmpeg, they count decoded frames, verify the duration, inspect pixels at the start and end of a moving rectangle and check an audio timing pulse. The pulse is a synthetic test fixture. No user project or recording is required.
