# Groups, rigs and deformation in Studio

## Group artwork

Select an unlocked layer and choose **Layers → + → Group selection**. The new group takes the layer’s current position as its origin. The child’s base position and keys on every timeline shift into local coordinates to keep the existing artwork in place. Rotate the group and play the animation. To attach another layer, select it and choose the group from **Hierarchy → Parent**. Reparenting keeps local values and can move artwork on the canvas.

Each parent draws behind its children. Raising or lowering a layer changes its order among siblings. Duplicating a group copies descendants, timeline keys and references to bones in that group. Deletion removes the subtree after confirmation. Undo restores it. A parent cannot be its own descendant. Projects support up to 128 levels.

## Animate a mesh

1. Add a rectangle, ellipse, polygon, star, freehand line or imported bitmap. In **Properties → Deformation**, choose 1–8 columns and rows and select **Add mesh**.
2. Drag a green point or choose a row and column and enter offsets in percent of the artwork size. These offsets define the rest shape on every timeline.
3. Choose **Layers → + → Bone**. Move it into position, then reselect the artwork. Under Deformation choose the bone and press **Bind**. Binding captures the relative pose at this frame.
4. Choose a mesh point and set **Point weight** to 100%. Bind more bones for blended motion. Increasing a weight reduces competing weights only when their total would exceed 100%. The unassigned fraction follows the artwork.
5. Move the playhead forward, select the bone and move or rotate it with Auto-key enabled. Play the timeline. Bones guide editing and stay invisible in PNG and SVG exports. **Rebind** captures a new rest pose while retaining weights. **Unbind** removes one influence. **Remove mesh** discards all offsets and bindings in a single undoable edit.

## Effects and compatibility

**Clip to layer bounds** crops the artwork and children to its local rectangle. Adjust Width and Height for a moving rectangular mask. Blend modes include Multiply, Screen, Overlay and Add. A positive Glow blur creates a centered shadow using the layer’s fill color.

Studio saves native v1 hierarchy and bone bindings. Each mesh supports up to 16 bones. Deformation of curved SVG path commands, text and unsupported constraints requires Hive for Mac. Vector outlines use line segments when deformed. Image meshes use two triangles per cell and can show fine seams at some zoom levels. Animated SVG samples changing meshes per frame. If sampling exceeds the size budget, reduce the duration or mesh complexity. Keep the editable project for future changes.
