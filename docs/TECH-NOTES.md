# Technical notes
Checked 26 December 2026. "Verified" was read in Apple or GitHub documentation. "Reported" comes from other developers. "Proposed" is our design and untested. **No Swift has been written or run yet.**

## The key design constraint
`ObjectCaptureSession` runs the camera and its own interface through `ObjectCaptureView`. Our outline needs the live camera frames, so the proposed main path is **our own ARKit capture** feeding `PhotogrammetrySession`. Don't try to run both camera sessions at once.

## Capture and reconstruction
- Verified: `ObjectCaptureSession` is iOS 17+. Useful members: `isSupported`, `state`, `feedback`, `startDetecting()`, `resetDetection()`, `startCapturing()`, `userCompletedScanPass`, `numberOfShotsTaken`, `beginNewScanPassAfterFlip()`, `finish()`.
  https://developer.apple.com/documentation/realitykit/objectcapturesession.md
- Verified: `PhotogrammetrySample` accepts an `image` plus optional `depthDataMap`, `depthConfidenceMap`, `gravity` and **`objectMask`**. So the mask behind our outline can also be what the model is built from. `camera` is described as read-only data, so don't assume our poses can be passed in.
  https://developer.apple.com/documentation/realitykit/photogrammetrysample.md
- Verified: on-device output is limited to the `.reduced` detail level. Budget for under 50,000 triangles and about 10 MB.
- Reported, **high risk**: on iPhone 17 Pro and Pro Max under iOS 26.4.2 and 26.5, guided capture failed with `sensorFailed` and `PhotogrammetrySession` failed with cv3dapi error 4004, while an iPhone 12 Pro ran the same code. We found no fix, and no report either way for iOS 27.
  https://developer.apple.com/forums/tags/object-capture
- Reported: on iOS 26, repeated `PhotogrammetrySession` runs with 170 to 200 large photos ran out of memory. Start with fewer, smaller images and run one build at a time.
  https://developer.apple.com/forums/thread/810496
- Reported: RoomPlan crashes on iOS 27.0, 27.0.1 and 27.2, including iPhone 17 Pro, while aligning furniture to walls. Save progress and treat rooms as lower confidence.
  https://developer.apple.com/forums/topics/spatial-computing/spatial-computing-arkit

## The outline (proposed)
Verified API: `GenerateIterativeSegmentationRequest` in Vision isolates any object from a tap, using an on-device model.
https://developer.apple.com/documentation/vision/segmenting-objects-with-iterative-refinement.md

- It was introduced at WWDC 2026, so expect to need iOS 27 and Xcode 27. Confirm by compiling.
- The model downloads on first use. Check `assetStatus`, call `downloadAssets()`, and show a clear first-run state. Performing it before the download throws.
- Coordinates are normalised with the origin at the **lower left**. Flip y, and account for the camera image's rotation and crop.
- `qualityLevel`: `.fast`, `.balanced`, `.accurate`. Up to 13 points when started from a tap. A new object needs a new request and handler.
- It is written for still images. Whether it is fast enough on live frames is unknown: test 5 measures it.

Pipeline:
1. Tap: segment the current frame at `.balanced`. Take the depth inside the mask, find the main cluster, and store the object's 3D centre and bounds in world space.
2. Each update (aim for 5 to 10 per second, never queue frames): project the stored centre into the new frame and re-segment from it at `.fast`.
3. Reject a new mask if its depth or 3D centre jumps, or its area changes sharply. After about 1 s of rejections, show "lost".
4. Between updates, move the last outline using the camera pose so it doesn't lag.
5. Draw the outline in Metal: edge of the mask, 2 pt line, soft outer glow. See the outline shader in `prototype/source/stage.js`.
6. Save the mask with each captured photo at higher quality, as `objectMask`.

Fallback below iOS 27: `VNGenerateForegroundInstanceMaskRequest` (iOS 17+) finds noticeable objects, then hit-test the tap against the instance mask. It only offers objects it finds itself.

If segmentation is too slow, use LiDAR: fit the table plane, keep the depth cluster above it that contains the stored centre, and use that as the mask.

## Capture rules (proposed)
- World tracking with scene depth where supported. Lock exposure and white balance once the object is selected.
- Take a photo about every 8 to 10 degrees of movement around the object, only when motion is low and the image is sharp. Aim for 40 to 60.
- Speed warning: from measured camera movement, with a short hold so it doesn't flicker.
- Ring: camera angle around the stored centre, not elapsed time.
- Save each photo, depth, confidence, mask, gravity and pose to disk as it is taken, so an interruption doesn't lose the scan.
- Size: compare the model's bounds with the LiDAR bounds. Don't assume the model's scale is right.

## Export
USDZ comes from Apple's pipeline. For OBJ and STL, check `MDLAsset.canExportFileExtension` on the device first. GLB has no built-in exporter that we know of, so it needs our own writer. Ship only formats you've opened successfully elsewhere, and state real file sizes.

## Building without a Mac
Claude Code writes the code on Windows, GitHub builds an unsigned `.ipa`, Sideloadly signs and installs it.

- Verified: GitHub's `xcode-27` runner is generally available and includes Xcode 27.
  https://github.blog/changelog/2026-10-15-xcode-27-runner-image-generally-available
- Reported: public repositories build free; on private ones, macOS time uses the free allowance about ten times faster than Linux. Check current billing with the user before choosing.
- Generate the project from text (for example XcodeGen) so nobody has to edit an `.xcodeproj` by hand.

Starter workflow, **untested**. Replace `Scan` with the real scheme:

```yaml
name: build-ipa
on:
  workflow_dispatch:
jobs:
  build:
    runs-on: xcode-27
    timeout-minutes: 30
    steps:
      - uses: actions/checkout@v4
      - run: brew list xcodegen || brew install xcodegen
      - run: xcodegen generate
      - name: Build unsigned
        run: |
          set -o pipefail
          xcodebuild -project Scan.xcodeproj -scheme Scan -configuration Release \
            -sdk iphoneos -destination 'generic/platform=iOS' -derivedDataPath build \
            CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" build | tee build.log
      - name: Package
        run: |
          mkdir Payload
          cp -R build/Build/Products/Release-iphoneos/Scan.app Payload/
          zip -qry Scan.ipa Payload
      - uses: actions/upload-artifact@v4
        if: always()
        with:
          name: Scan
          path: |
            Scan.ipa
            build.log
```

Free-account limits: apps expire after 7 days, up to 3 sideloaded apps per device, and fewer entitlements. Don't depend on push, iCloud or raised memory limits.

`Info.plist` needs a camera reason, for example: "The camera and LiDAR scanner capture objects so the app can build 3D models. Scans stay on your phone."
