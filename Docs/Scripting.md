# Layer scripts

Select a layer and scroll to **Script → Add** in the inspector. Enter one assignment per line, choose **Apply** and press Space. The default script adds a 12° swing. To see a finished rig, open [Breezy](../Examples/Kite/Kite.hivepack) and select **Breezy · flight**.

```text
// Spin one full cycle per clip and float by six points.
let wave = sin(progress * tau)
rotation = rotation + 360 * progress
y = y + 6 * wave
opacity = clamp(0.7 + 0.3 * wave, 0, 1)
```

For input-driven motion, create a **Number** input named **Wind** in a running state machine. Add this script on a layer, then use the input control to change the amplitude.

```text
let wind = clamp(input("Wind"), 0, 40)
rotation = rotation + wind * sin(progress * tau)
scaleX = choose(wind > 20, 1.2, 1)
```

## Language

| Expression | Meaning |
| --- | --- |
| `frame`, `time`, `progress` | Current clip frame, seconds and fraction of the clip. Ping-pong reverses all three. |
| `pi`, `tau` | Half and whole turns in radians. Rotation and skew properties use degrees. |
| `input("Name")` | First input with that exact name. In a timeline it uses the initial value. In a graph it reads the current value. Use Number or Boolean inputs for continuous control. The machine consumes triggers before pose evaluation. Missing names and consumed triggers evaluate to zero. |
| `let wave = …` | Name a numeric result for later lines during the current frame. |
| `+ - * / %` | Standard arithmetic. Use parentheses to group terms. |
| `< <= > >= == !=` | Comparisons yield 1 or 0. |
| `sin cos abs round floor ceil sqrt` | Functions of one value. Trigonometric arguments use radians. |
| `min(a,b)`, `max(a,b)`, `clamp(x,lo,hi)` | Limit a number. |
| `spring(seconds,hz,damping)` | Unit step response from rest. A positive natural frequency is measured in Hz. A damping ratio of 0 oscillates, 1 is critical and values above 1 settle more slowly. For example, `x = 100 + 50 * spring(time, 2, 0.6)` moves from 100 toward 150. Nonpositive times start at rest. |
| `mix(a,b,t)`, `choose(test,a,b)` | Interpolate linearly or select a result. All arguments evaluate before selection. |

Read or assign any of `x`, `y`, `width`, `height`, `rotation`, `scaleX`, `scaleY`, `opacity`, `strokeWidth`, `radius`, `blur`, `skewX`, `pivotX` and `pivotY`. Use decimal numbers and `//` comments. Opacity stays between zero and one. Dimensions, stroke width, radius and blur stay nonnegative.

## Evaluation

1. Hive samples the current clip. Inspector fields and inserted keys use these values before script offsets.
2. Each layer starts fresh from that pose and runs its assignments in order. A later line sees earlier results. Division by zero or another nonfinite intermediate cancels the layer's entire script for that frame.
3. The state machine blends the two sampled poses during a transition, then applies property bindings. A binding to the same property wins.
4. Layout positions children, constraints move the rig and the mesh solver deforms the artwork. Use a nested free layer for scripted movement inside an arranged group.

The source is stored with the layer and compiled into numeric instructions when the clip is prepared. A script has a 4 KiB source limit, a 512-token limit and a nesting limit of 24 levels. There are no loops, imports, file or network operations, system APIs or retained variables. The editor checks syntax on edit and load. Select **Script → Edit → Remove** to clear it. Undo restores the source.

This is Hive's own expression language. [Rive scripts](https://rive.app/docs/scripting/getting-started), including AnimaScript and Luau, require a different runtime. Hive never executes imported Rive scripts. Native players and frame exports evaluate Hive scripts. Animated SVG, HTML and JavaScript sample them with default inputs. HTML and JavaScript also support [live rotation offsets on eligible rigs](LiveRig.md). Rive export warns and omits scripts.

Run `swift test --filter MotionScriptTests` for parser limits, key sampling, inputs, error handling and export checks.
