# Breezy the Kite

[Open the editable project](Kite.hivepack) in Hive and play **Sea breeze**. The three-second loop runs at 30 fps. The project uses 3,859 bytes (3.77 KiB) for the vector artwork, rig, motion scripts, layout and keyframes. The player and preview images are separate.

![Breezy, a smiling kite with a turquoise tail waving in the wind](Kite.gif)

For web apps, [Kite.js](Kite.js) is an importable browser ES module with the animated ribbon sampled into SVG paths. The module with its player measures 207,292 bytes, or 33,797 bytes with `gzip -9cn`. See [the web example](../Web/README.md).

## Try three edits

- **Bend the tail.** Expand **Center anchor → Breezy · flight** and select **Silk ribbon → Edit mesh**. The top edge stays attached to the bow. Three bones pull the lower points with different strengths. The **Wind 1–3** layers are hidden so you can see the ribbon clearly. Show them to inspect their positions and edit their X tracks. **Silk highlight** uses the same weights.
- **Change the flight.** Select **Breezy · flight** and edit its motion script. The rotation expression `12 + 8 * sin(progress * tau)` gives the kite an eight-degree swing. Change 8 to 14 and replay the clip.
- **Widen the sky.** Change the artboard width from 520 to 840. The kite remains centered between the clouds. The sun stays at the upper left and the sky fills the wider frame.

## Rebuild

Run the following command from the repository root on macOS. It validates the rig and regenerates the archive, [first frame](Kite.png) and 15 fps GIF preview. The preview rounds keyframes to the lower frame rate.

```sh
HIVE_KITE_DIR="$PWD/Examples/Kite" swift test --filter KiteTests
```
