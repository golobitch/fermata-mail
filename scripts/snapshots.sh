#!/usr/bin/env bash
# A snapshot of every screen, for comparing two builds pixel by pixel (dark mode, plan call 12).
# Builds the Debug app, then launches it once per screen with -screen, which runs on the fixture
# set and never opens your mail store, and with -snapshot, which writes each visible window to a
# PNG and quits. The PNGs land in <folder> as <screen>-<window>.png.
#
#   scripts/snapshots.sh <folder> [light|dark]       the theme for every screen, -theme; light if not given
#   scripts/snapshots.sh --no-build <folder>         reuse the last build
#   DERIVED=build/DerivedData-before scripts/snapshots.sh <folder>   another build folder
#
# Then: scripts/compare-snapshots.swift <folder> <other folder>
set -euo pipefail
cd "$(dirname "$0")/.."

build=true
if [ "${1:-}" = "--no-build" ]; then build=false; shift; fi
[ $# -ge 1 ] && [ $# -le 2 ] || { echo "usage: scripts/snapshots.sh [--no-build] <folder> [light|dark]" >&2; exit 2; }
folder=$1
# The theme is always given, so a set doesn't depend on the Mac's own appearance or the saved choice.
case "${2:-light}" in
  light|dark) theme=(-theme "${2:-light}") ;;
  *) echo "snapshots: the appearance is light or dark" >&2; exit 2 ;;
esac

# Each screen: its name, then its launch options. Every launch has -screen, so none opens your
# store. The Mail layout is pinned, since the saved choice is yours. mail-darkened and
# mail-own-colours open the fixture set's plain email and its newsletter with -message. Ana's
# email, selected in mail-split, has the invite card. mail-original shows the plain email in its
# original colours (-showOriginal), and mail-original-plain Ana's plain text so; in light, nothing
# is darkened, so they show as mail-darkened and mail-split.
# The summary-<state> screens open a summary thread with the stand-in model scripted by
# -summaryState (MainSummary.dc.html, spec section 15): the card, each line in its place, the
# hostile email's card, and the card in List only's opened message (summary-summary-list).
SCREENS=(
  "mail-split|-screen mail -mailLayout split"
  "mail-list|-screen mail -mailLayout list"
  "mail-darkened|-screen mail -mailLayout split -message 00000004-0000-0000-0000-000000000011"
  "mail-own-colours|-screen mail -mailLayout split -message 00000004-0000-0000-0000-000000000012"
  "mail-original|-screen mail -mailLayout split -message 00000004-0000-0000-0000-000000000011 -showOriginal YES"
  "mail-original-plain|-screen mail -mailLayout split -showOriginal YES"
  "calendar-week|-screen calendar -mailLayout split"
  "calendar-day|-screen calendar -calendarMode day -mailLayout split"
  "calendar-month|-screen calendar -calendarMode month -mailLayout split"
  "compose|-screen compose -mailLayout split"
  "accounts|-screen accounts -mailLayout split"
  "appearance|-screen appearance -mailLayout split"
  "agents|-screen agents -mailLayout split"
  "subscriptions|-screen subscriptions -mailLayout split"
  "approvals|-screen approvals -mailLayout split"
  "summary-summary|-screen mail -mailLayout split -summaryState summary"
  "summary-summary-list|-screen mail -mailLayout list -summaryState summary"
  "summary-ready|-screen mail -mailLayout split -summaryState ready"
  "summary-working|-screen mail -mailLayout split -summaryState working"
  "summary-noModel|-screen mail -mailLayout split -summaryState noModel"
  "summary-turnedOff|-screen mail -mailLayout split -summaryState turnedOff"
  "summary-notReady|-screen mail -mailLayout split -summaryState notReady"
  "summary-language|-screen mail -mailLayout split -summaryState language"
  "summary-failed|-screen mail -mailLayout split -summaryState failed"
  "summary-injection|-screen mail -mailLayout split -summaryState injection"
  "settings-summaries|-screen summaries-settings -mailLayout split"
)

DERIVED=${DERIVED:-build/DerivedData}
LOG_DIR=build/logs
mkdir -p "$LOG_DIR"
if [ "$build" = true ]; then
  scripts/generate-project.sh
  xcodebuild build -quiet -allowProvisioningUpdates -project App/Fermata.xcodeproj -scheme Fermata -configuration Debug \
      -destination 'platform=macOS' -derivedDataPath "$DERIVED" > "$LOG_DIR/snapshots-build.log" 2>&1 \
    || { grep -E "error:" "$LOG_DIR/snapshots-build.log" | head -40 >&2
         echo "snapshots: the build failed; the full log is $LOG_DIR/snapshots-build.log" >&2
         exit 1; }
fi
app="$DERIVED/Build/Products/Debug/Fermata.app/Contents/MacOS/Fermata"
[ -x "$app" ] || { echo "snapshots: no Debug build at $app" >&2; exit 1; }

# The app may only write to this folder (scripts/generate-project.sh).
outbox=/private/tmp/fermata-snapshots
mkdir -p "$folder" "$outbox"
for entry in "${SCREENS[@]}"; do
  name=${entry%%|*}
  read -r -a options <<< "${entry#*|}"
  prefix="snapshots-sh-$name"
  rm -f "$outbox/$prefix"-*.png "$folder/$name"-*.png
  # Run directly, never with `open`, which would hand the launch to a Fermata already running.
  # No saved windows come back, so each launch starts from the same state.
  "$app" "${options[@]}" "${theme[@]}" -snapshot "$prefix" -snapshotQuit YES -ApplePersistenceIgnoreState YES \
      > "$LOG_DIR/snapshots-$name.log" 2>&1 &
  pid=$!
  waited=0
  while kill -0 "$pid" 2> /dev/null; do
    if [ "$waited" -ge 300 ]; then
      kill "$pid" 2> /dev/null || true
      echo "snapshots: $name took more than 30 s; stopped it (pid $pid)" >&2
      exit 1
    fi
    sleep 0.1
    waited=$((waited + 1))
  done
  wait "$pid" || { echo "snapshots: $name exited with an error; see $LOG_DIR/snapshots-$name.log" >&2; exit 1; }
  shopt -s nullglob
  images=("$outbox/$prefix"-*.png)
  shopt -u nullglob
  [ ${#images[@]} -gt 0 ] || { echo "snapshots: $name wrote no image; see $LOG_DIR/snapshots-$name.log" >&2; exit 1; }
  for image in "${images[@]}"; do
    mv "$image" "$folder/$name-${image##*-}"
  done
  echo "$name: ${#images[@]} window(s)"
done
