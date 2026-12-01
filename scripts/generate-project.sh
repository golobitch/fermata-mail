#!/usr/bin/env bash
# Generates App/Fermata.xcodeproj (and its Info.plist and entitlements) from App/project.yml.
set -euo pipefail
cd "$(dirname "$0")/.."
xcodegen generate --spec App/project.yml --project App --quiet
