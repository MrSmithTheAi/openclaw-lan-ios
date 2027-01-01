# Trusting the Gateway certificate on iPhone and iPad

The Gateway terminates TLS itself with a certificate that is **not** issued by a
public CA. There are two ways to make an iPhone accept it.

## Option A — install the LAN root CA (recommended for Safari and the PWA)

The Gateway serves a certificate issued by a local root CA, `OpenClaw LAN Root CA`.
Install that CA once on the phone and every TLS client on it — Safari, the Control
UI PWA, and this app — trusts the Gateway normally.

On the Gateway host the CA lives at:

```
~/.openclaw/gateway/tls/ca-cert.pem
```

The Gateway is configured with:

```json
{
  "gateway": {
    "tls": {
      "enabled": true,
      "caPath": "~/.openclaw/gateway/tls/ca-cert.pem",
      "certPath": "~/.openclaw/gateway/tls/gateway-cert.pem",
      "keyPath": "~/.openclaw/gateway/tls/gateway-key.pem"
    }
  }
}
```

`caPath` is what makes the Gateway send the **full chain** (leaf plus CA). Without
it, the Gateway sends only the leaf and the phone cannot build a trust path.

### Install on the phone

1. Put `ca-cert.pem` somewhere the phone can fetch it. AirDrop it, or copy it to a
   web server the phone can reach.
2. On the phone, open the file. iOS offers to install a **configuration profile**.
3. Install it, then go to **Settings → General → VPN & Device Management** and
   enable the profile for the CA.
4. Go to **Settings → General → About → Certificate Trust Settings** and enable
   full trust for `OpenClaw LAN Root CA`.

Steps 3 and 4 are both required. Installing the profile alone is not enough —
iOS keeps the CA "untrusted" for TLS until you enable full trust.

> Do this only on a network you trust. A root CA can sign anything.

## Option B — certificate pinning (what this app does)

This app does **not** need the CA installed. It pins the leaf certificate's
SHA-256 fingerprint, and the fingerprint travels inside the setup code.

The Gateway's `gateway.tls.fingerprintSha256` is the pin it advertises over
Bonjour, and the setup code carries the same value as `tlsFingerprint`. The app
compares the presented certificate against the pin and refuses the connection on
a mismatch. See `Sources/OpenClawLANCore/Transport/CertificateValidator.swift`.

The pin only matters for the native app. The Control UI PWA runs in the browser and
relies on normal system trust, so it needs Option A.

## Getting a setup code that carries the pin

```bash
openclaw qr --json
```

`openclaw qr` includes the TLS fingerprint **only** when it resolves the Gateway
URL from the `gateway.bind` source. If you pass `--url`, the source becomes
`plugins.entries.device-pair.config.publicUrl` and the fingerprint is omitted,
producing a setup code that cannot be pinned.

So:

| Command | Result |
| --- | --- |
| `openclaw qr --json` | URL from `gateway.bind=lan`, **includes `tlsFingerprint`** |
| `openclaw qr --url wss://host:port --json` | URL as given, **no `tlsFingerprint`** |

Use the first form unless you specifically need a different URL.

## Verifying the chain on the host

```bash
openssl s_client -connect 10.1.30.110:18789 -servername openclaw.local -showcerts
openssl verify -CAfile ~/.openclaw/gateway/tls/ca-cert.pem \
  ~/.openclaw/gateway/tls/gateway-cert.pem
```

The leaf certificate must carry `CA:FALSE` and the root must carry `CA:TRUE`.
A self-signed leaf with `CA:FALSE` cannot be trusted by a browser or the PWA —
that is why the local CA exists.
