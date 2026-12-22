#!/bin/bash
# Unsigned Release archive check. Archives the Crosstalk scheme for generic iOS
# with signing disabled, then inspects the .app inside the archive for the
# privacy manifest and its exact contents. Produces nothing signed and uploads
# nothing.
#
# Usage: tools/verify-release-archive.sh [output-dir]   (default: build/release-check)
# Needs: macOS, Xcode >= 26 with the iOS SDK >= 26 (checked at run time).
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$here/.." && pwd)
# shellcheck source=tools/release-common.sh
. "$here/release-common.sh"

out=${1:-$repo/build/release-check}
require_toolchain iphoneos
require_tool /usr/libexec/PlistBuddy

out=$(fresh_output_dir "$out")
archive=$out/Crosstalk.xcarchive

echo "== Unsigned Release archive"
set -o pipefail
xcodebuild archive \
  -project "$repo/Crosstalk.xcodeproj" \
  -scheme Crosstalk \
  -configuration Release \
  -destination 'generic/platform=iOS' \
  -archivePath "$archive" \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" \
  | tee "$out/archive.log"

app=$archive/Products/Applications/Crosstalk.app
[ -d "$app" ] || fail "archive has no app bundle at $app"

echo "== Inspecting $app"
pb=/usr/libexec/PlistBuddy

manifest=$app/PrivacyInfo.xcprivacy
[ -f "$manifest" ] || fail "PrivacyInfo.xcprivacy is missing from the app bundle root"

# Each check prints what it saw. PlistBuddy reads XML and binary plists alike.
expect() { # description, actual, expected
  if [ "$2" = "$3" ]; then echo "ok   $1: $2"; else fail "$1: expected '$3', got '$2'"; fi
}
pbget() { "$pb" -c "Print $1" "$manifest" 2>/dev/null || echo "<missing>"; }

expect "NSPrivacyTracking" "$(pbget :NSPrivacyTracking)" "false"
# An empty array prints as "Array {\n}"; compare with whitespace removed.
squash() { tr -d ' \n\t' ; }
expect "NSPrivacyTrackingDomains" "$(pbget :NSPrivacyTrackingDomains | squash)" "Array{}"
expect "NSPrivacyCollectedDataTypes" "$(pbget :NSPrivacyCollectedDataTypes | squash)" "Array{}"
expect "accessed API entry count" "$("$pb" -c 'Print :NSPrivacyAccessedAPITypes' "$manifest" | grep -c 'NSPrivacyAccessedAPIType = ' || true)" "1"
expect "accessed API category" "$(pbget :NSPrivacyAccessedAPITypes:0:NSPrivacyAccessedAPIType)" "NSPrivacyAccessedAPICategoryUserDefaults"
expect "UserDefaults reason" "$(pbget :NSPrivacyAccessedAPITypes:0:NSPrivacyAccessedAPITypeReasons:0)" "CA92.1"
expect "UserDefaults reason count" "$("$pb" -c 'Print :NSPrivacyAccessedAPITypes:0:NSPrivacyAccessedAPITypeReasons' "$manifest" | grep -c '^ *[A-Z0-9][A-Z0-9.]*$' || true)" "1"

info=$app/Info.plist
expect "MinimumOSVersion" "$("$pb" -c 'Print :MinimumOSVersion' "$info")" "16.0"
expect "CFBundleIdentifier" "$("$pb" -c 'Print :CFBundleIdentifier' "$info")" "com.riverdevprojects.crosstalk"
echo "PASS: unsigned Release archive contains the expected privacy manifest"
