#!/usr/bin/env bash
# Builds the release app for Apple silicon, unsigned, and prints its path:
#
#   scripts/build-release.sh 0.1.0 42
#
# The version comes from the tag and the build number from the workflow run (release.yml).
# scripts/sign-release.sh signs the result with the Developer ID.
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="${1:-}"
BUILD="${2:-}"
if ! [[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ && "$BUILD" =~ ^[0-9]+$ ]]; then
  echo "usage: scripts/build-release.sh MAJOR.MINOR.PATCH BUILD_NUMBER" >&2
  exit 2
fi

DERIVED=build/DerivedData
APP="$DERIVED/Build/Products/Release/Fermata.app"
LOG_DIR=build/logs
mkdir -p "$LOG_DIR"

scripts/generate-project.sh > /dev/null
rm -rf "$APP"
# macOS 27 runs only on Apple silicon, so arm64 is the whole app. Signing waits for
# sign-release.sh, which holds the Developer ID and the profile this build has neither of.
xcodebuild build -quiet -project App/Fermata.xcodeproj -scheme Fermata -configuration Release \
    -destination 'generic/platform=macOS' -derivedDataPath "$DERIVED" \
    ARCHS=arm64 ONLY_ACTIVE_ARCH=NO MARKETING_VERSION="$VERSION" CURRENT_PROJECT_VERSION="$BUILD" \
    CODE_SIGNING_ALLOWED=NO > "$LOG_DIR/release-build.log" 2>&1 \
  || { grep -E "error:" "$LOG_DIR/release-build.log" | head -40 >&2
       echo "build-release: the build failed; the full log is $LOG_DIR/release-build.log" >&2
       exit 1; }

PLIST="$APP/Contents/Info.plist"
built=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$PLIST")
number=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$PLIST")
if [ "$built" != "$VERSION" ] || [ "$number" != "$BUILD" ]; then
  echo "build-release: the app says $built ($number), not $VERSION ($BUILD)" >&2
  exit 1
fi
# Without the update key, Check for Updates in this release could never install anything.
key=$(/usr/libexec/PlistBuddy -c 'Print :SUPublicEDKey' "$PLIST" 2>/dev/null || true)
if [ "$(printf '%s' "$key" | base64 -D 2>/dev/null | wc -c | tr -d ' ')" != 32 ]; then
  echo "build-release: SPARKLE_PUBLIC_KEY in App/project.yml isn't an update key (docs/releasing.md, \"Updates\")" >&2
  exit 1
fi
echo "$APP"
