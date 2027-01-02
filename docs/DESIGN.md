# K Scan design
**Status: approved by the user on 2026-12-28.** The approved design is the demo in `design/refined/` (open `design/refined/app.html`; screen names after `#` open a screen). This file records its rules. `prototype/` and `screens/` are the older draft: ignore them for looks.

Change these rules only when the user agrees. Canvas: 402 x 874 pt (iPhone 17 Pro). Dark only, portrait only.

## Metaphor
A dark room where the only light comes from the thing you are scanning.

## Principles
- The object is the hero. True black surrounds it, and colour appears only as light on that black.
- Every number, dot and tick is measured. If something can't be measured, it isn't shown.
- Sentence case everywhere. Plain words. Buttons say what happens.
- Liquid Glass only on controls that float over content. Never glass on glass.
- One main button per screen.
- Hide what a phone can't do, or what isn't built yet.

## Type
Allowed fonts: San Francisco, through the system font. Never bundled. Tabular figures for numbers. Every size scales with the phone's text size.

| Role | Size / line | Weight | Token |
|---|---|---|---|
| Opening headline | 52 / 56 | Bold | `hero` |
| Object name | 40 / 44 | Bold | `name` |
| Large title, result title | 34 / 41 | Bold | `title` |
| Scan instruction | 28 / 34 | Bold | `cue` |
| Dialog title | 22 / 28 | Bold | `heading` |
| Row name | 20 / 24 | Semibold | `row` |
| Body | 18 / 24 | Regular | `body` |
| Button, bar title, short note | 17 / 22 | Semibold or regular | `button`, `note` |
| Row note | 16 / 20 | Regular | `caption` |
| Readout label | 14 / 17 | Semibold | `label` |

## Colour
Base tokens: background `#000000`, text `#FFFFFF`, second text `#C3CAD1`, and one tint that belongs to the scan. Text on a tint is black. Dividers are white at 18%.

| Use | Main tint | Second light |
|---|---|---|
| Ember | `#FF7A4D` | `#2EE6C8` |
| Amber | `#FFC247` | `#FF5C7A` |
| Leaf | `#4FE88F` | `#FFB52E` |
| Rose | `#FF7D9C` | `#4FE88F` |
| Lagoon | `#35E0D0` | `#FF7A4D` |
| Scanning, always | `#37F5C4` | `#FF7A4D` |

Fixed meanings: width `#FF8B7A`, height `#5FE3A1`, depth `#56DDE8`, warning and weak dots `#FFB829`, delete `#FF8578`, text over the camera `#D5DADF`. The app picks a scan's pair from the object's own colour.

## Space and shape
Base unit 2. Scale: 4, 6, 10, 14, 18, 24, 30, 44. Side margin 24. Main buttons 54 high, capsule. Round buttons 44. Option rows at least 64 high, radius 20. Sheets radius 36. Every control is at least 44 x 44.

## Components
| Component | Rules |
|---|---|
| `MainButton` | Tint fill, black text. One per screen |
| `GlassButton` | Clear glass. Role `destructive` colours the text only |
| `RoundButton` | 44 pt symbol button with a spoken label. `filled` only for New scan |
| `Readout` | Width, height, depth in their own colours above the value. Stacks at large text sizes |
| `Choice` | Sliding highlight between two to four options |
| `Backdrop` | Black, with the scan's two lights low in the corners |
| `SizeTag` | Black text on the direction's colour |

Everything else is Apple's own: `TabView`, `Menu`, `searchable`, `swipeActions`, `confirmationDialog`, `Toggle`, `Slider`, the share sheet. Icons are SF Symbols.

## Motion
Follow `design/refined/NOTES.md`, "Smoother movement". Default spring: 0.5 s, no bounce. Models follow the finger and coast to a stop. Vibration on lock, when a scan pauses for a warning, and when a model is ready. With Reduce Motion, use fades only, with no idle turning or coasting.

## Accessibility
Contrast at least 4.5:1, or 3:1 at 18 pt bold and larger. Warnings use a symbol and words as well as colour. Anything done by dragging also works with VoiceOver's adjust gesture or a button. Layouts survive the largest text size by scrolling. Never close a result automatically.

## Where the app must differ from the demo
The demo's numbers are samples. The real app follows these rules.

| Demo | App |
|---|---|
| "45% scanned" | "45% of the way round": the share of the 40 ring ticks with a saved photo. Nobody can know the share of unseen surface |
| Sizes settle to "Within 3 mm" during a scan | Stays "About" during the scan, because the laser sensor is only good to about 1 cm. The finished model's size replaces it |
| Whole object found automatically | The user checks the outline and uses Fix outline. An automatic "Part is missing" comes only after the phone test |
| Seconds left while building | Apple's own estimate, or none |
| GLB, OBJ, STL | Hidden until each has been written and opened elsewhere. USDZ goes straight to the share sheet |
| Room, Large item, Spaces | Hidden until they work |
| Trim, Repair, Match to a ruler, Enhance scan, close-up round | Designed and approved, not built yet. Hidden until then |
