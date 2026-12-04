#!/usr/bin/env bash
# The one check for this repository: layer boundaries, colours outside the palette, every package's
# build and tests, the iOS builds of the shared packages, and the app's build and tests. Exit 0
# means everything is green. Run it before every commit that touches code.
set -euo pipefail
cd "$(dirname "$0")/.."

# directory:scheme pairs built for a generic iOS device.
IOS_SCHEMES=(
  "FermataCore:FermataCore"
  "FermataCore:FermataFixtures"
  "FermataSync:FermataSync"
  "FermataScreens:FermataScreens"
)
PACKAGES=(FermataCore FermataSync FermataScreens FermataAgent)
LOG_DIR=build/logs
mkdir -p "$LOG_DIR"

section() { printf '\n== %s\n' "$1"; }
fail() { printf 'FAILED: %s\n' "$1" >&2; exit 1; }

section "boundaries"
ui_imports='^[[:space:]]*(@preconcurrency[[:space:]]+)?import[[:space:]]+(SwiftUI|AppKit|UIKit|WebKit)([[:space:]]|$)'
if grep -rEn "$ui_imports" Packages/FermataCore/Sources Packages/FermataSync/Sources Packages/FermataScreens/Sources; then
  fail "FermataCore, FermataSync and FermataScreens must not import a UI framework"
fi
# Plain logic belongs in FermataScreens: every app source file is a view or needs AppKit.
ui_or_appkit='^[[:space:]]*(@preconcurrency[[:space:]]+)?import[[:space:]]+(SwiftUI|AppKit)([[:space:]]|$)'
plain=$(grep -rLE "$ui_or_appkit" --include='*.swift' App/Fermata || true)
if [ -n "$plain" ]; then
  echo "$plain"
  fail "these App/Fermata files import neither SwiftUI nor AppKit; move them to FermataScreens"
fi
network='URLSession|^[[:space:]]*import[[:space:]]+Network([[:space:]]|$)'
if grep -rEn "$network" App/Fermata Packages/FermataScreens/Sources Packages/FermataCore/Sources/FermataCore/Summaries; then
  fail "the App target, FermataScreens and the summary code must not use a networking API; provider traffic goes through FermataSync"
fi
# Summaries use Apple's on-device model and nothing else, with no tools (spec section 15).
swift_sources=(App Packages/FermataCore/Sources Packages/FermataCore/Tests Packages/FermataSync/Sources Packages/FermataSync/Tests
  Packages/FermataScreens/Sources Packages/FermataScreens/Tests Packages/FermataAgent/Sources Packages/FermataAgent/Tests)
model_import='^[[:space:]]*(@preconcurrency[[:space:]]+)?import[[:space:]]+FoundationModels([[:space:]]|$)'
model_files=$(grep -rlE "$model_import" --include='*.swift' "${swift_sources[@]}" 2>/dev/null \
  | grep -vE '/(OnDeviceSummaryModel|OnDeviceSummaryModelTests)\.swift$' || true)
if [ -n "$model_files" ]; then
  echo "$model_files"
  fail "only OnDeviceSummaryModel.swift (and its test) may import FoundationModels"
fi
if grep -rn --include='*.swift' 'PrivateCloudComputeLanguageModel' "${swift_sources[@]}" 2>/dev/null; then
  fail "summaries use the on-device model only, never Private Cloud Compute"
fi
if grep -rEn --include='*.swift' '(struct|class|enum|actor|extension)[^{]*:[^{]*(^|[^[:alnum:]_.])Tool([^[:alnum:]_]|$)' "${swift_sources[@]}" 2>/dev/null; then
  fail "no type may conform to Foundation Models' Tool: the model is given no tools"
fi
if grep -rn --include='*.swift' 'LanguageModelSession(' "${swift_sources[@]}" 2>/dev/null | grep -v 'tools: \[\]'; then
  fail "every LanguageModelSession is made with tools: []"
fi
echo "ok"

section "colours"
# Every colour the app draws is a palette name (spec section 13). The self-test runs first, so a
# check that has stopped finding anything fails rather than passes.
scripts/check-colours.sh --self-test || fail "the colour check no longer finds what its fixtures hold"
scripts/check-colours.sh || fail "a colour is written outside the palette; name a palette colour instead (spec section 13)"
echo "ok"

section "packages"
for package in "${PACKAGES[@]}"; do
  echo "-- $package: build"
  swift build --package-path "Packages/$package" > "$LOG_DIR/$package-build.log" 2>&1 \
    || { tail -30 "$LOG_DIR/$package-build.log"; fail "swift build $package"; }
  if [ -d "Packages/$package/Tests" ]; then
    echo "-- $package: test (TZ=America/Los_Angeles)"
    TZ=America/Los_Angeles swift test --package-path "Packages/$package" > "$LOG_DIR/$package-test.log" 2>&1 \
      || { tail -40 "$LOG_DIR/$package-test.log"; fail "swift test $package"; }
    grep -E "Test run with|Executed [0-9]+ test" "$LOG_DIR/$package-test.log" | tail -2
  fi
done

section "ios"
for pair in "${IOS_SCHEMES[@]}"; do
  dir=${pair%%:*}
  scheme=${pair##*:}
  echo "-- $scheme for generic/platform=iOS"
  (cd "Packages/$dir" && xcodebuild build -quiet -scheme "$scheme" -destination 'generic/platform=iOS' \
      -derivedDataPath ../../build/DerivedData-iOS) > "$LOG_DIR/ios-$scheme.log" 2>&1 \
    || { tail -30 "$LOG_DIR/ios-$scheme.log"; fail "iOS build $scheme"; }
done

section "app"
scripts/generate-project.sh
result="$LOG_DIR/app.xcresult"
rm -rf "$result"
# The app is signed with the owner's team (task 1.2); this lets Xcode renew its development profile.
xcodebuild test -quiet -allowProvisioningUpdates -project App/Fermata.xcodeproj -scheme Fermata -destination 'platform=macOS' \
    -derivedDataPath build/DerivedData -resultBundlePath "$result" > "$LOG_DIR/app.log" 2>&1 \
  || { grep -E "error:|failed|FAIL|✘" "$LOG_DIR/app.log" | head -40; fail "app"; }
xcrun xcresulttool get test-results summary --path "$result" \
  | grep -E '"(result|passedTests|failedTests|skippedTests)"' | tail -4 | tr -d ' ,'

# About Fermata lists every package the app links, with its licence.
section "acknowledgements"
scripts/acknowledgements.sh --check || fail "acknowledgements"

printf '\nAll checks passed.\n'
