# Releasing Fermata

A tag publishes a release. Push `vMAJOR.MINOR.PATCH` and `.github/workflows/release.yml` does the rest:

1. Builds the app for Apple silicon on GitHub's `xcode-27` runner (`scripts/build-release.sh`). The tag gives the version and the workflow run number gives the build number.
2. Signs it with the Developer ID, with the provisioning profile embedded (`scripts/sign-release.sh`).
3. Notarises it, staples the ticket and checks that Gatekeeper accepts it.
4. Publishes `Fermata-macos-arm64.zip` and `SHA256SUMS` as a GitHub release. The notes list the commits since the previous `v*` tag (`scripts/release-notes.sh`).

```bash
git tag v0.1.0
git push origin v0.1.0
```

Nothing is published unsigned. If a secret is missing, the run stops before it builds.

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

## The provisioning profile

Keber doesn't need a profile, but Fermata does. It keeps account passwords in the data-protection keychain, and macOS grants the entitlements for that (the application identifier and `keychain-access-groups`) only to an app whose embedded profile authorises them. Development builds get the team's wildcard profile from Xcode. A Developer ID build needs its own profile, made once:

1. On developer.apple.com, open Certificates, IDs & Profiles › Identifiers. Register the explicit App ID `com.fermata-mail.Fermata` if it isn't listed.
2. Under Profiles, add a profile. Choose Developer ID (under Distribution), then that App ID, then the same Developer ID Application certificate that is in `MACOS_CERT_P12`. Download the profile.
3. Store it as the secret:

```bash
base64 -i Fermata.provisionprofile | gh secret set MACOS_PROVISIONING_PROFILE
```

`sign-release.sh` checks that the profile is for this App ID, that it hasn't expired, and that it lists the certificate the app was signed with. If you renew the certificate, make a new profile with the new certificate.

## Trying the scripts locally

```bash
scripts/build-release.sh 0.1.0 1
```

```bash
scripts/sign-release.sh build/DerivedData/Build/Products/Release/Fermata.app path/to.provisionprofile -
```

```bash
scripts/release-notes.sh HEAD
```

The identity `-` signs ad hoc. It shows that the app signs and that its entitlements resolve, but the result won't start: only the Developer ID signature makes the profile valid.
