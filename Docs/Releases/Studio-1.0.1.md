# Hive Studio 1.0.1 preview

**Use this preview if Play stops advancing after you attach audio.** In 1.0.0 the browser could report that audio was running while its clock stayed on one sample. We reproduced that freeze in Chrome and WebKit.

[Open the current editor](https://hive.vimanyusharma.com/studio) or download the attached unsigned Windows 11 x64 ZIP. Extract the whole ZIP to a new folder and open `HiveStudio.exe`. Windows requires .NET Framework 4.8 or later and WebView2 Evergreen. Keep Windows protections enabled. Use the browser editor if Windows blocks launch.

## What changed

- The preview normally follows the audio clock. When that clock stops for 150 ms or the browser suspends audio, animation continues on the browser clock. Sound can be silent while the output device is unavailable. When audio advances again, Studio restarts the source at the current position.
- A regression test freezes the clock for 600 ms after seeking to frame 6 at 30 fps. The playhead reaches frame 24, resynchronizes on resume and stays put on pause. A separate simulation checks two hours of clock readings with scheduling jitter.
- This patch keeps the same project format. Video export uses its own timing. Reattach audio each time you reopen a project. The browser or WebView2 determines which video and audio codecs are available.

See the [media guide](https://github.com/zemanisteragues/hive/blob/studio-v1.0.1-preview/Docs/StudioMedia.md) for troubleshooting and physical audio checks. For an earlier build, save project copies, close the app and extract [1.0.0](https://github.com/zemanisteragues/hive/releases/tag/studio-v1.0.0-preview) separately. In that build, set preview volume to zero to avoid a stopped device clock.

## Windows verification

The [hosted Windows x64 check](https://github.com/zemanisteragues/hive/actions/runs/52749389029) passed native file dialogs, concurrent saves, exported files and the portable 1.0.0 → 1.0.1 → 1.0.0 rehearsal. The VM recorded performance separately. Startup took 2.11 seconds, above the proposed 2.00 second target. Idle CPU averaged 0.27% of the machine. SVG updates measured 59.96 Hz at 24 layers and 41.38 Hz at 240 layers. The heavy scene had a 26.7 ms p95 update interval and private memory grew by 8.58 MiB over 15 seconds. One virtual machine run cannot establish displayed FPS, battery life or long-term memory use.

[Physical Windows 11 testing](https://github.com/zemanisteragues/hive/blob/studio-v1.0.1-preview/Windows/PhysicalQA.md), ARM64 execution and trusted installation remain outstanding. The ZIP has no automatic updater. Mac 0.4.0 is unchanged.
