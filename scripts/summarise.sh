#!/usr/bin/env bash
# The summary proof (spec section 15, "First thing to prove"; docs/plans/summaries.md, call 13).
# Builds the Debug app and runs it with -summarise: the app opens the mail store read-only, never
# migrates it, summarises with this Mac's on-device model, prints the result and quits. Nothing
# leaves the Mac. macOS keeps a shell out of the app's container, so the app reads the store.
#
#   scripts/summarise.sh list [words…]       the 30 most recent threads over 200 words, or those
#                                            whose subject has the words; quit Fermata first
#   scripts/summarise.sh <id>                summarise that thread (an ID from the list)
#     --show-input                           also print exactly what was sent to the model
#     --budget <tokens>                      lower the tokens a request may hold, to see splitting
#     --language <code>                      write the summary in this language (en, de…), as
#                                            Settings › Summaries will; the thread's by default
#   --fixtures                              the invented fixture threads instead of your store
set -euo pipefail
cd "$(dirname "$0")/.."

usage() {
  echo "usage: scripts/summarise.sh list [words…] [--fixtures]" >&2
  echo "       scripts/summarise.sh <thread ID> [--show-input] [--budget <tokens>] [--language <code>] [--fixtures]" >&2
  exit 2
}
[ "$#" -gt 0 ] || usage

fixtures=false
for argument in "$@"; do
  case "$argument" in
    --fixtures|-fixtures) fixtures=true ;;
  esac
done

# A running Fermata (release or Debug) may be writing the store, and a copy taken mid-write
# could be torn. Checked now, so a run that can't go ahead stops before the build, and again
# after it, just before the app takes its copy: the build can take minutes.
refuse_if_fermata_runs() {
  if [ "$fixtures" = false ] && pgrep -xq Fermata; then
    echo "summarise: Fermata is running. Quit it, then run this again." >&2
    exit 1
  fi
}
refuse_if_fermata_runs

# Its own derived data, so it never clashes with scripts/check.sh, the body report or another
# build here. The option exists only in Debug builds.
DERIVED=build/DerivedData-summarise
LOG_DIR=build/logs
mkdir -p "$LOG_DIR"
scripts/generate-project.sh
xcodebuild build -quiet -allowProvisioningUpdates -project App/Fermata.xcodeproj -scheme Fermata -configuration Debug \
    -destination 'platform=macOS' -derivedDataPath "$DERIVED" > "$LOG_DIR/summarise-build.log" 2>&1 \
  || { grep -E "error:" "$LOG_DIR/summarise-build.log" | head -40 >&2
       echo "summarise: the build failed; the full log is $LOG_DIR/summarise-build.log" >&2
       exit 1; }

refuse_if_fermata_runs
# The app reads the words after -summarise; --fixtures goes as the app's own -fixtures.
arguments=()
for argument in "$@"; do
  case "$argument" in
    --fixtures) arguments+=(-fixtures) ;;
    *) arguments+=("$argument") ;;
  esac
done
"$DERIVED/Build/Products/Debug/Fermata.app/Contents/MacOS/Fermata" -summarise "${arguments[@]}"
