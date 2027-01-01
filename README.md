# OpenClaw LAN iOS

An open-source iPhone app that lets OpenClaw agents send you messages over your
**local network only**.

OpenClaw already ships an official iOS app. This project is a small, focused
alternative with one hard constraint: **it cannot talk to anything outside your LAN.**

- **Repo layout:** `Sources/OpenClawLANCore` (the protocol client, cross-platform and
  unit-tested), `App/Sources` (the SwiftUI app), `Tests/OpenClawLANCoreTests`.
- **License:** MIT.

## Why this exists

The official OpenClaw iOS app is a full node client: camera, microphone, location,
HealthKit, watch support, push relay. This app does one thing — it is a chat client
for agent runs, and it is LAN-only by construction.

"LAN-only" is enforced in code, not by convention. See
[Security model](#security-model).

## Supported devices

Universal — iPhone and iPad, iOS 17+. On iPad the session list sits in a sidebar
beside the conversation; on iPhone it collapses to a menu.

## How it works

The app speaks the OpenClaw Gateway WebSocket protocol (wire version 4) directly.
It does not use Telegram, Discord, or any push service — everything is a direct
socket to a Gateway on your network.

```
┌──────────────┐   WebSocket v4    ┌───────────────────────────┐
│  iPhone app  │ ─────────────────► │  OpenClaw Gateway        │
│              │   Ed25519 device  │  (your LAN, port 18789)  │
│  LAN-only    │   auth + pairing  │                           │
└──────────────┘                    └───────────────────────────┘
```

Connection sequence:

1. The app resolves the gateway host and checks every resolved address against the
   LAN policy. Public addresses are refused before a socket is opened.
2. The Gateway sends `connect.challenge` with a nonce and timestamp.
3. The app signs a v3 device-auth payload with its Ed25519 key, stored in the
   iOS Keychain, and sends `connect`.
4. The Gateway replies `hello-ok`. On first run it returns `PAIRING_REQUIRED`.
5. You approve the device on the Gateway host: `openclaw devices approve`.
6. The Gateway returns a device token. The app stores it in the Keychain and
   reconnects without further approval.

## TLS and certificate pinning

The Gateway can serve `wss://`. When it uses a self-signed certificate, iOS will not
trust it through the system trust store, so this client **pins** the certificate
instead: the SHA-256 fingerprint of the peer certificate must match the configured
pin, or the connection is refused. This is the same approach the upstream gateway
client takes.

The pin accepts the forms Apple and OpenSSL print:

```
CC:F2:87:7B:17:10:33:...:51:B4
sha256:CCF2877B...
```

Find the Gateway's fingerprint with:

```bash
openssl x509 -in ~/.openclaw/gateway/tls/gateway-cert.pem -noout -fingerprint -sha256
```

A certificate with `subjectAltName` entries for the host's IP address and its
`.local` names is recommended, otherwise hostname verification fails.

## Security model

**LAN enforcement.** `LANPolicy` refuses:

| Condition | Result |
| --- | --- |
| Public IPv4/IPv6 literal | rejected |
| Hostname resolving to any public address | rejected |
| Hostname resolving to a mix of public and private addresses | rejected |
| Plaintext `ws://` to a non-loopback address | rejected (use `wss://`) |
| Unresolvable host | rejected |

The check runs against the **resolved** addresses, not just the name you typed, so a
hostname that resolves to a public IP is caught. A DNS answer that mixes local and
public addresses is rejected outright, because that is a DNS-rebinding shape.

**Device identity.** The app holds a per-install Ed25519 key pair. The device ID is
`sha256(raw public key)` in lowercase hex, matching the Gateway's own derivation.
The private key never leaves the phone.

**Least privilege.** The app requests only `operator.read` and `operator.write`. It
never requests `operator.admin` or `operator.pairing`, so a compromised phone cannot
reconfigure your Gateway or approve other devices.

**Storage.** The private key and device token live in the Keychain with
`kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly` — not restored to another device,
not readable while the phone is locked.

**Traffic.** Plaintext WebSocket is allowed only to loopback. For a LAN Gateway,
enable TLS and the app uses `wss://`.

## Building it

**The app target needs a Mac with Xcode.** The protocol core builds and tests
anywhere Swift runs, including Linux.

```bash
./scripts/check.sh        # builds, tests, and generates the Xcode project
open App/OpenClawLAN.xcodeproj
```

The Xcode project is generated from `App/project.yml` by
[XcodeGen](https://github.com/yonaskolb/XcodeGen), so install it once with
`brew install xcodegen`. The generated project is not committed.

See **[BUILDING.md](BUILDING.md)** for the full walkthrough: Xcode setup, signing,
pointing the app at your Gateway, and approving the device.

## Setup

### 1. Make the Gateway reachable on your LAN

The Gateway binds to loopback by default. OpenClaw's config lives at
`~/.openclaw/openclaw.json`:

```bash
openclaw config set gateway.bind lan
```

`lan` binds `0.0.0.0`, so the Gateway is reachable from any interface on the host.
Keep `gateway.auth.mode` set to `token` (the default) — the phone pairs with a device
token, and the shared token is only used for the first handshake.

Restart the Gateway:

```bash
openclaw gateway restart
```

> **Do not expose this port to the internet.** The app enforces LAN-only on its own
> side, but the Gateway itself is what the network exposes. Keep it on a trusted
> home network, and put it behind TLS if you use a Wi-Fi network you do not control.

### 2. Find the Gateway address

```bash
hostname -I
```

Use one of the host's LAN addresses, e.g. `192.168.1.50`. If your Gateway advertises
Bonjour, the app can also use a `.local` name such as `openclaw.local`.

### 3. Build and run the app

See [BUILDING.md](BUILDING.md) for the complete walkthrough. The short version:
generate the Xcode project and open it (Xcode 16 or later):

```bash
brew install xcodegen      # once
./scripts/generate-xcodeproj.sh   # writes App/OpenClawLAN.xcodeproj
open App/OpenClawLAN.xcodeproj
```

Select your team under Signing & Capabilities, then run on a device. The project
depends on the local Swift package at the repository root, so the protocol core is
the same code the tests exercise.

In the app's **Settings → Gateway**:

- **Host** — your Gateway's LAN address
- **Port** — `18789`
- **Use TLS** — on if your Gateway has TLS enabled, off for a trusted home LAN
- **Gateway token or password** — optional; only needed if your Gateway requires the
  shared secret for the first handshake

### 4. Approve the device

On the Gateway host:

```bash
openclaw devices list
openclaw devices approve
```

The app reconnects on its own once the device is approved.

## Building the core on Linux

The protocol core builds and tests without Xcode:

```bash
swift build
swift test
```

## Project layout

```
Sources/OpenClawLANCore/
  Protocol/Frames.swift          Wire frame types and a lossless JSON tree
  Protocol/JSONFrameAssembler.swift  Reassembles frames split across text pieces
  Security/DeviceIdentity.swift  Ed25519 keypair, device ID fingerprint, Keychain-safe record
  Security/DeviceAuthPayload.swift  The v3 signed payload the Gateway verifies
  Security/LANPolicy.swift       LAN-only enforcement
  Transport/WebSocketTransport.swift  WebSocket client
  Transport/HostResolver.swift   DNS resolution used by the LAN check
  Client/GatewayClient.swift     Handshake, pairing, request/response, events
  Client/ChatAPI.swift           chat.send / chat.history / sessions.*
  Client/CredentialStore.swift   Credential storage protocol + in-memory store

App/Sources/
  OpenClawLANApp.swift           App entry point
  ChatModel.swift                Connection state, sessions, transcript
  ChatView.swift                 SwiftUI chat screen
  KeychainCredentialStore.swift  Keychain-backed credential storage

Tests/OpenClawLANCoreTests/
  DeviceAuthTests.swift          Payload format, fingerprint, signature
  LANPolicyTests.swift           LAN enforcement rules
  JSONFrameAssemblerTests.swift  Frame reassembly
  MessageTextTests.swift         Message text extraction
  LiveGatewayTests.swift         Live handshake (opt-in)
  LiveChatRoundTripTests.swift   Live chat round-trip (opt-in)

Sources/oclan-diag/              Diagnostic CLI for live protocol checks
scripts/generate-xcodeproj.sh    Regenerates App/OpenClawLAN.xcodeproj with XcodeGen
scripts/verify-live-gateway.sh   Runs the live Gateway tests
```

## Protocol notes

The client targets Gateway wire protocol version 4 and sends
`minProtocol: 4, maxProtocol: 4`.

The device-auth payload is the string the Gateway verifies:

```
v3|deviceId|clientId|clientMode|role|scopes|signedAtMs|token|nonce|platform|deviceFamily
```

Fields are joined with `|`. `scopes` are comma-joined in request order. `platform`
and `deviceFamily` are lowercased and trimmed. `signedAt` is the Gateway's
challenge `ts`, not the local clock.

### Two things that are easy to get wrong

**Frames can arrive in pieces.** The `hello-ok` payload is large enough that some
WebSocket implementations deliver it as several text fragments, so the second
fragment starts mid-array. A client that decodes each fragment on its own sees
broken JSON and the handshake never completes. `JSONFrameAssembler` scans for
balanced top-level JSON objects, tracking string and escape state, and reassembles
before decoding.

**`chat` events need a subscription.** The Gateway only delivers `chat` events for
sessions the connection has subscribed to with `sessions.messages.subscribe`. The
parameter is `key`, not `sessionKey`. Deltas carry `deltaText`, and set `replace:
true` when the stream restarts and the text should replace the previous snapshot
rather than append to it.

## Setup codes

The easiest way to configure the app is to paste a setup code instead of typing
settings by hand. A setup code is base64-encoded JSON produced by `openclaw qr`:

```json
{
  "url": "wss://10.1.30.110:18789",
  "bootstrapToken": "...",
  "expiresAtMs": 1798777620766,
  "tlsFingerprint": "23d9297f..."
}
```

It carries the address, a short-lived pairing token, the expiry, and the TLS
certificate fingerprint. Because the fingerprint comes with the code, the app never
has to be told to trust an unknown certificate.

Notes:

- The code is base64 **without padding**, and may use the URL-safe alphabet.
- The `bootstrapToken` is sent as `auth.bootstrapToken`. It is not the shared
  Gateway token or password.
- Setup codes are single use. Once consumed, create a new one.

### Minting a setup code

Run `openclaw qr --json` **without `--url`**:

```bash
openclaw qr --json | python3 -c 'import json,sys; print(json.load(sys.stdin)["setupCode"])'
```

`openclaw qr` only embeds `tlsFingerprint` when it resolves the gateway URL from
the `gateway.bind` source. Passing `--url` switches the source to
`plugins.entries.device-pair.config.publicUrl` and the fingerprint is **silently
omitted**, producing a code that cannot be pinned and fails the pin assertion in
`LiveSetupCodeTests`.

If you save the code to a file, store **only the raw code**. The live test reads
the entire file and decodes it, so a header line breaks it:

```bash
# raw code only - scripts can read this
openclaw qr --json | python3 -c 'import json,sys; print(json.load(sys.stdin)["setupCode"])' \
  > ~/openclaw-lan-setup.txt
```

### Pairing still needs approval

Setup-code pairing normally auto-approves. If the device was removed from the
Gateway (or the request is rejected), approve it on the host:

```bash
openclaw devices list --json      # pending[].requestId
openclaw devices approve <requestId>
```

## Installing on your iPad

Two routes:

- **With a Mac** — see [BUILDING.md](BUILDING.md). Open the project, pick your
  team, run on the device.
- **Without a Mac** — see [SIGNING.md](SIGNING.md). CI produces a signed `.ipa`
  you can sideload with Sideloadly or AltStore. The device job skips itself
  until Apple signing secrets are configured.

## Continuous integration

Every push runs two jobs on GitHub Actions:

- **Core (Linux)** — builds and tests the protocol core.
- **iOS App (macOS)** — installs XcodeGen, generates the Xcode project, and compiles
  the app target for the iOS Simulator on Xcode 26.6.
- **App smoke test (simulator)** — boots an iPhone simulator, installs the built app,
  and launches it. This catches launch-time failures that compiling does not.
- **Signed device build (.ipa)** — produces an installable `.ipa` when Apple signing
  secrets are configured (see [SIGNING.md](SIGNING.md)). Skipped otherwise.

The macOS job is what proves the SwiftUI code compiles, since Apple ships the iOS
SDK only with Xcode. It needs no Apple Developer account.

## Verifying it works

The core is tested against a real Gateway, not only against mocks:

```bash
swift test                       # 59 offline tests
scripts/verify-live-gateway.sh   # handshake + chat round-trip against a live Gateway
```

A diagnostic client prints each step of the protocol:

```bash
swift run oclan-diag ws://127.0.0.1:18789 <token>
```

It walks through the handshake, lists sessions, subscribes to the live event stream,
sends a message, replays the same `idempotencyKey` to prove no second run starts,
and reads the transcript back.

### What the live checks confirmed

- The Gateway logs `client connected ... client=openclaw-ios mode=ui role=operator`
  and `device pairing auto-approved`, so the device identity and signature are accepted.
- `hello-ok` returns protocol 4 with scopes `operator.read, operator.write` and a
  device token.
- `chat.send` returns a `runId`; replaying the same `idempotencyKey` returns the same
  `runId` and does not start a second run.
- `sessions.messages.subscribe` delivers `chat` events with `state: "delta"` and a
  `deltaText` field, plus `replace: true` when the stream restarts.

## Limitations

- Text only. No attachments, images, voice, or location.
- No push notifications. The app must be open to receive messages, because delivery
  is a live socket. If you want background delivery, that needs APNs, which needs an
  Apple Developer account and a Gateway push configuration.
- One Gateway at a time.
- The official app is a better fit if you want camera, watch, HealthKit, or push.

## License

MIT. See [LICENSE](LICENSE).
