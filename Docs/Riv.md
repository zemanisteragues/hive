# Rive runtime file interchange

See [the latest import tests](InteropChanges.md) for the supported switch, trigger and mesh examples, pixel differences and remaining failures. For runner games use [web export](../Examples/Dash/README.md) to keep controls and scoring. The Rive exporter warns when gameplay is omitted.

Hive for macOS can open and export a subset of Rive v7 runtime files. Use **File → Open** to open a `.riv` as an editable copy. Review conversion warnings, then save the copy as a `.hive` project to retain your changes. The source file stays separate.

To export, choose **Export → Rive runtime file (experimental)**. The file includes every artboard and timeline. Check any warnings before confirming the export. Keep your Hive project for future edits. A [Rive runtime export](https://rive.app/docs/editor/exporting/exporting-for-runtime) can omit authoring data such as object names and editor metadata.

## Supported subset

| Area | What transfers | Limits |
| --- | --- | --- |
| Artboards and layers | Multiple artboards, dimensions, solid backgrounds, groups, position, rotation, scale and opacity | Static pivots use an extra transform group. Hidden layers export with zero opacity. Group compositing and draw order can differ for interleaved hierarchies. |
| Vectors | Rectangles with linked corners, ellipses, stars, polygons, open and closed paths, multiple contours, straight and cubic vertices | Quadratic segments export as cubic curves. Transformed or compound primitives import as editable paths. Independent corner radii, rounded vertices and hole overrides can be simplified. |
| Paints | One solid or linear/radial gradient fill, solid stroke, width, cap, join, even-odd fill, normal/add/screen/overlay/multiply blending | Gradients use local endpoints, so animated resizing can differ. Additional paints, per-paint blend overrides, gradient strokes and non-centered strokes can be simplified or dropped. |
| Timelines | FPS, duration, once/loop/ping-pong, hold, linear and cubic easing | Numeric tracks cover position, rotation, scale, opacity, primitive size, linked rectangle radius and stroke width. Work areas, playback speed overrides, animated pivots and path morphs are outside the subset. |
| Interaction | One state machine layer per artboard, animation states, an entry destination, trigger/boolean/number inputs, conditions, crossfades, click, enter, leave, down and up listeners | Graph coordinates and names regenerate from clip order and names. Exit times round to whole percentages and transition durations to milliseconds. Timing, hit testing and concurrent input behavior can differ between engines. |
| Hive-only data | Vector mesh deformation, layout and constraints contribute their evaluated static pose | No live mesh, rig, layout, scripts, property bindings or review metadata transfer. Images and text export as empty transform groups. Layer clipping, blur and skew are omitted. |

Use simple comparisons for machine conditions. Numeric inputs support all six comparisons. Booleans support equality and inequality. Trigger conditions test for a fired trigger. A machine with an unsupported condition is dropped as a unit with a warning to avoid accidentally making a transition unconditional. Unknown object classes can make the entire file unreadable, including files containing assets, text, scripting, advanced animation features, data binding or multiple kinds of state layers.

## Verification

The bundled Pip project exported to **17,512 bytes** in the tested build. This size includes the vector character, three timelines, two inputs and pointer interactions. It excludes the runtime itself. No Rive editor import test or cross-platform visual equivalence claim is implied.

Run `swift test --filter RivTests` on macOS for editable import, export, a hand-encoded wire fixture, animation, interaction, loss warnings and malformed-input tests. For independent playback verification, run the following in the repository root with Node.js and npm installed. The setup keeps the test dependencies in a temporary folder. Hive itself has no npm dependency.

```sh
work="$(mktemp -d)"
HIVE_RIV_FIXTURE_DIR="$work" swift test --filter RivTests
cp Scripts/check-riv.mjs "$work/"
(
  cd "$work" || exit 1
  npm install --ignore-scripts --no-fund --no-audit @rive-app/canvas-advanced@2.61.0 @napi-rs/canvas@1.2.1
  node check-riv.mjs
)
```

The helper uses the [official low-level web runtime](https://rive.app/docs/runtimes/web/low-level-api-usage) with a local Canvas 2D implementation. It loads the original and re-exported Pip, renders frames, compares pixels, and drives the pointer through Hello → Listen → Hop → Listen → Hello. It also checks two artboards, clip timing and an interpolated position on a separate project. The hand-encoded fixture exercises import independently of Hive's writer. The following independent import check covers a small sample of public Rive test data.

## Independent geometry fixtures

Of nine public geometry and animation fixtures from [rive-app/rive-runtime at `8f62ac2b48e5`](https://github.com/rive-app/rive-runtime/tree/8f62ac2b48e5742f29d8db31fd52f4f02baebd70/tests/unit_tests/assets), two opened without warnings, five opened with conversion warnings and two were rejected. These results measure parsing and editable structure. They do not certify visual parity or coverage of all Rive editor versions.

| File | Import | Observed result |
| --- | --- | --- |
| [shapetest.riv](https://github.com/rive-app/rive-runtime/blob/8f62ac2b48e5742f29d8db31fd52f4f02baebd70/tests/unit_tests/assets/shapetest.riv) | Opened | One editable closed cubic contour. |
| [stroke_name_test.riv](https://github.com/rive-app/rive-runtime/blob/8f62ac2b48e5742f29d8db31fd52f4f02baebd70/tests/unit_tests/assets/stroke_name_test.riv) | Opened | Two layers and three timelines. |
| [circle_clips.riv](https://github.com/rive-app/rive-runtime/blob/8f62ac2b48e5742f29d8db31fd52f4f02baebd70/tests/unit_tests/assets/circle_clips.riv) | Partial | Three layers. Masks and the artboard stroke are omitted. Transformed primitives become paths. |
| [cubic_value_test.riv](https://github.com/rive-app/rive-runtime/blob/8f62ac2b48e5742f29d8db31fd52f4f02baebd70/tests/unit_tests/assets/cubic_value_test.riv) | Partial | Two layers and six X-position keys. Absolute-value cubic handles convert to normalized easing. The work area expands to the full timeline. |
| [fix_rectangle.riv](https://github.com/rive-app/rive-runtime/blob/8f62ac2b48e5742f29d8db31fd52f4f02baebd70/tests/unit_tests/assets/fix_rectangle.riv) | Partial | Three layers and a stroke-width track. Color animation and vertex rounding are omitted. Some paths and blending are simplified. |
| [trim_path.riv](https://github.com/rive-app/rive-runtime/blob/8f62ac2b48e5742f29d8db31fd52f4f02baebd70/tests/unit_tests/assets/trim_path.riv) | Partial | Two boards with one and ten layers respectively. Full paths replace trimmed strokes. Layout styles and unknown extension fields are omitted. |
| [trim_path_linear.riv](https://github.com/rive-app/rive-runtime/blob/8f62ac2b48e5742f29d8db31fd52f4f02baebd70/tests/unit_tests/assets/trim_path_linear.riv) | Partial | One editable path. The trim effect is omitted. |
| [artboard_opacity_and_transform_test.riv](https://github.com/rive-app/rive-runtime/blob/8f62ac2b48e5742f29d8db31fd52f4f02baebd70/tests/unit_tests/assets/artboard_opacity_and_transform_test.riv) | Rejected | Unsupported data converter (type 504). |
| [fill_trim_path.riv](https://github.com/rive-app/rive-runtime/blob/8f62ac2b48e5742f29d8db31fd52f4f02baebd70/tests/unit_tests/assets/fill_trim_path.riv) | Rejected | Unsupported view model (type 435). |

To repeat this check with the pinned files outside the repository, run the following from the project root.

```sh
fixtures="$(mktemp -d)"
revision=8f62ac2b48e5742f29d8db31fd52f4f02baebd70
base="https://raw.githubusercontent.com/rive-app/rive-runtime/$revision/tests/unit_tests/assets"
for name in shapetest stroke_name_test circle_clips cubic_value_test fix_rectangle \
  trim_path trim_path_linear artboard_opacity_and_transform_test fill_trim_path
do
  curl --fail --silent --show-error --location "$base/$name.riv" --output "$fixtures/$name.riv"
done
HIVE_RIV_REFERENCE_DIR="$fixtures" swift test --filter RivTests
```

## Implementation references

The Swift reader and writer use the public [runtime header](https://github.com/rive-app/rive-runtime/blob/main/include/rive/runtime_header.hpp), [object reader](https://github.com/rive-app/rive-runtime/blob/main/src/importers/runtime_object_reader.cpp), [generated field and object identifiers](https://github.com/rive-app/rive-runtime/tree/main/include/rive/generated) and [artboard import logic](https://github.com/rive-app/rive-runtime/blob/main/src/file.cpp). The writer emits a version 7.0 stream. Each artboard has its own component IDs. The decoder accepts major version 7, skips unknown fields with a declared wire type and rejects unknown record classes to keep parent and animation references intact.

The decoder limits files to 32 MiB, 200,000 records, 1.6 million properties, one million polygon or star points and 16 KiB per UTF-8 name. It checks field boundaries, numeric ranges and component references, then runs Hive project validation. It executes no scripts from the file.
