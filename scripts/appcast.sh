#!/usr/bin/env bash
# Prints the update feed for a release: one item, that release's zip, signed with the update key.
#
#   SPARKLE_PRIVATE_KEY=… scripts/appcast.sh 0.1.0 42 Fermata-macos-arm64.zip > appcast.xml
#
# The release publishes it as appcast.xml, and Check for Updates in every installed copy reads it
# from the latest release (SUFeedURL in App/project.yml). Sparkle offers the update when its build
# number is higher than the copy's own, and installs it only if the zip matches its signature.
# The private key comes from the environment and goes to sign_update on standard input.
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="${1:-}"
BUILD="${2:-}"
ZIP="${3:-}"
REPO="${GITHUB_REPOSITORY:-golobitch/fermata-mail}"
fail() { echo "appcast: $1" >&2; exit 1; }
if ! [[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ && "$BUILD" =~ ^[0-9]+$ ]] || [ ! -f "$ZIP" ]; then
  echo "usage: SPARKLE_PRIVATE_KEY=… scripts/appcast.sh MAJOR.MINOR.PATCH BUILD_NUMBER ZIP" >&2
  exit 2
fi
[ -n "${SPARKLE_PRIVATE_KEY:-}" ] || fail "SPARKLE_PRIVATE_KEY is not set"

# Both come with the build: Sparkle's tools from its package, the minimum macOS from the app.
SIGN_UPDATE=build/DerivedData/SourcePackages/artifacts/sparkle/Sparkle/bin/sign_update
PLIST=build/DerivedData/Build/Products/Release/Fermata.app/Contents/Info.plist
[ -x "$SIGN_UPDATE" ] && [ -f "$PLIST" ] || fail "build the app first (scripts/build-release.sh)"
MINIMUM=$(/usr/libexec/PlistBuddy -c 'Print :LSMinimumSystemVersion' "$PLIST")

# sign_update prints the enclosure's attributes: sparkle:edSignature="…" length="…"
attributes=$(printf '%s\n' "$SPARKLE_PRIVATE_KEY" | "$SIGN_UPDATE" --ed-key-file - "$ZIP")
[[ "$attributes" =~ ^sparkle:edSignature=\"[A-Za-z0-9+/=]+\"\ length=\"[0-9]+\"$ ]] \
  || fail "sign_update printed something unexpected: $attributes"

cat <<EOF
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>Fermata</title>
    <link>https://github.com/$REPO/releases</link>
    <item>
      <title>Fermata $VERSION</title>
      <pubDate>$(LC_ALL=C date -u '+%a, %d %b %Y %H:%M:%S +0000')</pubDate>
      <sparkle:version>$BUILD</sparkle:version>
      <sparkle:shortVersionString>$VERSION</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>$MINIMUM</sparkle:minimumSystemVersion>
      <sparkle:fullReleaseNotesLink>https://github.com/$REPO/releases/tag/v$VERSION</sparkle:fullReleaseNotesLink>
      <enclosure url="https://github.com/$REPO/releases/download/v$VERSION/$(basename "$ZIP")" type="application/octet-stream" $attributes/>
    </item>
  </channel>
</rss>
EOF
