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

- **The animation plays silently.** Check the selected output device, system mixer, browser tab mute setting and Studio volume. Verify that the playhead is within the recording after trim. If the output clock stops, Studio continues the preview using the browser clock. Reconnect the device and try Pause and Play. Save a project copy before reloading the editor. Reloading clears the selected audio.
- **Play freezes with sound in an older preview.** Update to 1.0.1 or later. On 1.0.0 you can set the volume slider to zero for a silent preview. Turn the volume back up before exporting with audio.
- **Odd dimensions.** Change a 961 × 601 artboard to 960 × 600 or use a format that supports odd dimensions.
- **Export too large.** GIF and video share ceilings of 18,000 source frames, five minutes and three billion rendered pixels across the full traversal. The encoder also limits encoded data to 192 MiB and input audio to 32 MiB. A device may run out of memory earlier. Reduce artboard dimensions or duration, or export shorter sections separately.
- **Missing frames.** Studio checks video sample counts and timestamps. If the encoder drops or reorders samples, retry at a lower frame rate or resolution and check other programs using the GPU.
- **Playback speed.** A slow export can still produce a correctly timed movie. Studio renders source frames directly and supplies explicit timestamps. Verify the saved movie in a player before publishing.

## Test a physical audio device

Use a disposable project and a local test recording with distinct short pulses at known times. Keep the playback volume low. Record the Windows build, audio device, WebView2 or browser version, project FPS and whether the output uses Bluetooth, USB or built-in speakers.

1. Set up a 30 fps timeline with a visible key at each pulse. Start at frame 6, play through two loops and pause. Confirm the pose and audible pulse align as they pass each key.
2. Play again. Switch outputs or disconnect a removable audio device while keeping the editor visible. Confirm the frame field keeps advancing. Note any gap in the sound and whether the browser automatically selects another output.
3. Restore the output. Listen for the pulse corresponding to the current pose. Check for a backward jump, a repeated old pulse or two overlapping tracks. If the browser cannot resume sound, record that separately and try Pause and Play.
4. Repeat in play-once and ping-pong modes. Compare an exported video with the source pulses in a separate player. Audio follows the full traversal, including the return leg. For quantitative latency results capture the screen and output with a shared time reference.

Record results with the [Windows physical checks](../Windows/PhysicalQA.md). A simulated clock or an exported file alone cannot verify audible output on a particular device.

## Developer checks

Run `npm ci --prefix Examples/Piplo` from the repository root. Follow the [Studio setup guide](Studio.md) to install the browser engines. Install `ffprobe` and `ffmpeg` on the command path for independent file inspection. Without these tools, the tests still check container signatures, progress, cancellation and unsupported formats.

```sh
node --test Scripts/check-studio-session.mjs
node --test --test-name-pattern='frozen clock|video dialog' Scripts/check-studio.mjs
node --test Scripts/check-studio-media.mjs
HIVE_BROWSER=webkit node --test Scripts/check-studio-media.mjs
HIVE_BROWSER=firefox node --test Scripts/check-studio-media.mjs
HIVE_STUDIO_URL=https://hive.vimanyusharma.com/studio node --test Scripts/check-studio-media.mjs
```

The tests report unavailable codec combinations as skipped. With FFmpeg, they count decoded frames, verify the duration, inspect pixels at the start and end of a moving rectangle and check an audio timing pulse. The pulse is a synthetic test fixture. No user project or recording is required.
