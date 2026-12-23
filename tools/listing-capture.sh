#!/bin/bash
# Opt-in App Store listing capture. Takes genuine simulator screenshots
# (`xcrun simctl io <udid> screenshot`) of the real app screens at the native
# resolution of a 6.9-inch iPhone simulator, and refuses anything that is not
# exactly 1320 x 2868. Nothing is resized, signed, or uploaded.
#
# How it works: the unsigned `xcodebuild test` runs only
# CrosstalkTests/ListingCaptureTests, which shows each screen full-screen in the
# running app and waits. This script screenshots it, then lets it continue.
# See docs/release-checks.md.
#
# Usage: tools/listing-capture.sh [output-dir]      (default: build/listing-captures)
#
# Environment (all optional):
#   DEVICE_UDID        use this exact simulator (must be an available iPhone on an iOS >= 26 runtime)
#   DEVICE_NAME        exact device name to pick when DEVICE_UDID is unset
#                      (default: try "iPhone 17 Pro Max", then "iPhone 16 Pro Max")
#   EXPECT_WIDTH/HEIGHT  default 1320 / 2868
#   SCREEN_TIMEOUT     seconds to wait for each screen (default 180)
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$here/.." && pwd)
# shellcheck source=tools/release-common.sh
. "$here/release-common.sh"

out=${1:-$repo/build/listing-captures}
EXPECT_WIDTH=${EXPECT_WIDTH:-1320}
EXPECT_HEIGHT=${EXPECT_HEIGHT:-2868}
SCREEN_TIMEOUT=${SCREEN_TIMEOUT:-180}

# Keep in sync with ListingCaptureTests.testPresentListingScreens (same order).
SCREENS="01-home 02-themes 03-setup 04-reveal 05-card-word 06-card-echo 07-hint 08-who-said-it 09-results 10-settings 11-stats"

require_toolchain iphonesimulator
require_tool python3
require_tool sips

# --- Pick the simulator at run time --------------------------------------
pick_device() {
  xcrun simctl list devices available -j | python3 -I -c '
import json, os, re, sys
devices = json.load(sys.stdin)["devices"]
want_udid = os.environ.get("DEVICE_UDID", "")
want_names = [os.environ["DEVICE_NAME"]] if os.environ.get("DEVICE_NAME") else ["iPhone 17 Pro Max", "iPhone 16 Pro Max"]
def ver(rt):
    m = re.search(r"iOS-([\d-]+)$", rt)
    return tuple(int(p) for p in m.group(1).split("-")) if m else None
cands = []
for rt, devs in devices.items():
    v = ver(rt)
    if not v or v[0] < 26:
        continue
    for d in devs:
        if not d["name"].startswith("iPhone"):
            continue
        if want_udid:
            if d["udid"] == want_udid:
                cands.append((0, v, d["udid"], d["name"]))
        elif d["name"] in want_names:
            cands.append((want_names.index(d["name"]), v, d["udid"], d["name"]))
if not cands:
    sys.exit(1)
cands.sort(key=lambda c: (c[0], tuple(-x for x in c[1])))
rank, v, udid, name = cands[0]
print("%s|%s|%s" % (udid, name, ".".join(str(x) for x in v)))
'
}

picked=$(pick_device) || {
  echo "Available iPhone simulators:" >&2
  xcrun simctl list devices available | grep -i iphone >&2 || echo "  (none)" >&2
  fail "no available 6.9-inch iPhone simulator on an iOS >= 26 runtime. Install the iOS 26+ simulator runtime and create the device, or set DEVICE_UDID / DEVICE_NAME."
}
udid=${picked%%|*}; rest=${picked#*|}
name=${rest%%|*}; runtime=${rest#*|}
echo "Simulator: $name (iOS $runtime) $udid"

# --- Prepare -----------------------------------------------------------------
out=$(fresh_output_dir "$out")
mkdir "$out/shots" "$out/handshake"
handshake=$out/handshake
shots=$out/shots

xcrun simctl boot "$udid" 2>/dev/null || true   # already booted is fine
xcrun simctl bootstatus "$udid" -b >/dev/null || fail "simulator $udid did not finish booting"

cleanup() {
  xcrun simctl status_bar "$udid" clear >/dev/null 2>&1 || true
  [ -n "${test_pid:-}" ] && kill "$test_pid" >/dev/null 2>&1 || true
}
trap cleanup EXIT

xcrun simctl status_bar "$udid" override --time 9:41 --batteryState charged --batteryLevel 100 \
  --cellularMode active --cellularBars 4 --wifiBars 3 >/dev/null || echo "warning: could not override status bar" >&2

# --- Run the capture test in the background ----------------------------------
set -o pipefail
TEST_RUNNER_LISTING_CAPTURE_DIR="$handshake" \
xcodebuild test \
  -project "$repo/Crosstalk.xcodeproj" \
  -scheme Crosstalk \
  -destination "platform=iOS Simulator,id=$udid" \
  -parallel-testing-enabled NO \
  -only-testing:CrosstalkTests/ListingCaptureTests \
  CODE_SIGNING_ALLOWED=NO \
  > "$out/xcodebuild.log" 2>&1 &
test_pid=$!

# --- Capture each screen ------------------------------------------------------
for s in $SCREENS; do
  waited=0
  while [ ! -f "$handshake/ready/$s" ]; do
    if ! kill -0 "$test_pid" 2>/dev/null; then
      tail -40 "$out/xcodebuild.log" >&2
      fail "xcodebuild exited before screen '$s' was ready (log: $out/xcodebuild.log)"
    fi
    [ "$waited" -lt "$SCREEN_TIMEOUT" ] || fail "timed out waiting for screen '$s' (log: $out/xcodebuild.log)"
    sleep 1; waited=$((waited + 1))
  done

  png=$shots/$s.png
  xcrun simctl io "$udid" screenshot --type=png "$png" >/dev/null 2>&1 || fail "simctl screenshot failed for $s"
  w=$(sips -g pixelWidth "$png" | awk '/pixelWidth/ {print $2}')
  h=$(sips -g pixelHeight "$png" | awk '/pixelHeight/ {print $2}')
  if [ "$w" != "$EXPECT_WIDTH" ] || [ "$h" != "$EXPECT_HEIGHT" ]; then
    fail "$s.png is ${w}x${h}, expected exactly ${EXPECT_WIDTH}x${EXPECT_HEIGHT}. $name is not a native 6.9-inch capture device; choose another with DEVICE_NAME / DEVICE_UDID."
  fi
  echo "ok   $s.png ${w}x${h}"
  : > "$handshake/done/$s"
done

# --- The test must finish green ----------------------------------------------
if wait "$test_pid"; then test_status=0; else test_status=$?; fi
test_pid=""
[ "$test_status" -eq 0 ] || { tail -40 "$out/xcodebuild.log" >&2; fail "xcodebuild test exited $test_status (log: $out/xcodebuild.log)"; }
grep -Eq "Executed 1 test, with 0 failures" "$out/xcodebuild.log" \
  || fail "ListingCaptureTests did not report exactly one executed, passing test (it may have been skipped; see $out/xcodebuild.log)"

count=$(find "$shots" -name '*.png' | wc -l | tr -d ' ')
echo "PASS: $count native ${EXPECT_WIDTH}x${EXPECT_HEIGHT} simulator captures in $shots"
