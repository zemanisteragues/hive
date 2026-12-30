# Interactive animations in Hive Studio

Choose **Hive → Interactions** to connect timelines on the current artboard. Each state plays one timeline. An event can switch states without changing the design or its keyframes. Interactions stay in your editable `.hive` project. Exported video, GIF and SVG use the selected timeline.

## Make a shape respond to a click

1. Choose **Hive → New project**. Add a rectangle at frame 0. In **Hive → Artboards & timelines**, rename its timeline **Rest** and duplicate it as **Turn**.
2. On **Turn**, move to frame 45 and set rotation to 90 degrees. With Auto-key on, set the rotation back to 0 at the end. Play the timeline to check the turn.
3. Open **Hive → Interactions**. Select the **Rest** timeline and choose **Add state**. Repeat for **Turn**. A blank state name uses the timeline name. Set **Starting state** to **Rest**.
4. Under **Transitions**, set **From** to **Rest** and **To** to **Turn**. Choose **Click**, target the rectangle and name the trigger **Spin**. Select **Connect states**.
5. Set **From** to **Turn** and **To** to **Rest**. Choose **Timeline end** and connect them.
6. Choose **Play preview**. Click the rectangle or choose **Fire Spin**. Watch the current state change to **Turn** and return to **Rest** after one timeline cycle.
7. Choose **Done**, save the project and reopen it. Return to **Interactions** to test the saved behavior. The main canvas remains available for editing individual timelines.

## Controls and behavior

| Control | Behavior |
| --- | --- |
| Starting state | Plays first when the preview resets. |
| Click, Pointer down, Pointer up | Respond on the selected layer or anywhere inside the artboard. |
| Pointer enter, Pointer leave | Respond when crossing the boundary of the chosen target. Touch hardware may produce different pointer events from a mouse. |
| Trigger | Provides a named input without a pointer listener. Test with its **Fire** button. Use the name from the saved file when controlling the animation in a compatible Hive runtime. |
| Timeline end | Switches after one timeline duration. A ping-pong timeline reaches that point at the far end. |
| Play preview, Pause preview, Reset | Play the machine, inspect a pose, or restart at the entry state. While paused, clicking or firing a trigger can still change the displayed state. |
| Remove | Remove a transition before deleting a connected state, timeline or layer. Edit mistakes can be undone in the main editor after closing the dialog. |

The first eligible outgoing transition in list order wins. One step takes at most one transition and consumes each trigger for that step. If a trigger has no outgoing transition from the current state it has no effect. A general artboard click can match the same event as a layer click. Add the more specific transition first.

Studio supports immediate trigger transitions and automatic transitions at the end of a timeline. It preserves the native version 1 state, input, listener and condition format. Use Hive for Mac for transition blends, delayed trigger guards, Boolean or numeric inputs, compound conditions, bindings, games and other advanced machines. Unsupported files are rejected before replacement. Keep your original project when moving between editions.

## Verification

Run `node --test Scripts/check-studio-machine.mjs` for the model checks. The **interactions editor** scenario in `Scripts/check-studio.mjs` creates a machine through the interface, checks keyboard-accessible controls and preview behavior, then saves and reopens the project. To inspect a saved example from a Mac checkout, run `./hive inspect path/to/project.hive` and compare the starting state, timeline names and trigger inputs.
