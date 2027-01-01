# Building this app on a Mac

This project is complete and the protocol core is verified against a live
OpenClaw Gateway. The app target has not been compiled yet — that needs Xcode,
which only runs on macOS.

Everything below is the exact sequence to get a running app on an iPhone.

## 1. Prerequisites

- macOS with **Xcode 16 or later** (`xcodebuild -version` to check)
- An Apple Developer account (a free personal account works for sideloading to
  your own device)
- An iPhone or **iPad** with iOS 17 or later

The app is universal: `TARGETED_DEVICE_FAMILY = 1,2`, so the same build runs on
both. On iPad it shows the session list as a sidebar next to the conversation;
on iPhone it collapses to a menu above the transcript.

## 2. Get the code

```bash
git clone https://github.com/MrSmithTheAi/openclaw-lan-ios.git
cd openclaw-lan-ios
```

## 3. Verify the core before touching Xcode

The core builds and tests without Xcode. Run this first — if it passes, the
protocol half of the app is sound and any failure you hit later is in the UI layer.

```bash
swift build
swift test
```

Expect **59 tests, 0 failures** (3 live tests skip unless you point them at a
Gateway; see step 6).

If Xcode is not on your PATH yet, point Swift at it:

```bash
export TOOLCHAINS=$(sudo xcode-select -p)
```

## 4. Generate the Xcode project

The project file is generated, not checked in as a binary.

```bash
brew install xcodegen      # once
./scripts/generate-xcodeproj.sh
open App/OpenClawLAN.xcodeproj
```

This writes `App/OpenClawLAN.xcodeproj`, which depends on the local Swift package
at the repository root. That package holds the protocol core — the same code the
tests just exercised.

## 5. Configure signing and run

In Xcode:

1. Select the **OpenClawLAN** project → **Signing & Capabilities**.
2. Tick **Automatically manage signing** and choose your team.
3. Select the **OpenClawLAN** scheme and your device as the destination.
   For an iPad, pick the iPad entry (or "Any iOS Device" to install on both).
4. Press **Run**.

If the bundle identifier `ai.openclaw.lan.app` is taken, change it under
**Target → Signing & Capabilities → Bundle Identifier** to something unique to you,
such as `com.yourname.openclawlan`.

## 6. Point the app at your Gateway

The app's settings live under **Settings → Gateway** in the app:

| Field | Value |
| --- | --- |
| Host | Your Gateway's LAN address, e.g. `192.168.1.50` |
| Port | `18789` |
| Use TLS | On. The Gateway serves `wss://` when `gateway.tls.enabled` is set |
| Gateway token or password | Your Gateway's shared token, if it requires one |

Find your Gateway's address on the host:

```bash
hostname -I
```

The app refuses to connect to anything that is not a private local address. That
check happens in code, not just in the UI.

### The Gateway must be reachable from the phone

The Gateway binds to loopback by default, which a phone cannot reach. On the
Gateway host:

```bash
openclaw config set gateway.bind lan
openclaw gateway restart
```

Keep `gateway.auth.mode` set to `token`. The app pairs with a device token; the
shared token is only used for the first handshake.

## 7. Approve the device

On the first connection the app shows an approval screen. On the Gateway host:

```bash
openclaw devices list
openclaw devices approve
```

The app reconnects on its own once the device is approved. A Gateway on the same
host or LAN often approves automatically.

## 8. Optional: check it against your Gateway from the command line

Before building the UI at all, you can verify the whole protocol path with the
bundled diagnostic client:

```bash
swift run oclan-diag ws://127.0.0.1:18789 <your-gateway-token>
```

It walks through the handshake, lists sessions, subscribes to the live event
stream, sends a message, replays the same `idempotencyKey` to prove no second run
starts, and reads the transcript back.

To run the opt-in live tests:

```bash
OPENCLAW_GATEWAY_TEST_URL=ws://127.0.0.1:18789 \
OPENCLAW_GATEWAY_TEST_TOKEN=<your-gateway-token> \
swift test --filter Live
```

## 9. Optional: run it on the iOS Simulator first

The Simulator's "localhost" is the Mac itself, so a Gateway on the same Mac is
reachable at `127.0.0.1`. Useful for checking the UI before going to a device.

## What is already proven

**The app target compiles, and the app launches.** GitHub Actions builds it on a
macOS runner with Xcode 26.6 and the iOS 26.5 SDK, on every push. The workflow is at
`.github/workflows/ios-build.yml` and needs no Apple Developer account, because it
builds for the Simulator with code signing off.

A separate job goes further than compiling: it boots an iPhone simulator, installs
the built app, and launches it. So launch-time problems — a missing Info.plist key,
a crash on startup — are caught by CI rather than by you.

The core was also verified against a live Gateway (2026.12.25):

- Handshake accepted, device pairing auto-approved, operator role granted
- `hello-ok` returns protocol 4 with scopes `operator.read` and `operator.write`
- `chat.send` returns a `runId`; replaying the same `idempotencyKey` returns the
  same `runId` and starts no second run
- `sessions.messages.subscribe` delivers live `chat` events with `state: "delta"`,
  a `deltaText` field, and `replace: true` when the stream restarts
- Reconnect after disconnect reuses the stored device token

The remaining risk is in the SwiftUI layer, which is thin: it renders state and
calls the tested core.

## Known limitations

- **No push notifications.** Delivery is a live socket, so the app must be open to
  receive messages. Background delivery needs APNs, an Apple Developer account,
  and Gateway push configuration.
- **Text only.** No attachments, images, or voice.
- **One Gateway at a time.**
- The `oclan-diag` tool and the live tests send real messages to your Gateway. Use
  a scratch session if that matters.
