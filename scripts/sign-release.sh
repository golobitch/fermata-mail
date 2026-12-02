#!/usr/bin/env bash
# Signs the release app for distribution outside the App Store:
#
#   scripts/sign-release.sh Fermata.app Fermata.provisionprofile "Developer ID Application: …" [keychain]
#
# The profile goes into the app as embedded.provisionprofile. A Developer ID app needs it for the
# data-protection keychain: macOS honours the application identifier and keychain-access-groups
# entitlements only when a profile authorises them, and without them the app cannot keep a
# password. The entitlements are the generated Fermata.entitlements with the profile's App ID
# prefix filled in.
#
# The identity "-" signs ad hoc and without a timestamp. That only checks the signing locally;
# such an app is refused its entitlements and does not start.
set -euo pipefail
cd "$(dirname "$0")/.."

APP="${1:-}"
PROFILE="${2:-}"
IDENTITY="${3:-}"
KEYCHAIN="${4:-}"
if [ ! -d "$APP" ] || [ ! -f "$PROFILE" ] || [ -z "$IDENTITY" ]; then
  echo "usage: scripts/sign-release.sh APP PROFILE IDENTITY [KEYCHAIN]" >&2
  exit 2
fi
BUNDLE_ID=com.fermata-mail.Fermata
fail() { echo "sign-release: $1" >&2; exit 1; }

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

# What the profile grants, and whether it is the right one.
security cms -D -i "$PROFILE" > "$WORK/profile.plist" 2>/dev/null || fail "$PROFILE is not a provisioning profile"
granted() { /usr/libexec/PlistBuddy -c "Print :$1" "$WORK/profile.plist"; }
PREFIX=$(granted ApplicationIdentifierPrefix:0)
TEAM=$(granted Entitlements:com.apple.developer.team-identifier)
APP_ID="$PREFIX.$BUNDLE_ID"
case "$(granted Entitlements:com.apple.application-identifier)" in
  "$APP_ID" | "$PREFIX.*") ;;
  *) fail "the profile is for $(granted Entitlements:com.apple.application-identifier), not $APP_ID" ;;
esac
expires=$(plutil -extract ExpirationDate raw -o - "$WORK/profile.plist")
[[ "$expires" > "$(date -u +%Y-%m-%dT%H:%M:%SZ)" ]] || fail "the profile expired on $expires"

ENTITLEMENTS="$WORK/Fermata.entitlements"
sed -e "s/\$(AppIdentifierPrefix)/$PREFIX./g" -e "s/\$(PRODUCT_BUNDLE_IDENTIFIER)/$BUNDLE_ID/g" \
  App/Fermata/Fermata.entitlements > "$ENTITLEMENTS"
/usr/libexec/PlistBuddy \
  -c "Add :com.apple.application-identifier string $APP_ID" \
  -c "Add :com.apple.developer.team-identifier string $TEAM" "$ENTITLEMENTS" > /dev/null
! grep -q '\$(' "$ENTITLEMENTS" || fail "an entitlement still holds a build variable: $(grep '\$(' "$ENTITLEMENTS")"

cp "$PROFILE" "$APP/Contents/embedded.provisionprofile"

# Hardened runtime and a secure timestamp: notarisation needs both.
sign=(codesign --force --options runtime --sign "$IDENTITY")
[ "$IDENTITY" = "-" ] || sign+=(--timestamp)
[ -z "$KEYCHAIN" ] || sign+=(--keychain "$KEYCHAIN")

# Inside out, so each seal covers code that is already signed. The nested code is Sparkle's
# (Check for Updates): first the bare executables inside a framework (Autoupdate), then bundles
# from the deepest up (its XPC services and Updater.app, then Sparkle.framework). Each keeps any
# entitlements it came with.
nested_sign=("${sign[@]}" --preserve-metadata=entitlements)
FRAMEWORKS="$APP/Contents/Frameworks"
if [ -d "$FRAMEWORKS" ]; then
  find "$FRAMEWORKS" -type f -perm -u+x -path '*.framework/Versions/*' \
      ! -path "$FRAMEWORKS/*.app/*" ! -path "$FRAMEWORKS/*.xpc/*" -print0 \
    | while IFS= read -r -d '' tool; do
        if file -b "$tool" | grep -q 'Mach-O'; then "${nested_sign[@]}" "$tool"; fi
      done
fi
find "$APP/Contents" -depth -mindepth 2 \
    \( -name '*.framework' -o -name '*.dylib' -o -name '*.xpc' -o -name '*.appex' -o -name '*.app' \) -print0 \
  | while IFS= read -r -d '' nested; do "${nested_sign[@]}" "$nested"; done
"${sign[@]}" --entitlements "$ENTITLEMENTS" "$APP"

# The certificate that signed must be one the profile lists. Notarisation would not notice, but
# macOS would refuse the profile, and so the app, at launch.
if [ "$IDENTITY" != "-" ]; then
  codesign -d --extract-certificates="$WORK/signer." "$APP" 2>/dev/null
  signer=$(base64 -i "$WORK/signer.0")
  listed=$(plutil -extract DeveloperCertificates raw -o - "$WORK/profile.plist")
  found=""
  for ((i = 0; i < listed; i++)); do
    [ "$(plutil -extract "DeveloperCertificates.$i" raw -o - "$WORK/profile.plist")" != "$signer" ] || found=1
  done
  [ -n "$found" ] || fail "the profile does not list the certificate that signed the app; make it with that certificate"
fi

codesign --verify --deep --strict --verbose=2 "$APP"
codesign -d --entitlements - --xml "$APP" 2>/dev/null | plutil -p -
