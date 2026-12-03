#!/usr/bin/env bash
# The body report for dark mode (spec section 13, "First thing to prove"; docs/plans/dark-mode.md,
# DM1). Builds the Debug app and runs it with -bodyReport: the app opens the mail store read-only,
# never migrates it, sorts every stored body by how it would show in dark, prints counts and sender
# names with counts, and quits. macOS keeps a shell out of the app's container, so the app reads it.
#
#   scripts/body-report.sh              your store; quit Fermata first
#   scripts/body-report.sh --all        every sender, not only the 50 most frequent of each look
#   scripts/body-report.sh --fixtures   the fixture messages instead of a store, to check the report's form
set -euo pipefail
cd "$(dirname "$0")/.."

options=(-bodyReport)
fixtures=false
for argument in "$@"; do
  case "$argument" in
    --all) options+=(-allSenders) ;;
    --fixtures) options+=(-fixtures); fixtures=true ;;
    *) echo "usage: scripts/body-report.sh [--all] [--fixtures]" >&2; exit 2 ;;
  esac
done

# A running Fermata (release or Debug) may be writing the store, and a copy taken mid-write
# could be torn. Checked now, so a run that can't go ahead stops before the build, and again
# after it, just before the app takes its copy: the build can take minutes.
refuse_if_fermata_runs() {
  if [ "$fixtures" = false ] && pgrep -xq Fermata; then
    echo "body-report: Fermata is running. Quit it, then run this again." >&2
    exit 1
  fi
}
refuse_if_fermata_runs

# Its own derived data, so it never clashes with scripts/check.sh or another build here. The
# option exists only in Debug builds; this one is optimised, since it reads every stored body.
DERIVED=build/DerivedData-report
LOG_DIR=build/logs
mkdir -p "$LOG_DIR"
scripts/generate-project.sh
xcodebuild build -quiet -allowProvisioningUpdates -project App/Fermata.xcodeproj -scheme Fermata -configuration Debug \
    -destination 'platform=macOS' -derivedDataPath "$DERIVED" SWIFT_OPTIMIZATION_LEVEL=-O > "$LOG_DIR/body-report-build.log" 2>&1 \
  || { grep -E "error:" "$LOG_DIR/body-report-build.log" | head -40 >&2
       echo "body-report: the build failed; the full log is $LOG_DIR/body-report-build.log" >&2
       exit 1; }

refuse_if_fermata_runs
"$DERIVED/Build/Products/Debug/Fermata.app/Contents/MacOS/Fermata" "${options[@]}"
