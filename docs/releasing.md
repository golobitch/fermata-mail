# Releasing Fermata

A tag publishes a release. Push `vMAJOR.MINOR.PATCH` and `.github/workflows/release.yml` does the rest:

1. Builds the app for Apple silicon on GitHub's `xcode-27` runner (`scripts/build-release.sh`). The tag gives the version and the workflow run number gives the build number.
2. Signs it with the Developer ID, with the provisioning profile embedded (`scripts/sign-release.sh`).
3. Notarises it, staples the ticket and checks that Gatekeeper accepts it.
4. Puts the app in a disk image beside a link to Applications and signs the image (`scripts/package-dmg.sh`). Then notarises the image, staples it and checks that Gatekeeper accepts it. The image is made with `hdiutil` alone, so its window has no background art.
5. Signs the zip with the update key and writes the update feed, `appcast.xml` (`scripts/appcast.sh`).
6. Publishes `Fermata-macos-arm64.dmg`, `Fermata-macos-arm64.zip`, `SHA256SUMS` (for both) and `appcast.xml` as a GitHub release. The disk image is what people download. The zip is what Check for Updates installs, and the feed points only at it. The notes list the commits since the previous `v*` tag (`scripts/release-notes.sh`).

```bash
git tag v0.1.0
git push origin v0.1.0
```

Nothing is published unsigned. If a secret is missing, the run stops before it builds, and the build stops if the app has no update key.

## Secrets

Set these on the repository, under Settings › Secrets and variables › Actions. The first six are the ones the Keber release uses, with the same names and values.

| Secret | What it holds |
| --- | --- |
| `MACOS_CERT_P12` | The Developer ID Application certificate and its private key, exported as .p12, base64-encoded |
| `MACOS_CERT_PASSWORD` | The .p12's password |
| `MACOS_SIGN_IDENTITY` | The certificate's name, for example `Developer ID Application: Name (TEAMID)` |
| `APPLE_ID` | The Apple Account that notarises |
| `APPLE_TEAM_ID` | The team ID (the one in `App/project.yml`) |
| `APPLE_APP_PASSWORD` | An app-specific password for that account, from account.apple.com |
| `MACOS_PROVISIONING_PROFILE` | The Developer ID provisioning profile for Fermata, base64-encoded (below) |
| `SPARKLE_PRIVATE_KEY` | The private half of the update key, as Sparkle's `generate_keys -x` writes it ("Updates", below) |

## The provisioning profile

Keber doesn't need a profile, but Fermata does. It keeps account passwords in the data-protection keychain, and macOS grants the entitlements for that (the application identifier and `keychain-access-groups`) only to an app whose embedded profile authorises them. Development builds get the team's wildcard profile from Xcode. A Developer ID build needs its own profile, made once:

1. On developer.apple.com, open Certificates, IDs & Profiles › Identifiers. Register the explicit App ID `com.fermata-mail.Fermata` if it isn't listed.
2. Under Profiles, add a profile. Choose Developer ID (under Distribution), then that App ID, then the same Developer ID Application certificate that is in `MACOS_CERT_P12`. Download the profile.
3. Store it as the secret:

```bash
base64 -i Fermata.provisionprofile | gh secret set MACOS_PROVISIONING_PROFILE
```

`sign-release.sh` checks that the profile is for this App ID, that it hasn't expired, and that it lists the certificate the app was signed with. If you renew the certificate, make a new profile with the new certificate.

## Updates

Check for Updates, in the Fermata menu and in About Fermata, uses [Sparkle](https://sparkle-project.org). It reads `appcast.xml` from the latest release (`SUFeedURL` in `App/project.yml`), offers a release whose build number is higher than its own, and installs it in place once the zip matches its signature. It looks only when someone asks: automatic checks are off (spec section 9, "Updates").

The update key is made once. Its private half signs every release; its public half is in every copy of the app. Sparkle's tools come with the package, so build the app first (`scripts/check.sh` or `scripts/build-release.sh`), then:

```bash
SPARKLE=build/DerivedData/SourcePackages/artifacts/sparkle/Sparkle/bin
$SPARKLE/generate_keys --account fermata-mail
```

That keeps the private key in your login keychain and prints the public key. Put the public key in `App/project.yml` as `SPARKLE_PUBLIC_KEY` and commit it. Then copy the private key into the secret, and delete the copy:

```bash
$SPARKLE/generate_keys --account fermata-mail -x "$TMPDIR/fermata-sparkle.key"
gh secret set SPARKLE_PRIVATE_KEY < "$TMPDIR/fermata-sparkle.key"
rm "$TMPDIR/fermata-sparkle.key"
```

Keep the key. A copy of Fermata only accepts updates signed with the key it was built with, so if the key is lost, everyone has to download the next release by hand. The same goes once, at the start: a copy older than the first release with Check for Updates has no updater, and the next release has to be downloaded by hand.

Build numbers have to keep rising, because Sparkle compares them. The workflow's run number does that.

## Trying the scripts locally

```bash
scripts/build-release.sh 0.1.0 1
```

```bash
scripts/sign-release.sh build/DerivedData/Build/Products/Release/Fermata.app path/to.provisionprofile -
```

```bash
scripts/package-dmg.sh build/DerivedData/Build/Products/Release/Fermata.app build/Fermata-macos-arm64.dmg -
```

```bash
scripts/release-notes.sh HEAD
```

```bash
SPARKLE_PRIVATE_KEY=… scripts/appcast.sh 0.1.0 1 Fermata-macos-arm64.zip
```

The identity `-` signs ad hoc. It shows that the app signs and that its entitlements resolve, but the result won't start: only the Developer ID signature makes the profile valid. For the disk image, `-` shows that it builds, verifies and mounts with a valid app and the Applications link inside; notarising and stapling it happen only in the workflow.
