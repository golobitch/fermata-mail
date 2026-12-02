#!/usr/bin/env bash
# Writes App/Fermata/About/Acknowledgements.json: every package the app links, with its licence
# and its NOTICE where it has one. Apache 2.0 asks for both to travel with the binaries, and the
# About window shows them. Run it after a dependency changes:
#
#   scripts/acknowledgements.sh           rewrites the file
#   scripts/acknowledgements.sh --check   fails if the file is out of date (scripts/check.sh)
#
# It reads the packages Xcode resolved for the app, resolving them first. Needs jq.
set -euo pipefail
cd "$(dirname "$0")/.."

OUT=App/Fermata/About/Acknowledgements.json
DERIVED=build/DerivedData
RESOLVED=App/Fermata.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved
CHECKOUTS=$DERIVED/SourcePackages/checkouts
CHECK=""
case "${1:-}" in
  "") ;;
  --check) CHECK=1 ;;
  *) echo "usage: scripts/acknowledgements.sh [--check]" >&2; exit 2 ;;
esac
fail() { echo "acknowledgements: $1" >&2; exit 1; }

[ -d App/Fermata.xcodeproj ] || scripts/generate-project.sh
xcodebuild -resolvePackageDependencies -project App/Fermata.xcodeproj -scheme Fermata \
    -derivedDataPath "$DERIVED" > /dev/null 2>&1 || fail "Xcode couldn't resolve the app's packages"

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
for location in $(jq -r '.pins[].location' "$RESOLVED"); do
  url="${location%.git}"
  name=$(basename "$url")
  dir="$CHECKOUTS/$name"
  [ -d "$dir" ] || fail "no checkout of $url in $CHECKOUTS"
  license=$(ls "$dir" | grep -iE '^(licen[cs]e|copying)' | head -1 || true)
  [ -n "$license" ] || fail "$name has no licence file"
  notice=$(ls "$dir" | grep -iE '^notice' | head -1 || true)
  if [ -n "$notice" ]; then
    notice_arg=(--rawfile notice "$dir/$notice")
  else
    notice_arg=(--argjson notice null)
  fi
  jq -n --arg name "$name" --arg url "$url" --rawfile license "$dir/$license" "${notice_arg[@]}" \
    '{name: $name, url: $url, license: $license, notice: $notice}' > "$WORK/$name.json"
done
jq -s 'sort_by(.name | ascii_downcase)' "$WORK"/*.json > "$WORK/all.json"

if [ -n "$CHECK" ]; then
  cmp -s "$WORK/all.json" "$OUT" || fail "$OUT is out of date: run scripts/acknowledgements.sh"
  echo "ok: $(jq length "$OUT") packages"
else
  cp "$WORK/all.json" "$OUT"
  echo "acknowledgements: $(jq length "$OUT") packages -> $OUT"
fi
