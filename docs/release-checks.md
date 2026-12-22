# Release checks (opt-in)

Two scripts for checking a paid iOS release build from source. Both are
unsigned, need macOS with **Xcode 26 or newer** (and the iOS 26+ SDK), and
upload nothing. They are not part of the regular CI workflow.

Run on a Mac:

```
bash tools/verify-release-archive.sh   # unsigned Release archive + privacy manifest check
bash tools/listing-capture.sh          # native 1320x2868 simulator captures
```

In GitHub: Actions > "Release check (opt-in)" > Run workflow
(`.github/workflows/release-check.yml`, `workflow_dispatch` only).

## What they check

`verify-release-archive.sh` runs `xcodebuild archive` for `generic/platform=iOS`
with `CODE_SIGNING_ALLOWED=NO`, then reads the `.app` inside the `.xcarchive`:
`PrivacyInfo.xcprivacy` must be at the bundle root with tracking `false`, no
tracking domains, no collected data types, and exactly one accessed-API entry,
`NSPrivacyAccessedAPICategoryUserDefaults` with the single reason `CA92.1`. It
also checks `MinimumOSVersion` is `16.0` and the bundle id.

`listing-capture.sh` boots a simulator and runs only
`CrosstalkTests/ListingCaptureTests` (skipped in normal runs). That test shows
each screen full-screen in the running app and waits while the script takes a
real `xcrun simctl io <udid> screenshot`. Every PNG must be exactly 1320 x 2868
or the script fails; nothing is resized. Results go to
`build/listing-captures/shots/`. The status bar is overridden to 9:41 for the
run and cleared afterwards.

The screen list lives in two places that must match: `SCREENS` in the script and
`testPresentListingScreens` in `CrosstalkTests/ListingCaptureTests.swift`.

## Fails loudly when

Xcode is older than 26, the iphoneos / iphonesimulator SDK is older than 26, no
suitable iPhone simulator exists on an iOS 26+ runtime, a screenshot has the wrong
size, the test does not run and pass, or the privacy manifest differs.

## Options

`DEVICE_UDID` or `DEVICE_NAME` choose the simulator (default: "iPhone 17 Pro
Max", then "iPhone 16 Pro Max"). The size check, not the name, decides whether a
device is acceptable. `DEVELOPER_DIR` selects an Xcode.

## Output and GitHub runner

Both scripts require a new output directory and leave pre-existing paths alone.
Use a new directory argument on reruns. The capture test and `simctl` share an
absolute handshake path and run against the same simulator without XCTest
parallel cloning.

The workflow selects Xcode 26.3 explicitly from the GitHub `macos-15` image, as
listed in the [runner image manifest](https://github.com/actions/runner-images/blob/main/images/macos/macos-15-Readme.md).
`developer_dir` can override the selected installed Xcode; the scripts still
verify both SDKs. The exact archive and capture commands need a green Xcode
smoke run before relying on them for release.
