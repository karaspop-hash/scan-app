**The user approved this design on 2026-12-28.** Lines below that say "not approved" are history.

# Apple's guidelines, applied (2026-12-28)
Source: developer.apple.com/design/human-interface-guidelines. The black look stays by the user's choice.

| Apple's guidance | Change |
|---|---|
| Tab bars navigate, they don't hold actions | Studio tools no longer look like tabs; the chosen tool is a filled square |
| Keep the tab bar visible within a section | All scans keeps it |
| Put extra actions in a More menu | Rename and Delete open as a menu from the button |
| Use an action sheet for choices about a deliberate action | Discard, Stop and Delete rise from the bottom, destructive choice first, then "Cancel" |
| Search at the bottom if there's room; search as people type | Search sits above the tab bar, with a clear button |
| Use a large title to keep people oriented | 34 pt titles on Library, All scans, Spaces and Settings |
| Tips in context, never a required tutorial | Tips no longer block the first scan; they're behind "?" and in Settings |
| Labels say what happens | "Start scanning" now opens New scan |
| In 3D, prefer 3D hints | A light runs ahead on the ring to show which way to walk |
| Switches in list rows | Vibration is a switch |
| Show a slider's value | Trim shows how much is removed |
| Controls 44 x 44 pt; text 11 pt or more, 17 pt by default | Measured in the prototype |
| Say why something can't be done and how to fix it | New "Camera is off" screen |

For the real app: use system swipe actions, edge-swipe back, the system share sheet and `confirmationDialog`; support Dynamic Type, VoiceOver, Reduce Motion and Increase Contrast; default units to the iPhone's region; ask for the camera only after Continue.

## Liquid Glass and San Francisco (2026-12-28, the user's request)
- Glass only on controls that float above content: buttons, tab bar, studio tools, menus, search, sheets and dialogs. Lists, text and models have none. Controls inside a glass sheet use a plain fill, never glass on glass.
- The main action on a screen is tinted white. Everything else is clear glass.
- Text is San Francisco in sentence case. On Windows the preview falls back to Segoe UI, because San Francisco only comes with Apple devices.
- The preview imitates glass with blur and edge highlights. It doesn't bend light the way the real material does.
- Real app: `.buttonStyle(.glass)`, `.buttonStyle(.glassProminent)`, `GlassEffectContainer`, `.glassEffect()`, standard `TabView`, `Menu`, `.searchable` and sheets, and the system font (never bundled). These follow Reduce Transparency and Increase Contrast by themselves.
- `before-glass.html` is the previous version, for comparison.

## Flip rounds, finish, rooms and larger text (2026-12-28, the user's request)

Not approved yet. `before-flip.html` is the version from before this round.

| Part | In the demo | In the real app |
|---|---|---|
| Two rounds | Round 1, flip screen, round 2. "Skip the bottom" is allowed, and review then says what is missing | `ObjectCaptureSession.beginNewScanPassAfterFlip()` joins both rounds |
| Too plain to flip | Asks for a lower round without moving the object | `Feedback.objectNotFlippable`, then `beginNewScanPass()` |
| Unscanned sides | Stay dark on the object | Needs our own drawing from the capture's coverage. Prove it in Phase 0 |
| Percent captured | Sample number | Apple may not give an exact percentage. Hide it if it can't be measured |
| Lock-on | Outline closes, tick, short vibration | Haptic on the same frame the outline closes. Browsers on iPhone don't vibrate |
| Finish | Dots snap together, one turn, then true size | Only after the model is really built. Sizes come from the model |
| Picture to model | List picture grows into the 3D model | Matched geometry or a zoom transition |
| Rooms | Walls and items counted, floor plan fills in | RoomPlan. It reports walls and items but no percentage, so none is shown |
| Larger text | `?big` in the address, or the checkbox on the comparison page | Follow the phone's own text size. No switch inside the app |

Reduced motion skips the picture movement and the finish animation.
"Large item" still shows the film camera in the demo.
The user chose the name **K Scan** and the "Dots to solid" icon (`icons/dots.svg`) on 2026-12-28. Both are on the welcome screen and `icon.html`. The other two icons are kept as unused drafts.

## Smoother movement (2026-12-28, the user's request)

The user said "The design is good" and asked for smoother transitions. `before-motion.html` is the version from before this round.

| Moment | What happens | In the real app |
|---|---|---|
| Changing screens | Old words leave quickly as new ones arrive, moving forward or back. Buttons that stay in place never blink | `matchedGeometryEffect`, `navigationTransition(.zoom)` |
| Picking an option | The highlight slides to it (tabs, tools, file types, scan types) | `GlassEffectContainer` with `glassEffectID` |
| Library | The objects follow the finger. A flick goes to the next one, a short slow drag returns | `ScrollView` with paging, or a spring that keeps the finger's speed |
| Object to room | One melts into the other. Entering a room crossfades, never through a wall | Crossfade between RealityKit views |
| Camera, light, size | Everything glides without overshooting and can be interrupted | `.spring(duration:bounce:)` with bounce 0 |
| Words that change in place | Soften in. Counting numbers are left alone | `.contentTransition` |
| Sort and delete | Rows slide to their new places | `List` animation |
| Export sheet | Slides fully away. A quick flick closes it | System sheet |

