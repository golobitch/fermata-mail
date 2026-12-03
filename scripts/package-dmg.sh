#!/usr/bin/env bash
# Puts the signed, notarised and stapled app into the disk image people download:
#
#   scripts/package-dmg.sh Fermata.app Fermata-macos-arm64.dmg "Developer ID Application: …" [keychain]
#
# The image opens to Fermata.app beside a link to /Applications, the usual "drag to Applications"
# window. hdiutil makes it on its own: arranging the window needs Finder scripting, which a headless
# runner can't do reliably, so there is no background art. The image is signed with the same
# Developer ID and a secure timestamp; release.yml then notarises and staples it. The zip stays
# what Check for Updates installs (scripts/appcast.sh).
#
# The identity "-" signs ad hoc and without a timestamp, so the packaging can be tried locally.
set -euo pipefail

APP="${1:-}"
OUT="${2:-}"
IDENTITY="${3:-}"
KEYCHAIN="${4:-}"
if [ ! -d "$APP" ] || [[ "$OUT" != *.dmg ]] || [ ! -d "$(dirname "$OUT")" ] || [ -z "$IDENTITY" ]; then
  echo "usage: scripts/package-dmg.sh APP OUT_DMG IDENTITY [KEYCHAIN]" >&2
  exit 2
fi
NAME=$(basename "$APP")
fail() { echo "package-dmg: $1" >&2; exit 1; }
step() { echo "package-dmg: $1" >&2; }

# The image holds the app as it is, so it has to be finished first.
codesign --verify --deep --strict "$APP" 2>/dev/null || fail "$APP is not signed; run scripts/sign-release.sh first"
if [ "$IDENTITY" != "-" ]; then
  xcrun stapler validate -q "$APP" || fail "$APP has no notarisation ticket stapled to it"
fi

WORK=$(mktemp -d)
MOUNT="$WORK/mount"
mounted=""
cleanup() {
  if [ -n "$mounted" ]; then
    hdiutil detach -quiet "$MOUNT" 2>/dev/null || hdiutil detach -quiet -force "$MOUNT" || true
  fi
  rm -rf "$WORK"
}
trap cleanup EXIT

# What the window shows: the app and a link to drag it onto. ditto keeps the signature, the stapled
# ticket and the framework symlinks as they are.
STAGE="$WORK/Fermata"
mkdir "$STAGE"
ditto "$APP" "$STAGE/$NAME"
ln -s /Applications "$STAGE/Applications"

# Compressed and read-only. lzfse needs OS X 10.11, far below the app's own minimum. hdiutil on a
# CI runner now and then fails with "Resource busy", so it gets three tries.
step "making $OUT"
for attempt in 1 2 3; do
  if hdiutil create -quiet -volname Fermata -srcfolder "$STAGE" -format ULFO -ov "$OUT"; then break; fi
  [ "$attempt" -lt 3 ] || fail "hdiutil could not make the image"
  step "hdiutil create failed; trying again"
  sleep 5
done

# Notarisation needs the secure timestamp.
sign=(codesign --force --sign "$IDENTITY")
[ "$IDENTITY" = "-" ] || sign+=(--timestamp)
[ -z "$KEYCHAIN" ] || sign+=(--keychain "$KEYCHAIN")
step "signing the image"
"${sign[@]}" "$OUT"

step "hdiutil verify"
hdiutil verify "$OUT"
step "codesign --verify on the image"
codesign --verify --strict --verbose=2 "$OUT"
codesign -dvv "$OUT" 2>&1 | grep -E '^(Identifier|Format|Authority|Signature|Timestamp)=' >&2 || true

step "mounting it read-only"
mkdir "$MOUNT"
hdiutil attach -quiet -readonly -nobrowse -noautoopen -mountpoint "$MOUNT" "$OUT"
mounted=1
ls -l "$MOUNT" >&2
step "codesign --verify --deep --strict on $NAME in the image"
codesign --verify --deep --strict --verbose=2 "$MOUNT/$NAME"
if [ "$IDENTITY" != "-" ]; then
  xcrun stapler validate "$MOUNT/$NAME"
fi
step "checking the Applications link"
[ -L "$MOUNT/Applications" ] || fail "the image has no Applications link"
target=$(readlink "$MOUNT/Applications")
[ "$target" = /Applications ] || fail "Applications points at $target, not /Applications"
[ -d "$MOUNT/Applications/" ] || fail "Applications does not resolve to a folder"
echo "Applications -> $target" >&2

echo "$OUT"
