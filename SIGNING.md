# Building a signed .ipa for your iPad

The CI can produce a signed `.ipa` you can install on a real device, without
needing a Mac. The `Signed device build (.ipa)` job does this — but it skips
unless Apple signing credentials are configured as repository secrets.

## What you need from Apple

1. **A free Apple ID is enough.** Sign in at <https://developer.apple.com> and
   accept the agreement. The free account can create development certificates
   and profiles, and can install apps on your own devices.

2. **Your Team ID.** Shown on the Apple Developer dashboard next to your
   membership, and in Xcode under Settings → Accounts → Manage Certificates.

3. **A signing certificate (`.p12`).** Create one in Xcode under
   **Keychain Access → My Certificates → the "Apple Development" certificate**.
   Right-click it → **Export** → choose a password → it writes a `.p12`.

   If you have never done this, the simplest path is Xcode:
   Settings → Accounts → Add your Apple ID → **Manage Certificates** →
   **+** → **Apple Development** → **Create**.

4. **A provisioning profile (`.mobileprovision`).** Create one at
   <https://developer.apple.com/account/resources/profiles>:
   - **iOS App Development** type
   - select your App ID
   - select your device
   - name it and create it, then **Download**

## Exporting the files

```bash
# Certificate
base64 -i ~/Downloads/AppleDevelopment.p12 | tr -d '\n' > cert.b64
cat cert.b64

# Provisioning profile
base64 -i ~/Downloads/OpenClawLAN.mobileprovision | tr -d '\n' > profile.b64
cat profile.b64
```

## Adding the secrets

On the machine that has `gh` installed (this one), run:

```bash
gh secret set APPLE_CERTIFICATE_P12_BASE64 < cert.b64
gh secret set APPLE_CERTIFICATE_PASSWORD --body 'your-p12-password'
gh secret set APPLE_PROVISIONING_PROFILE < profile.b64
gh secret set APPLE_PROVISIONING_PROFILE_NAME --body 'OpenClawLAN'
gh secret set APPLE_TEAM_ID --body 'XXXXXXXXXX'
gh secret set APPLE_BUNDLE_ID --body 'ai.openclaw.lan.app'
```

`APPLE_BUNDLE_ID` must match the App ID in the provisioning profile. If you used
a different bundle id when creating the App ID, use that value here.

## Triggering the build

```bash
cd openclaw-lan-ios
git commit --allow-empty -m "trigger signed build"
git push
gh run watch
```

Or dispatch it directly:

```bash
gh workflow run ios-build.yml --ref master
gh run watch
```

## Getting the .ipa

When the job succeeds, the artifact is attached to the run:

```bash
gh run download <run-id> --name OpenClawLAN-ipa
```

That gives you `OpenClawLAN.ipa`.

## Installing it on your iPad

1. Install **AltStore**, **Sideloadly**, or **Apple Configurator** on a Mac.
   - **Sideloadly** (<https://sideloadly.io>) is the easiest: connect the iPad by
     USB, enter your Apple ID, and drag the `.ipa` onto it.
   - **AltStore** sideloads from a PC using AltServer and refreshes every 7 days.
2. Trust the developer: **Settings → General → VPN & Device Management** → tap your
   Apple ID → **Trust**.
3. Open the app.

The free Apple ID route signs apps with a **7-day** expiry. That is fine for
testing. A paid $99/year developer account gives you a year-long certificate.

## Troubleshooting

**"No profiles for 'ai.openclaw.lan.app' were found"** — the bundle id in
`APPLE_BUNDLE_ID` does not match the App ID in the profile.

**"Unable to authenticate"** — the `.p12` password in
`APPLE_CERTIFICATE_PASSWORD` is wrong, or the base64 was mangled in transit.
Re-export and re-add it.

**The device build job is skipped** — no signing secrets are set. Check with
`gh secret list`.

**Certificate not trusted** — after importing, Xcode may still ask to trust the
certificate in Keychain Access on the machine doing the signing. On the CI
runner this is handled by `security set-key-partition-list`.