Main curve `cubic-bezier(.32,.72,0,1)`. Screen changes take about half a second, small ones less. Reduced motion uses fades only.

## More colour, first try (2026-12-28, replaced by the next section)

The user asked for more colour and a more vibrant look. This replaces the monochrome rule; the black base, layout, glass and movement stay. `before-color.html` is the version before.

Three rules, so colour always means something:

1. **Every scan has its own colour.** It lights the backdrop and floor, and fills the main button and the picked option. Film camera `#37C3FF`, carafe `#FF8F4D`, speaker `#3FE39A`, large item `#FF7D9C`, rooms `#FFCB45`. In the real app, pick the nearest of these five from the scan's own photos.
2. **Near is warm, far is cool.** Scanned dots, the welcome sweep and the room scan use depth colours: red, yellow, green, aqua, blue. The app must use real LiDAR depth for this.
3. **Each direction has a colour.** Width `#FF8B7A`, height `#5FE3A1`, depth `#6CC7FF`, always with its label or number too.

Fixed meanings: the scanning outline is always aqua `#2FE0FF`, warnings amber `#FFB829`, delete `#FF8578`. Text on coloured fills is black. The surroundings turn blue while scanning so the target stands out in full colour.
The sample objects were recoloured (they are only samples), and the icon has the same shape with depth colours.

## Colour in the black (2026-12-28, the user's request)

The user didn't want the blue wash: "I like the black from before, but make it integrate colors with the black, not just black." Backgrounds are true black again and colour appears only as light on it. `before-color.html` is the plain black version, `before-black.html` the blue one.

- **Two lights per scan.** Each object is lit from the left and right in two colours. The first also fills the main button and picked option. Film camera `#FF7A4D` + `#2EE6C8`, carafe `#FFC247` + `#FF5C7A`, speaker `#4FE88F` + `#FFB52E`, large item `#FF7D9C` + `#4FE88F`, rooms `#35E0D0` + `#FF7A4D`.
- **Light under the glass.** The same two colours glow from the bottom edge, behind the glass bars.
- **Depth colours on black.** The floor grid, scanned dots and room scan go from warm (near) to cool (far). Rooms are drawn as coloured dots on black.
- **Scanning.** Surroundings stay dark and neutral, the target is in full colour. Outline and buttons are mint `#37F5C4`.
- **Directions.** Width `#FF8B7A`, height `#5FE3A1`, depth `#56DDE8`.
- Warnings `#FFB829` and delete `#FF8578` are unchanged. Text on coloured fills is black.

## Precision features (2026-12-28, the user's request)

The user wants accurate measurements, the whole object detected and not just a part, every fine detail, and sizes appearing during the scan. They also liked repairing broken parts. All sizes, margins and the missing piece in the demo are samples.

- **Whole-object check.** The outline finds one part, then grows to the whole object. If something looks left out it says "Part is missing" (`#part`). "Fix outline" adds or removes a part by tapping (`#fix`).
- **Live sizes.** Width, height and depth sit on the object while scanning, starting as "About" and settling, with a margin such as "Within 3 mm".
- **Close-up round.** An optional third round, nearer the object (`#close`).
- **Two points.** Measures between any two taps on the model (`#points`).
- **Match to a ruler.** Typing the real width corrects every size; more than 15% off is refused (`#ruler`).
- **Repair.** Copies the good side into a missing piece, marked with dots as a guess (`#repair`, on the carafe).

## Dots show what was really scanned (2026-12-28, the user's request)

"I want the dots to show what is actually getting scanned", like Face ID setup. Nothing is on a timer any more, and the decorative dot sweep is gone.

- Every 9 degrees around the object the demo takes a view. It draws the object's depth from there and adds dots only to surface that faces the camera with nothing in front.
- Yellow is seen once or twice. Green is seen from three or more places. The percentage is the share of the surface that is green.
- Each tick on the ring lights when a view was taken from that side. A round ends when all are lit.
- Drag during a scan to walk round yourself. Left-out parts, hidden parts and the underside get no dots.
- Close-ups add extra dots. Room dots appear only on walls the phone has pointed at.
- "Bottom not scanned" tips the object back to show the missing area.

## Enhance scan (2026-12-28, the user's request)

Scan a saved object again so its model gets better.

- Opens from the button on a model, or from the three-dot menu.
- "Make it better" turns the model to its weak side. Yellow spots are weak, green are well scanned, and the percentage is counted from those dots.
- The second scan is a close-up round. It starts from the first scan's dots, so yellow turns green and new detail dots appear.
- The result shows the counted change, such as 70% to 96%. The model then says how many scans it was made from.
- Start over, Close and Discard never change the saved model. "Undo scan 2" in the menu goes back.
- The samples pretend the first scan rushed past the back. The real app must show real weak spots.
- Yellow now covers one or two views everywhere, so the colour always matches the percentage.
