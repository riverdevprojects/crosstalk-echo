# Shared by tools/listing-capture.sh and tools/verify-release-archive.sh.
# Source it; do not run it. Written for macOS /bin/bash 3.2 (no mapfile,
# no associative arrays).

# Minimum toolchain for the paid release. Checked at run time, never assumed.
MIN_XCODE_MAJOR=26
MIN_SDK_MAJOR=26

fail() { echo "ERROR: $*" >&2; exit 1; }

# Reserve an absent leaf atomically and return its physical absolute path.
# Never remove or reuse caller-supplied output, even if it is empty.
fresh_output_dir() {
  local requested=$1 parent leaf
  case "$requested" in /*) ;; *) requested=$PWD/$requested ;; esac
  while [ "$requested" != / ] && [ "${requested%/}" != "$requested" ]; do
    requested=${requested%/}
  done
  leaf=${requested##*/}
  parent=${requested%/*}
  case "$leaf" in ''|.|..) fail "choose a new named output directory" ;; esac
  [ -n "$parent" ] || parent=/
  mkdir -p "$parent" || fail "could not create output parent: $parent"
  parent=$(cd "$parent" && pwd -P) || fail "could not resolve output parent"
  requested=${parent%/}/$leaf
  mkdir "$requested" || fail "output must be a new directory: $requested"
  printf '%s\n' "$requested"
}

require_macos() {
  [ "$(uname -s)" = "Darwin" ] || fail "needs macOS with Xcode (found $(uname -s))"
}

require_tool() {
  command -v "$1" >/dev/null 2>&1 || fail "required tool not found on PATH: $1"
}

# Fails unless the active Xcode is >= MIN_XCODE_MAJOR and the iOS
# SDK(s) named in "$@" (iphonesimulator, iphoneos) are >= MIN_SDK_MAJOR.
require_toolchain() {
  require_macos
  require_tool xcodebuild
  require_tool xcrun
  local xcode_line xcode_version xcode_major sdk sdk_version sdk_major
  xcode_line=$(xcodebuild -version 2>&1 | head -1) || true
  xcode_version=$(printf '%s' "$xcode_line" | sed -nE 's/^Xcode ([0-9]+(\.[0-9]+)*).*/\1/p')
  [ -n "$xcode_version" ] || fail "could not read the Xcode version (xcodebuild -version said: $xcode_line). Is full Xcode selected (xcode-select / DEVELOPER_DIR)?"
  xcode_major=${xcode_version%%.*}
  echo "Active developer dir: $(xcode-select -p 2>/dev/null || echo unknown)"
  echo "Xcode: $xcode_version"
  [ "$xcode_major" -ge "$MIN_XCODE_MAJOR" ] || fail "Xcode $MIN_XCODE_MAJOR or newer is required, found $xcode_version. Select a newer Xcode (DEVELOPER_DIR=/Applications/Xcode_XX.app/Contents/Developer)."
  for sdk in "$@"; do
    sdk_version=$(xcrun --sdk "$sdk" --show-sdk-version 2>/dev/null) || fail "SDK '$sdk' is not available in this Xcode"
    sdk_major=${sdk_version%%.*}
    echo "SDK $sdk: $sdk_version"
    [ "$sdk_major" -ge "$MIN_SDK_MAJOR" ] || fail "SDK $sdk $MIN_SDK_MAJOR or newer is required, found $sdk_version"
  done
}
