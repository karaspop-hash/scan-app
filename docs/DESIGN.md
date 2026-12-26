# Design specification
Source of truth: `prototype/index.html` and `screens/`. Canvas: 402 x 874 pt (iPhone 17 Pro). Dark only.

## Principles
- The object is the hero. Black surrounds it; the interface is type, hairlines and square controls.
- **Colour carries meaning.** Ice blue is the scanner, amber is a warning, red is discard. Nothing else is coloured.
- Every number on screen is measured. No decorative data, fake code or invented readouts.
- Left-aligned text. Capitals for titles and buttons only; sentence case for everything else. Store strings in sentence case and capitalise in the view, so VoiceOver reads them normally.
- Square corners everywhere. No glass, gradients on controls, or drop shadows.

## Tokens
| Token | Value | Use |
|---|---|---|
| `bg` | #000000 | All backgrounds |
| `text` | #FFFFFF | Primary text, primary button fill |
| `textSecondary` | #C3CAD1 | Supporting text on black |
| `textOnCamera` | #D5DADF | Supporting text over camera |
| `label` | #AEB6BE | Readout labels, unselected tabs |
| `line` | white 28% | List dividers |
| `lineStrong` | white 34 to 40% | Readout rule, square buttons |
| `lineButton` | white 62% | Secondary button outline |
| `scanner` | #7FEDFF | Outline, active mark on the ring, focus |
| `warning` | #FFB829 | Slow-down state, gap highlights |
| `destructive` | #FF9A8F | Discard and stop |

