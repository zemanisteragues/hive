# Responsive layout in Hive

Hive arranges the children of a group and can size a top-level layer against the artboard. The inspector keeps these rules separate from the original transform, so switching off **Arrange children** restores the children's authored coordinates.

## Try a wrapping row

1. Create three rectangles, each 80 × 40. Select them together and group them. Select the new group in the hierarchy.
2. Enable **Layout → Arrange children** and **Fit to artboard**. Keep **Row**, set **Gap** to 12 and **Padding** to 16, then turn on **Wrap to next line**.
3. Open **Resize preview** and move the width slider. The preview renders the design at a different artboard width without editing the project. The row needs 296 points for all three rectangles. Below that width the third moves to the next line.
4. Select a rectangle and change its width to **Fill**. Set **Min W** to 80 under **Size limits**. It now grows into spare space and still wraps at the same threshold.
5. To change the actual artboard size, select the artboard and edit its width and height. Save as an editable Hive project or export a compact HivePack to keep the rules.

## Arrange a group

| Arrangement | Placement |
| --- | --- |
| Row | Left to right, wrapping downward when enabled |
| Column | Top to bottom, wrapping toward the right when enabled |
| Grid | Equal cells, filled from left to right across the chosen number of columns |
| Stack | All children in the same content rectangle, painted in layer order |

**Gap** sets the space between siblings. **Line gap** can override it between wrapped lines or grid rows. **Padding** sets a shared inset inside the group. **Edge padding** overrides individual edges. Use the reset arrow to restore the shared value.

Rows and columns support start, center, end, between, around and evenly spaced distribution. **Align** controls the perpendicular axis. Each grid cell or stack layer has horizontal and vertical alignment. **Stretch** takes precedence over the sizing rule on that axis, within the item's limits. **Align in parent** overrides the group's alignment for one child.

## Size and position a layer

| Sizing | How Hive measures the axis |
| --- | --- |
| Fixed | The layer's authored dimension, including any sampled width or height keyframes |
| Fill | Remaining space on a line, or the available dimension in a cell, stack or artboard |
| Percent | 0–100% of the available dimension after padding and the child's margins |
| Hug | The content of an arranged group, including gaps and padding, or the ink bounds of a single line of text |

A row shares remaining width among **Fill** children. A column shares remaining height. Hive reserves fixed sizes, gaps, margins and minimum sizes, then divides the remainder by **Fill weight**. With 180 points remaining and weights 1 and 2, the children receive 60 and 120 extra points. If either reaches its maximum, the other gets the excess. Hidden children leave the flow. A layer at zero opacity still reserves its space.

Child groups can arrange their own children. Select a child and choose **Absolute** to remove it from the flow. A **Free** axis keeps the corresponding Transform coordinate. **Start**, **Center** and **End** pin the item within the group bounds. **Stretch** pins both sides. **Edge offsets** set the distances from the edges in points. For example, a badge can use horizontal End, vertical Start and 8-point right and top offsets. Enable **Clip content** in Appearance to crop overflow.

## Evaluation and limits

- Layout runs on the current pose before constraints. It controls the position of participating children. Animate an inner layer or use a Free axis to animate position independently. Layout settings themselves have no keyframe tracks.
- Dimensions are measured before rotation, skew and scale. Path resizing changes its transform. Text keeps the selected font size, and resizing its frame does not wrap or scale glyphs. Ordinary groups retain their children's local coordinates unless **Arrange children** is enabled.
- A Hug group uses authored dimensions for children whose own size depends on the group. Wrapped lines use each Fill item's minimum along the line for break decisions. Give Fill children a minimum to control wrapping.
- Fixed sizes and minima can overflow a narrow parent. Grids have uniform cells without spans. Hive has no scroll regions, percentage edge offsets or automatic transitions between layout modes.
- For comparison, Rive documents its [child sizing and positioning](https://rive.app/docs/editor/layouts/sizing-and-positioning). This guide describes Hive's own layout rules.

Run `swift test --filter LayoutTests` to verify sizing, nesting, transforms, visibility, hit testing, serialization and timeline reflow.
