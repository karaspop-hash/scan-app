# K Scan: an iPhone LiDAR scanner

Point the phone at an object, see an outline lock onto exactly that object, walk around it, and get a 3D model at its true size. Similar in purpose to Polycam. The older files call it "Scan".

## Who you're working with
- Not a professional developer. Explain in plain words; give exact clicks for anything they do by hand.
- Windows PC, **no Mac**. Phone: iPhone 17 Pro. Free Apple account, app is sideloaded.
- They care a lot about how it looks and feels. **The design in `design/refined/` was approved on 2026-12-28.** Before building or changing UI, read `docs/DESIGN.md`.

## Files
- `docs/BUILD-PLAN.md`: phases, decision table, acceptance checks. Work in this order.
- `docs/TECH-NOTES.md`: verified API facts, risks, and the cloud build recipe.
- `docs/DESIGN.md`: the approved design's rules, and where the real app must differ from the demo.
- `design/refined/`: the approved design. `app.html` is the demo, `Main.dc.html` has the exact copy, `NOTES.md` explains each choice.
- `KScan/`: the real app. `KScanTests/`: checks that run in the cloud. `DeviceTest/`: the plain phone test app.
- `prototype/index.html`: older draft, replaced by `design/refined/`. Append `#library`, `#choose`, `#scan`, `#review`, `#build`, `#studio`, `#room`, `#spaces` or `#export` to open a screen.
- `prototype/source/`: `Main.dc.html` (layout, copy, state logic) and `stage.js` (3D scene, shaders). Reference only; do not ship web code or wrap it in a web view.
- `screens/`: stills of the older draft. `fonts/`: Barlow, licensed under the OFL.

## Rules
1. **Design first, by the user's choice (2026-12-27).** Phase 0, the phone test, still comes before relying on Apple's capture and reconstruction: that is the riskiest part.
2. Native Swift and SwiftUI. Metal for the outline and points, RealityKit for viewing models. No third-party packages without asking.
3. Never fake a result in the app. The prototype's camera, sizes, distances and file sizes are samples; the real app shows measured values or nothing.
4. Once the user approves a design, match it. Where the design and an Apple platform rule conflict on behaviour, follow Apple; on appearance, follow the design.
5. You can't run the app. Each build must keep an in-app log the user can copy. After a cloud build passes, say "it builds", not "it works".
6. Batch changes before each cloud build: builds take minutes and may use a limited allowance.
7. Check API details against Apple's current docs. Adding `.md` to a developer.apple.com documentation URL returns readable text.
8. Scans stay on the phone. No accounts, analytics or uploads.
9. Never ask for or store Apple or GitHub passwords.
10. On a feature the device doesn't support, hide it instead of showing an error.

## Decisions
| Date | Decision | Why |
|---|---|---|
| 2026-12-26 | Custom look: black, monochrome, Barlow. No Liquid Glass | The user asked for a SpaceX / defence-tech feel |
| 2026-12-26 | Outline must show exactly what is being scanned, and tapping switches object | The user's key request |
| 2026-12-26 | Objects first, rooms after | Smallest useful app |
| 2026-12-27 | Finish the design and features before installing on the phone | The user's choice. Risk accepted: scan, review and build screens may need rework if Phase 0 fails |
| 2026-12-27 | The prototype, `docs/DESIGN.md` and `screens/` are drafts, not approved | The user said they are demos that need improvements |
| 2026-12-28 | Keep the original black look and refine it. Workbench, Museum and Sticker book were rejected | The user prefers the original with modifications and touch-ups. The refined version still needs approval |
| 2026-12-28 | Use Liquid Glass and Apple's San Francisco font. Replaces the 2026-12-26 "No Liquid Glass" and Barlow choices; the black, monochrome look stays | The user asked for both. The design still needs approval |
| 2026-12-28 | The app is called K Scan. Icon: "Dots to solid", `design/refined/icons/dots.svg` | The user's choice. The screen design still needs approval |
| 2026-12-28 | True black backgrounds with colour as light on the black: two lights per scan, depth colours, no blue wash. Replaces "monochrome"; see `design/refined/NOTES.md` | The user asked for more colour, then rejected a blue version and wanted the black back with colour in it. It still needs approval |
| 2026-12-28 | Precision comes first: whole-object check, live sizes while scanning, a close-up round, two-point measuring, ruler matching, and repair of missing pieces. See `docs/TECH-NOTES.md` for limits | The user wants an accurate, detailed scanner. The demo design of these still needs approval |
| 2026-12-28 | Scan dots and the ring show only what was really captured, like Face ID setup. No decorative scanning effects | The user's request |
| 2026-12-28 | Enhance scan: scan a saved object again to improve its model. The old model is kept until the new one works, and it can be undone | The user's request. The demo design still needs approval |
| 2026-12-28 | **Design approved.** Real app work starts before the phone test | The user's choice. Capture and building are still unproven on the phone |
| 2026-12-28 | The app is written for path A (our own capture), kept apart from the screens | Path A is the only one with our outline. If Phase 0 fails, only the `Capture` and `Build` folders change |
| _pending_ | Capture path A, B or C confirmed | Set after Phase 0 |