Points and depth blend white to ice (#80E6FF) to steel (#4780B8) with distance.

Spacing: 24 side margins, 44 bottom margin above the home indicator, 68 top of the header row (keep clear of the Dynamic Island; use the safe area in code). Controls: 44 x 44 square buttons, 56 high main buttons, 64 to 68 high rows, 10 between stacked buttons.

## Type: Barlow
Scale with Dynamic Type using `relativeTo:`. Tabular figures for numbers.

| Role | Size / line | Weight |
|---|---|---|
| Opening headline | 58 / 54, caps | SemiBold |
| Object name | 44 / 44, caps | SemiBold |
| Result title | 40 / 40, caps | SemiBold |
| Scan instruction | 30 / 31, caps | SemiBold |
| Screen title | 19 to 22, caps | SemiBold |
| Readout value | 24 / 28 | Medium |
| Button | 18 / 22, caps, +0.7 tracking | SemiBold |
| Body | 17 to 19 / 22 to 25 | Regular |
| Row note | 16 / 20 | Regular |
| Readout label | 14 / 17 | Regular |
| Tab label | 13 / 15 | SemiBold |

The TTFs in `fonts/` contain Latin characters only. Get the full family from Google Fonts before adding other languages.

## Components
- **Main button:** white fill, black text. One per screen.
- **Secondary button:** black 50% fill, 1 pt outline. Pressed: 60% opacity. Disabled: 45%.
- **Square button:** 44 pt, 1 pt outline. The + (new scan) version is solid white.
- **Readout strip:** a top rule, then three equal columns with label above value.
- **List row:** hairline dividers. Selected: white fill, black text, tick.
- **Segmented control:** outlined, equal widths. Selected: white fill, black text.
- **Bottom bar:** black 82%, top hairline. Selected item has a 2 pt white line above it.
- **Alert:** black panel, 1 pt outline, the safe choice first.
- Icons: SF Symbols, regular weight. For View in room use Apple's `arkit` symbol, unaltered.

## Screens and copy
**1. Welcome** `01`. "Hold anything, forever." / "Walk around it once. Keep it in 3D, at its true size." / Start scanning. A band of light with a dot pattern sweeps a dark object. Shown once.

**2. Library** `02`. The object stands on a grid. Name, then Width, Height, Depth. Three index lines (tap or swipe to change). "Open model". Tabs: Library, Spaces. + starts a scan.
- Empty: "No scans yet" / "Scan something on a table to get started." / New scan.
- More than about 7 scans: replace the index lines with a count and add a list view.
- Long names: up to two lines, then truncate.

**3. New scan** `03`. Object / "Anything that fits on a table". Room / "Walls, furniture, and a floor plan". Large item / "Furniture, bikes, and sculpture". A tip changes with the choice:
- Object: "You'll need good light and space to walk all the way around it."
- Room: "Turn on the lights and clear a path along the walls."
- Large item: "You'll need good light and about a metre of space on every side."
Hide Room and Large item until they work. Ask for camera permission after Continue, not at launch.

**4. Scan** `04` to `09`. Camera shown in monochrome so the outline stands out. Readouts: Captured, Angle, Distance.

| State | Title | Note | Button |
|---|---|---|---|
| First use | Getting ready | Downloading the tool that finds objects. | disabled |
| Nothing selected | Tap what you want to scan | The outline shows exactly what will be scanned. | disabled |
| Tracing | Tracing the outline | Hold your phone steady. | disabled |
| Locked | Locked on | Only the outlined object will be scanned. Tap another to switch. | Start scan |
| Scanning | Move slowly to the left | Keep the outline tight around the object. | Pause |
| Too fast (amber, symbol) | Try moving your phone more slowly | The outline is slipping. | Pause |
| Too dark (amber, symbol) | Add more light | The camera can't see enough detail. | Pause |
| Lost (amber, symbol) | Object lost | Point at it again, then tap it. | Continue, disabled until reselected |
| Paused | Paused | Continue from the bright mark on the ring. | Continue |
| Complete | Capture complete | Checking your scan. | disabled |

"First use", "Nothing selected", "Too dark" and "Lost" aren't in the prototype; use the same layout. The prototype selects the nearest object automatically. In the app, do that only when it's confident, otherwise wait for a tap. The left/right instruction must match the direction the person is really moving.

Close asks first once anything is captured: "Discard this scan?" / "You'll lose what you've captured so far." / Keep scanning / Discard. Top right: Start over.

**5. Review** `10`. Gaps shown in amber on the object. "Almost complete" / "Two small gaps on the front may look blurry." / Fill the gaps / Build anyway. Without gaps: "Every side captured" / "Your scan is ready to become a model." / Build model. Use the real number and position of gaps.

**6. Build** `11`. Points gather into the model from the bottom up. "Building your model", progress bar, "About 4 seconds left" (real estimate; expect minutes). Cancel asks: "Stop building?" / "Your scan is kept, but the model will start again from the beginning." / Keep building / Stop. Done: "Your model is ready" / "Saved to your library" / View model. Don't move on automatically.
- Failed: "This one didn't build" / "Your photos are saved. Try again, or scan with more light." / Try again / Back to library.

**7. Studio** `12` to `15`. Back, name, View in room, Export. Tools:
- Light: drag the light to relight the model.
- Material: Colour, Clay, Wireframe, Glass.
- Measure: white tags with thin dimension lines. "Each small square on the grid is 1 cm."
- Crop: "Trim base" slider removes the table from the bottom up.

**8. View in room** `16`. Real camera, in colour. "Drag to move. Use two fingers to rotate." disappears after the first drag. Rotate left and Rotate right buttons, Reset at the top. Never allow scaling: it's true size.

**9. Export** `17`. Sheet, swipe down or Close. USDZ "View in AR on iPhone and iPad", GLB "Websites and games", OBJ "Edit in most 3D apps", STL "3D printing, without colour". Button: "Share USDZ", which opens the system share sheet.

**10. Spaces** `18`, `19`. Room as a miniature with Length, Width, Ceiling. 3D model / Floor plan tilts the same model to top-down.

## The outline
- 2 pt ice line hugging the real silhouette, with a soft glow of about 11 pt outside it. No box or corner brackets.
- Selecting: draws clockwise around the object in about 1.2 s with a bright leading point, then a quick fill flash that fades over about 0.5 s, plus a firm haptic.
- Switching object: the old outline goes and the new one draws.
- Too fast: amber, broken into moving dashes. Lost: fades out.
- LiDAR dots: a faint 7 pt grid across the view with a pulse travelling away from the phone.
- When scanning starts, everything except the object dims. The prototype dissolves the other objects; with a real camera, darken outside the mask instead.
- Captured surface: settling points that stay faintly visible.
- Ring: 120 ticks lying flat around the object, every tenth longer. Done is white, remaining is 30% white, current is ice.

## Motion
- The object never cuts between screens. It moves, turns and scales with an interruptible spring (response about 0.5 s, damping about 0.86).
- Text and controls fade: out in 0.16 s, in over 0.3 s. No slides or bounces, except the export sheet (0.42 s).
- Turning a model follows the finger and coasts to a stop.
- Haptics: firm on lock, light tick every tenth of the ring, warning when too fast, firm when the model is ready.
- Reduce Motion: no sweep, coasting or idle turning; the outline appears complete; screens cross-fade.

## Accessibility
- Text contrast at least 4.5:1, or 3:1 at 18 pt and larger. Over the camera, keep the dark gradient behind text.
- Warnings use a symbol and words as well as colour, and are announced by VoiceOver.
- Anything done by dragging also has a button or an adjustable action (turn, move light, trim, change scan).
- Layouts must survive large text: readouts stack vertically and the lower panel scrolls.
- Never auto-dismiss a result.
- Support Increase Contrast: solid white outlines and black fills.
