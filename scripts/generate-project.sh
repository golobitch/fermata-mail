#!/usr/bin/env bash
# Generates App/Fermata.xcodeproj (and its Info.plist and entitlements) from App/project.yml.
set -euo pipefail
cd "$(dirname "$0")/.."
xcodegen generate --spec App/project.yml --project App --quiet

# Debug builds sign with a copy of the entitlements plus one sandbox exception: the folder
# `-snapshot` writes to (DebugSnapshot.swift), which a shell can read. The app's container is
# closed to other apps, and so is ~/Downloads without a privacy grant. Release never has it.
# XcodeGen gives every configuration the same entitlements file, so the Debug one is repointed here.
entitlements=App/Fermata/Fermata.entitlements
debug=App/Fermata/Fermata.debug.entitlements
exception=com.apple.security.temporary-exception.files.absolute-path.read-write
cp "$entitlements" "$debug"
/usr/libexec/PlistBuddy -c "Add :$exception array" -c "Add :$exception:0 string /private/tmp/fermata-snapshots/" "$debug" > /dev/null
project=App/Fermata.xcodeproj/project.pbxproj
perl -0pi -e 's#(/\* Debug \*/ = \{\s*isa = XCBuildConfiguration;\s*buildSettings = \{[^}]*?CODE_SIGN_ENTITLEMENTS = )Fermata/Fermata\.entitlements;#${1}Fermata/Fermata.debug.entitlements;#' "$project"
[ "$(grep -c 'CODE_SIGN_ENTITLEMENTS = Fermata/Fermata.debug.entitlements;' "$project")" = 1 ] \
  || { echo "generate-project: couldn't point the Debug configuration at $debug" >&2; exit 1; }
