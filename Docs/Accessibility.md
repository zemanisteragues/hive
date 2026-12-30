# Keyboard and accessibility checks on macOS

## Work from the keyboard

Choose **Tools → Focus artboard** (Shift–Command–F) to move keyboard focus to the canvas. The artboard reports its name, editing mode, current frame and selection to accessibility clients. In an interactive preview it reports the current state and control.

| While the canvas has focus | Result |
| --- | --- |
| 1, 2, 3 | Switch to Design, Animate or State Machine |
| R, O, Y, S or T, then Return | Insert a rectangle, ellipse, polygon, star or text at the center |
| [ or ] | Choose the previous or next layer |
| Arrow keys | Nudge the selection. Hold Shift for ten units. In Animate mode this creates position keyframes. |
| Comma or period | Step one frame back or forward |
| Home or End | Go to the first or last frame |
| Space | Play or pause |
| Command–Return | Start or stop preview |
| [ or ] in a running preview | Choose a visible control with a click, pointer-down or pointer-up listener |
| Return in preview | Send a press, release and click to that control and its ancestors |
| Escape | Leave preview or cancel the tool |

Preview navigation preserves the editor’s layer selection. Hover-only gestures, custom drag interactions and game controls need their own alternatives. The shortcuts here apply to the macOS editor. Embedded players and published scenes have separate accessibility requirements.

## Automated verification

Run `HIVE_UI=1 Scripts/check.sh` in a logged-in session. The [workspace tests](../Tests/HiveTests/WorkspaceTests.swift) use an offscreen window. They send native key events to its first responder and check the resulting shapes, selection, frame values, playback and preview state. The tests also inspect AppKit labels, role, parent, window, values and custom actions, including hidden controls and a replacement canvas. The export scenario substitutes a temporary destination for the system save panel.

An offscreen window cannot establish what VoiceOver actually speaks. Inspecting the SwiftUI hosting view in this configuration yielded no accessibility children. Validate the full hierarchy, reading order, speech and system dialogs on a signed, installed candidate.

## Manual release check

Record the app build, macOS version, keyboard layout and input settings for each run. Use a temporary project and a separate test account. Run once with keyboard navigation enabled and once with VoiceOver enabled.

1. Create a new project with Command–N. Focus the artboard. Insert a rectangle and ellipse using the keyboard. Check for visible focus and accurate selection feedback.
2. Select the rectangle, switch to Animate, advance a frame and move it right. Return to the start, play and pause. Confirm that focus remains visible and the status changes without continuous announcements during playback.
3. Navigate the hierarchy, inspector and timeline with Tab and Shift–Tab. Confirm that field names, units, lock and visibility states, selected items, loop mode, time and keyframe actions are understandable. Type text in a field and confirm that editor shortcuts do not modify the artboard.
4. Open Orbit Buddy. Start preview, select a control and press Return. Confirm that the state changes. Repeat with VoiceOver’s actions menu. Exit with Escape and confirm the layer selection is unchanged.
5. Use the menu bar to export PNG and save the project. Cancel each file panel once, then complete it. Reopen, confirm the keys and check that alerts and sheets return focus to the editor.

Record any unreachable operation, missing label, silent status change or unexpected focus movement before approving the workflow.
