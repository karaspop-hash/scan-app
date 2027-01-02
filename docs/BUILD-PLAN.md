# Build plan

## Status (2026-12-28)
The design is approved, and by the user's choice the real app was started before Phase 0. `KScan/` holds a first version of phases 1 to 3 for objects, **written but not yet compiled or run on a phone**. Nothing below counts as passed until it has been tried on the phone.

| In the first version | Not built yet, and hidden in the app |
|---|---|
| Tap to outline, Fix outline, live ring, dots and rough sizes | Automatic "Part is missing" check |
| Two rounds with a flip, start over, review | Close-up round, Enhance scan |
| Building on the phone, with a retry if it fails | Trim, Repair, Match to a ruler |
| Library, All scans, search, sort, rename, delete | GLB, OBJ and STL files |
| Light, material, whole-object and two-point measuring | Room, Large item, Spaces |
| View in room at true size, share USDZ | Picture-to-model zoom, build animation |

## Phase 0: device test app (still needed before relying on the scanner)
A plain, unstyled app with one button per test and a **Copy log** button. Every test logs start, result, duration, error domain and code. A crash must not lose the log: write each line to disk immediately and offer the previous log on relaunch.

| # | Test | Pass means |
|---|---|---|
| 0 | Show device identifier, iOS version, free storage, thermal state | Values appear |
| 1 | `ObjectCaptureSession.isSupported` and `PhotogrammetrySession.isSupported` | Both true |
| 2 | Apple's guided capture with `ObjectCaptureSession` and `ObjectCaptureView`: detect, capture for 60 s | 20+ shots, no `sensorFailed` |
| 3 | Our own ARKit capture: world tracking with scene depth, save a photo, depth, camera pose and gravity about every 10 degrees | 30+ frames saved with depth |
| 4 | `PhotogrammetrySession` on the photos from test 3 (and from test 2 if it passed), detail `.reduced` | A USDZ opens in Quick Look |
| 5 | Tap to select on a live frame with `GenerateIterativeSegmentationRequest`, drawing the mask. Log time per frame at `.fast` and `.balanced` | Correct object, with timings |
| 6 | RoomPlan scan of one room | A room model exports |
| 7 | Export the test 3 photos as a zip through the share sheet | Zip opens on the PC |

Tests must be independent: one failing must not block another. Fully stop one camera session before starting the next.

### Decision table
| Result | Path |
|---|---|
| 3, 4 and 5 pass | **A.** Our ARKit capture with the custom outline, model built on the phone. Preferred |
| 3 and 5 pass, 4 fails | **B.** Same capture and outline, photos sent to the Windows PC to build. Ask the user before choosing PC software |
| 3 or 5 fails, 2 and 4 pass | **C.** Apple's guided capture. Its own box and dial replace most of our outline. Tell the user what is lost |
| 2, 3 and 4 all fail | Stop. Try the latest iOS, then raw LiDAR mesh as a lower-quality fallback. Discuss first |

## Phase 1: the outline
Camera, tap to select, live outline, on real objects. This is the feature the user cares about most, so prove it alone before any other screen.

Accept when, on a mug, a shoe and a camera on a table with other things nearby:
- The first outline appears within 1.5 s of a tap, and tapping another object switches to it.
- It stays on the same object for a full slow walk around it.
- If it loses the object it says so and offers to select again. It never silently jumps to something else.
- The preview stays smooth. The mask may update more slowly than the camera.

## Phase 2: capture to model
Ring progress, slow-down warning, pause, start over, gap check, building, and saving to the library.

Accept when three different objects produce recognisable models with correct size: within 5% of a ruler on the longest side. If the error is larger, show it to the user rather than hiding it.

### Precision, part of phases 1 to 3 (added 2026-12-28)
Designed in `design/refined/`, details in `docs/TECH-NOTES.md`. Accept when:
- Phase 1: the outline covers the whole object, or says a part is missing, on objects with handles, lids and straps.
- Phase 2: sizes appear during the scan, and the real error stays inside the margin shown on 10 objects measured with a ruler or calipers.
- Phase 2: the close-up round gives visibly better detail than two rounds. If it doesn't, remove it.
- Phase 3: two-point measuring and ruler matching work. Repair comes last, for symmetrical objects only.

## Phase 3: the app
Library, New scan, Studio (light, material, measure, trim), Export, and the final look on every screen. Match the approved design (`docs/DESIGN.md`).

Accept when every flow in `docs/DESIGN.md` works, scans survive a restart, and VoiceOver, larger text and Reduce Motion have each been tried.

## Phase 4: true-size AR and rooms
View in room, then Spaces using RoomPlan.

## Later, only if asked
Live Activity while building, higher detail through the PC, app icon and final name, App Store release (paid account).

## Hardest parts, in order
1. Reconstruction on the iPhone 17 Pro (known reports of failure).
2. Keeping the outline on one object as the view changes completely.
3. Shiny, transparent, very dark, very thin or featureless objects. Tell people before they scan.
4. Gap detection. Start simple: angle ranges with too few sharp frames. Only claim gaps you measured.
