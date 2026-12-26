# Scan: an iPhone LiDAR scanner

Point the phone at an object, see an outline lock onto exactly that object, walk around it, and get a 3D model at its true size. Similar in purpose to Polycam. "Scan" is a placeholder name.

## Who you're working with
- Not a professional developer. Explain in plain words; give exact clicks for anything they do by hand.
- Windows PC, **no Mac**. Phone: iPhone 17 Pro. Free Apple account, app is sideloaded.
- They care a lot about how it looks and feels. The approved design is `prototype/index.html`.

## Files
- `docs/BUILD-PLAN.md`: phases, decision table, acceptance checks. Work in this order.
- `docs/TECH-NOTES.md`: verified API facts, risks, and the cloud build recipe.
- `docs/DESIGN.md`: tokens, components, every screen, exact copy, motion, accessibility.
- `prototype/index.html`: working prototype. Append `#library`, `#choose`, `#scan`, `#review`, `#build`, `#studio`, `#room`, `#spaces` or `#export` to open a screen.
- `prototype/source/`: `Main.dc.html` (layout, copy, state logic) and `stage.js` (3D scene, shaders). Reference only; do not ship web code or wrap it in a web view.
- `screens/`: a still of every screen. `fonts/`: Barlow, licensed under the OFL.

## Rules
1. **Phase 0 first.** The riskiest thing is whether Apple's capture and reconstruction work on this phone. Don't build screens before that is answered.
2. Native Swift and SwiftUI. Metal for the outline and points, RealityKit for viewing models. No third-party packages without asking.
3. Never fake a result in the app. The prototype's camera, sizes, distances and file sizes are samples; the real app shows measured values or nothing.
4. Match the approved look. Where the design and an Apple platform rule conflict on behaviour, follow Apple; on appearance, follow the design.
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
| _pending_ | Capture path A, B or C | Set after Phase 0 |
