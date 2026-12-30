# Pip the red panda

Open [the interactive character](Pip.hivepack) in Hive 0.2 or later and choose **Preview**. Pip waves automatically. Hover over Pip to make the ears twitch, click to hop, then move the pointer away. To use Pip as an overlay, click the artboard in Layers and turn on Transparent.

## Try a synchronized crowd

From the repository root run `./hive web` and open [Pip parade](http://127.0.0.1:8000/Pip/Grid.html). Choose 100, 500 or 1,000 copies, then pause and resume. The demo starts paused when your system requests reduced motion. Serve the files over HTTP so the browser can import [Pip.js](Pip.js).

The [demo source](Grid.html) uses [`mount.grid`](../../Docs/Web.md#draw-a-synchronized-grid) to repeat one clip across one canvas. All the characters wave in sync. For separate input, try [Pip Patrol](../PipPatrol/README.md).

## Size on disk

| File | Bytes | Contents |
| --- | ---: | --- |
| [Pip.hivepack](Pip.hivepack) | 7,682 | All artwork, three clips and interaction logic |
| [Pip.riv](Pip.riv) | 17,512 | Experimental v7 vector export with three clips, two inputs and a single-layer state machine |
| [Pip.js](Pip.js) | 127,776 | Standalone ES module for mounting interactive copies in browser apps |
| [Pip.html](Pip.html) | 109,761 | Offline web page with all three SVGs, graph and embedded JavaScript player |
| [Pip.hive](Pip.hive) | 78,198 | Same editable data as uncompressed JSON |
| [Pip.svg](Pip.svg) | 26,265 | Standalone four-second greeting loop |
| [Pip.png](Pip.png) | 144,555 | One 640 × 640 still |
| [Pip.mp4](Pip.mp4) | 667,033 | Six-second demonstration, 640 × 640 at 25 fps |
| [Pip.gif](Pip.gif) | 2,569,405 | Same demonstration, 336 × 336 at 20 fps |

The HivePack asset is **7.50 KiB**, a 90.2% reduction from the editable JSON. The byte counts exclude the shared player, application and in-memory render buffers. The video and GIF show a recorded sequence of interactions. They do not contain editable layers or respond to input.

For this character the compact project uses **56.1% fewer bytes** than the exported Rive runtime file. Different designs and export options will produce different results. The [official runtime check](../../Docs/Riv.md) verified movement and pointer transitions in the Rive file. The [WebKit check](../../Docs/Web.md) exercised the standalone page. The HTML and JS sizes include their embedded players. The generated module measured 20,424 bytes with `gzip -9cn`. Actual network transfer depends on server compression.

## What takes space

Pip contains 80 vector shapes and 17 groups. The three clips use 48 numeric tracks and 311 keys at 60 fps. The board uses a solid background. Every clip reuses the same artwork.

The uncompressed layer array accounts for 50,411 bytes and the three timelines for 26,271 bytes. The state machine uses 1,357 bytes. The remaining 159 bytes are project and board metadata plus JSON structure. Exporting **Compact Hive project** stores a versioned 12-byte header and one checksummed zlib stream. The compact file in this folder decompresses to the exact bytes of the source project.

## Reproduce

Run `Scripts/export-pip.sh` from the package root with Swift 6.2 and FFmpeg with libx264 available. The generator builds the project, loads the compressed bytes with the Swift player and sends enter, click and leave events. It verifies the loop seam before encoding the preview frames. FFmpeg is used only to produce these example recordings. The app uses native macOS frameworks for media export.

Run `wc -c Examples/Pip/Pip.*` for the current byte counts. Media sizes can change with encoder versions.
