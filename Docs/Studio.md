# Hive Studio

[Open Studio in your browser](https://hive.vimanyusharma.com/studio) or [download Hive Studio for Windows](https://hive.vimanyusharma.com/#windows). Both run the same editor. The Windows ZIP includes its own copy of the web files for offline use. See [Windows setup](../Windows/README.md) for prerequisites and signing status.

## First animation

1. Press **Play** under the canvas. The swifts, clouds, cabin light and sun in Alpine Drift have independent keyframes. Pause and drag the time ruler. Select a layer to see its animated properties.
2. Choose **Hive → New project**. Name it, then create the default 960 × 600 canvas with 90 frames at 30 fps. A three-second animation has frame 0 at the start and frame 90 at the end.
3. At frame 0, add a rectangle with **R**. Drag it left. In **Properties**, set its fill and corner radius. You can also add ellipses, polygons, stars, freehand paths and text.
4. Leave **Auto-key** on. Enter **45** in the frame field and press Enter. Drag the rectangle right. Hive inserts a key for each changed axis at frame 45 and retains its original value at frame 0.
5. Set the rotation to 45° at frame 45. Return to frame 0 and select an easing curve. Easing controls the interval **after** each key. A hold keeps the starting value until the next key.
6. Select **Play**. The repeat button next to the playback controls cycles through loop, ping-pong and play once. To return smoothly to the start, add the original position and rotation at frame 90 or use ping-pong.
7. Choose **Save** and keep the resulting `.hive` file. Choose **Export → Animated SVG** for browser playback, or **Current frame · PNG** to capture a single pose at the canvas resolution.

## Controls

| Action | Method |
| --- | --- |
| New, open or return to the example | Open the Hive menu at the top left. You can also drop a project file onto the editor. The menu lists up to eight **recent projects**. Choose one to continue where you left it. |
| Select, move or pan | **V** selects, arrow keys nudge, Shift + arrow moves ten units. **H** pans. Use the zoom controls or wheel. **0** fits the canvas. |
| Draw | **R** adds a rectangle, **O** an ellipse, **T** text and **P** selects the freehand pen. Use the toolbar for polygons and stars. |
| Resize or rotate | Drag a corner to scale around the center. Hold Shift for uniform scaling. Use the degree field for rotation. |
| Reorder or duplicate | Select the layer, then use the buttons below Layers. The top row paints last. The eye hides a layer and the padlock prevents edits. |
| Key a property | Choose its diamond. A filled diamond indicates a key at the current frame. The **Keyframe** button or **K** keys position. With Auto-key off, changing an existing animated property still sets a key. |
| Retime or delete | Drag a timeline diamond to move the layer’s keys at that frame together. Existing keys on the same property block a collision. Click a diamond and press Delete to remove its keys. Without a selected diamond, Delete removes the layer. |
| Change timing | Open **Hive → Project settings**. Changing the frame rate keeps frame numbers fixed. Changing the duration rescales keys. Where two keys round to one frame, the later key wins. Use Undo to revert the entire change. |
| Undo, redo, duplicate, open or save | Ctrl + Z, Ctrl + Shift + Z, Ctrl + D, Ctrl + O or Ctrl + S. Use Command on Mac. |
| Small screens | The buttons above the canvas open Layers and Properties. Tap the canvas to dismiss a panel. The playback and keyframe controls stay below the canvas. |
| Help | Press **?** for the quick guide. Escape closes a menu or clears the selection. |

## Artboards and timelines

Use **Hive → Artboards & timelines**. On larger screens, the arrow beside the artboard name in Layers and the timeline name beside the playback controls also open this dialog.

- Choose an artboard and timeline, then choose **Done**. Switching resets the playhead without changing the project. Opening a file starts on its first artboard and timeline.
- **New** creates a blank artboard with the current dimensions and timing, or an empty timeline on the current artboard. Timelines share the same layers and their base values. Use keyframes to animate those layers independently.
- **Duplicate** makes an independent copy of an artboard and all its animations, or a copy of a timeline with its own keys. **Rename** and **Delete** affect the selected item. Deleting an artboard removes its timelines. At least one artboard and one timeline per board must remain.
- Duplicating or deleting a layer updates every timeline on that artboard. Undo restores the affected tracks together. Project settings apply the size to the active artboard and timing to the active timeline.
- Save preserves every artboard and timeline. SVG and PNG export the active selection. When multiple artboards or timelines are present, export filenames include the artboard and timeline numbers.

## Curves and springs

Select a layer’s timeline diamond, then choose the curve icon beside **Easing** under Animation. A cubic Bézier curve controls how the motion leaves this key. Drag the handles or enter X1, Y1, X2 and Y2. X ranges from 0 to 1. Y can rise past 1 for overshoot. **Apply** sets the curve on all keys for this layer at the selected frame.

To create a spring, give a property two different values at least two frames apart. Select the first diamond and choose **Spring** in the motion dialog. Try 3 Hz with 0.42 damping. Smaller damping ratios increase the bounce. The preview displays the first changing property. **Bake spring** inserts a linear key at each intermediate frame for every changing property, up to its own next key. A smooth correction ends exactly at the authored pose. Undo once to restore the original keys and try different settings.

A spring needs up to 1,200 frames per interval. If the interval exceeds that length or crosses the timeline or project limits, shorten the interval. The baked keys are editable in older Hive versions that can open the project. They contain sampled values, so frequency and damping cannot be recovered from the saved keys.

## Import images

Choose **Hive → Import image or SVG** or drop a PNG, JPEG, WebP or static SVG on the canvas. Studio converts the image to a single embedded PNG layer. Adjust its dimensions or set position keys like any other layer. This preserves a raster copy in the project. Keep your original artwork. SVG scripts and animated SVG input are unsupported. Each source must be at most 4096 × 4096 and 8 MiB. A PNG copy can exceed the 8 MiB project limit even if the source is small. Reduce the image dimensions in that case.

## Groups, bones and effects

[Group artwork, bind a mesh and add a mask](StudioRigs.md). Start with a rectangle, select **Deformation** in Properties and enable a mesh. Bind a bone and set a point’s weight before keyframing the bone. The guide covers mesh limits and animated SVG export costs.

## Interactions and video

[Connect timelines with trigger and pointer events](StudioInteractions.md) and preview transitions directly in **Hive → Interactions**. [Export a movie with a local soundtrack](StudioMedia.md) or render a silent GIF. These exports contain the selected timeline. Keep the project to edit or preview its interactions.

## Projects and local storage

The editor reads projects on the device. It keeps a quick-start draft in the current profile when local storage is available, so the project you had open returns when you reopen the editor. With IndexedDB available it also keeps the latest state of the last eight projects, up to 48 MiB, and lists them under **Recent projects** in the Hive menu. The example joins the list once you edit it. **Clear recent projects** removes those copies and leaves your files alone. With IndexedDB available, **Hive → Recover versions** also keeps the last edit per document per 30-second interval, up to 12 snapshots or 32 MiB across documents. Opening a recovery copy does not overwrite a project file. Delete removes a snapshot after confirmation. Clearing browser data also removes those versions. The website, the Windows app and a local development server have independent drafts. A different port, a different browser or a private window also has separate storage. Save editable copies before closing a private window, clearing site data or moving between devices.

- **Local draft** means the current browser has a copy. Use **Save** and check the destination folder to keep a separate file. In a browser, a download cannot confirm that the file reached disk. Hive still warns before replacing edited work. On Windows choose a destination in the first Save dialog. Ctrl+S then reuses that destination until the project changes. Ctrl+Shift+S chooses another destination.
- **Save a copy** means the draft could not be updated. Local storage may be disabled or full, or another tab may have changed the draft. Save under a distinct name before refreshing. Changes in different tabs do not merge.
- Undo and redo apply to the open session. Replacing a project or reloading the editor clears the undo stack. Check a saved file by reopening it before deleting earlier versions.

## Project compatibility

Studio reads and writes Hive version 1 JSON. It also opens compatible `.hivepack` files when the browser supports deflate decompression. Saving produces a new `.hive` file. The Mac editor can open these projects. Exported SVG and PNG files are for playback and sharing. Keep the project file to edit the timeline later.

| Supported in this preview | Limits |
| --- | --- |
| Up to 64 artboards and 128 timelines per artboard | Up to 4,096 pixels per dimension, 1–240 fps, up to 1,000,000 frames |
| Vector layers, groups, bones, PNG images and text | Up to 500 layers per artboard and 20,000 keys per timeline. Text metrics depend on installed fonts. |
| Editable project data | Up to 8 MiB uncompressed. Browser draft storage may fill earlier. |
| Motion | Linear, hold, ease, ease-in, ease-out and ease-in-out. Custom cubic curves and springs baked to keyframes are supported. |
| Output | Animated SVG, a PNG still, GIF or video on supported devices. Test animated SVG in a browser. Some image viewers only display the first pose. |

Use the [Mac editor](https://hive.vimanyusharma.com/#mac) for advanced state machines, scripts, constraints and unsupported mesh types. Studio checks a file before replacing the current scene and declines unsupported projects. Keep the original files and backups when moving between versions.

## Development and verification

From a checkout, run `./hive studio` and visit [the local editor](http://127.0.0.1:8100/). To change ports use `./hive studio 8200`. On Windows you can use `python -m http.server 8100 --bind 127.0.0.1 --directory Studio`. Serve the files over HTTP because browsers restrict JavaScript modules opened from disk. The separate `./hive web` command serves the embedding examples.

The [editor source](../Studio/) contains the shared project model, session history, rendering, stage, timeline and properties. Edit these files directly. The [site builder](../Scripts/build-site.mjs) writes the hosted files. Rebuild and verify the [Windows archive](../Windows/README.md) after changing embedded files. Stage the ZIP and adjacent checksum together. A new Windows release needs its own test on Windows.

```sh
npm ci --prefix Examples/Piplo
node Examples/Piplo/node_modules/playwright-core/cli.js install firefox webkit
node --test Scripts/check-studio-model.mjs Scripts/check-studio-session.mjs Scripts/check-studio-machine.mjs Scripts/check-studio-compat.mjs
node --test Scripts/check-studio-render.mjs Scripts/check-studio-media.mjs Scripts/check-studio.mjs
HIVE_BROWSER=firefox node --test Scripts/check-studio-render.mjs Scripts/check-studio-media.mjs Scripts/check-studio.mjs
HIVE_BROWSER=webkit node --test Scripts/check-studio-render.mjs Scripts/check-studio-media.mjs Scripts/check-studio.mjs
node Scripts/build-site.mjs
node Scripts/build-site.mjs --check
python3 Windows/package.py --verify web/downloads/Hive-Windows-x64-preview.zip
```

Use Node 24 and an installed Chrome for these browser checks. On a Mac, `swift test --filter StudioProjectTests` checks decoding and sampling of a browser-authored fixture. For a deployed editor pass its full URL with `HIVE_STUDIO_URL=https://hive.vimanyusharma.com/studio node --test Scripts/check-studio.mjs`.

### Windows release checks

Use a Windows x64 test machine with PowerShell 7, WebView2 Evergreen and the .NET 10 SDK. From the repository root with the preview ZIP and checksum present, run each command and check its result before proceeding.

```powershell
git fetch origin tag studio-v1.0.0-preview
pwsh -NoProfile -File Windows/tests/check-storage.ps1
pwsh -NoProfile -File Windows/tests/check-rollback.ps1
```

The storage check launches competing writers in a temporary directory. The rollback check verifies the pinned 1.0.0 ZIP and runs the previous, candidate and previous builds with separate temporary profiles. A missing tag requires the fetch above. If a checksum differs, stop and verify the archive against the release before testing. These steps leave installed apps alone and do not downgrade project data.

The [desktop dialog workflow](../.github/workflows/windows-desktop.yml) runs the native file picker test on a fresh GitHub-hosted Windows x64 runner with Windows PowerShell 5.1. It takes keyboard focus and uses the clipboard. The script refuses to run on personal desktops. Check its result in the **dialogs** job of the tagged Windows Studio workflow.

For physical performance, accessibility, OneDrive and two-client storage checks, follow the [device test plan](../Windows/PhysicalQA.md). For signed installation and upgrade testing, see [Windows distribution](../Windows/Distribution.md).
