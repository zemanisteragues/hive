# Rive import checks

Hive now opens **8 of the 14 files** that loaded in the reference runtime. It previously opened 4. Seven of the eight imports issue warnings. The strongest result is that the light switch and trigger examples now work in the Hive state machine. Both previously imported as timelines with no interaction.

## Comparison

The [new measurements](InteropChanges.json) use the same [comparison script](../Scripts/external-rive.sh) as the [original test data](Lab.json). The script selects 15 [upstream fixtures](https://github.com/rive-app/rive-runtime/tree/8f62ac2b48e5742f29d8db31fd52f4f02baebd70/tests/unit_tests/assets) and uses the same files on both sides. The reference is `@rive-app/canvas-advanced` 2.61.0 with `@napi-rs/canvas` 1.2.1. Its Canvas2D setup lacks WebGL2 and may drop unsupported draws. It failed to load `solar-system`, which is excluded from both comparisons.

| Measure | Before | After |
| --- | ---: | ---: |
| Files opened without warnings | 0 | 1 |
| Files opened with warnings | 4 | 7 |
| Files rejected by Hive | 10 | 6 |
| Files with at least one imported state | 1 | 6 |
| Paired source timelines | 5 | 14 |
| Paired frame samples | 80 | 224 |

The existing script's `matchedClips` field counts all Hive timelines. It reports 15 after the change. One is an empty Hive-only `Entry` timeline used to keep the original artwork still until a trigger fires. The paired count above uses only reference timelines with a measured frame difference.

The following table shows the **worst timeline per file** by mean absolute error across premultiplied red, green, blue and alpha channels on a 0–255 scale. The last column counts pixels with an absolute difference above 10 in any channel on that timeline. The script samples 16 integer frames per timeline on the first artboard. These whole-frame averages can hide differences in small details.

| File | Tested timelines | Worst timeline | Mean error | Pixels over 10 |
| --- | ---: | --- | ---: | ---: |
| `state_machine_triggers` | 1 | Timeline 1 | 0.000182 | 0% |
| `test_elastic` | 1 | Timeline 1 | 0.001498 | 0% |
| `cubic_value_test` | 1 | Timeline 1 | 0.004907 | 0% |
| `two_bone_ik` | 1 | Animation 1 | 0.007805 | 0.0130% |
| `light_switch` | 2 | On | 0.012224 | 0.0736% |
| `lock_icon_demo` | 4 | IdleClosed | 0.342433 | 0.2800% |
| `rocket` | 3 | Press | 0.725179 | 1.0246% |
| `trim_path_linear` | 1 | Untitled 1 | 7.894638 | 7.7300% |

All five previously paired timelines retained their original measured errors. The largest remaining error comes from omitting stroke trim, which leaves a full outline visible.

## Interaction coverage

The [Swift tests](../Tests/HiveTests/RivInteractionTests.swift) exercise imported graphs and sampled poses. The [reference harness](../Scripts/external-rive.mjs) independently checks the switch and trigger transition names in Rive. The lock and rocket interaction checks run in Hive only.

- **Light switch.** A guarded entry selects On from the declared boolean default. Two pointer-down events on the switch toggle Off and back On. Each transition reaches 60% lamp opacity after 100 ms and its 20% or 100% endpoint after 200 ms. Hive fixes the starting branch at import, so changing input defaults later does not reselect it.
- **Trigger.** The rectangle starts at x = 187.5. Three consecutive trigger firings each restart at x = 0 and reach x = 250 after 500 ms. Hive expands Any State transitions in priority order, skips the active destination and limits graph expansion. The input is fired programmatically. The original unbound listener stays inactive.
- **Lock.** A hit test at (250, 225) finds the transparent button. Pressing it opens and closes the shackle. Bone weights from a single straight-vertex path are resampled onto a 4 × 4 grid. Rounded corners and animated spark trim remain approximate or absent.
- **Rocket.** Setting Hover and Press selects the expected clips. Releasing Press waits for the full 2,000 ms before returning to the hover clip. The file does not supply pointer listeners for these inputs. Clipping masks, animated colors and changing draw order remain unsupported.

The IK fixture uses an editable two-bone constraint. Elastic curves are converted to bounded, whole-frame samples with linear interpolation between frames. These conversions cover only part of the Rive format. Nested artboards, event dispatch and view-model bindings still block `ball_test`, `click_event`, `coin`, `ik_anim_test`, `smi_test` and `time_based_interpolation`. This sample measures import coverage and visual differences. It cannot establish runtime speed, game export support or general Rive parity.

## Reproduction

Use the existing [benchmark prerequisites](Benchmarks.md) on macOS and run from the repository root.

```sh
Scripts/external-rive.sh
HIVE_RIV_EXTERNAL_DIR="$PWD/.build/comparison/rive-external" \
    swift test -Xswiftc -warnings-as-errors --filter Riv
```

The script writes `.build/comparison/external.json`. The local verification run preserved the original as `external-before.json`, saved the new measurements as `external-after.json` in the same directory and restored the original output. The two external interaction tests are opt-in. The synthetic tests run without downloaded files.
