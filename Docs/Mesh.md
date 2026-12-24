# Mesh deformation in Hive

A mesh lets one part of a drawing follow a bone while the rest stays in place. You can attach one to a rectangle, ellipse, star, polygon, vector path or raster image. Hive keeps the source shape or image and saves the mesh beside it.

## Make a flag ripple

1. In **Design**, draw a horizontal rectangle. Press **J** and draw a bone near its top edge. Keep the drawing and bone as separate layers.
2. Select the rectangle. In the inspector, choose **Mesh → Add mesh**. The default grid has two columns and two rows of cells, giving nine control points.
3. Drag the top middle point upwards to bend the edge. Click another point or use the **Point** stepper to select it. The mesh editor shows the local rest shape. The artboard shows the current pose.
4. Select that top middle point again. Under **Bone influence**, choose the bone and click **Bind bone**. Set its weight to 100%. Select the top right point and set its weight to 50%. Orange rings show how strongly each point follows the selected bone.
5. Choose **Done**. Switch to **Animate**, select the bone and key its Y position at frame 0. Move the bone up 30 points at frame 20 and back to the start at frame 40. Scrub between those frames. With no other transforms, the two weighted points move 30 and 15 points respectively, while the bottom edge holds still.

For a photograph, try dragging the center point. This changes the texture inside the image even when all four corners remain fixed. A solid vector shape changes visibly when the affected triangles intersect its outline.

## Edit the rig

- **Columns** and **Rows** range from 1 to 8 cells per axis, giving up to 81 control points and 128 triangles. Resizing samples the old offsets and weights onto the new grid. Reducing the resolution can remove fine details. Use Undo to restore them.
- Up to 16 bones can influence a mesh. Bind each bone in the desired design pose, then assign weights point by point. A new bone starts with zero influence. The part of a point's weight left over after binding stays with the layer. Raising the total above 100% reduces the other weights proportionally.
- **Rebind** records the selected bone's current design transform while keeping its weights. **Unbind** removes that bone's influence from every point. A zero scale on either layer or an ancestor prevents binding.
- **Reset point** clears one positional offset. **Reset warp** clears all positional offsets. Both keep the weights. **Remove mesh** restores the source artwork and removes the bindings.
- Duplicating a mesh together with its bones retargets the copy to the copied bones. Deleting a bone removes its weights. Undo restores the binding.

## Playback and file formats

The native player evaluates the timeline, layout and constraints before skinning vertices. Static offsets are fractions of the layer's width and height. A binding stores the relative transform at rest and one weight per point. Hive projects and HivePack files retain those values. They omit per-frame vertex positions.

| Output | Behavior |
| --- | --- |
| Native preview, PNG, GIF and MP4 | The renderer splits each raster cell into two textured triangles. It maps vector outlines through the same triangle geometry. |
| Still SVG | Vector meshes export as paths. A warped image becomes a transparent PNG, padded around its original center and capped at 4096 pixels on its longest side. |
| Animated SVG and HTML | Vector meshes use discrete path samples, up to 360 steps per forward pass with a mirrored return for ping-pong. Large scenes and paths use fewer samples. The mesh path budget is 4 MiB per layer and 32 MiB per board. An oversized animation falls back to its first pose. Raster meshes retain the opening warp while layer transforms can still animate. |

The grid uses fixed diagonals. Free-form triangulation, brush painting, automatic weighting and direct vertex keyframes are outside this implementation. Drive animation with bones. Vector curves are approximated with line segments while deformed. Gradients remain in layer space and strokes keep their authored width. Crossing one triangle over another can produce folds or overlaps. Layer transform handles still use the original bounds.

Run `swift test --filter Mesh` to check skinning, resampling, hit tests, editing, archive validation, image orientation, triangle seams, GIF playback and SVG export.
