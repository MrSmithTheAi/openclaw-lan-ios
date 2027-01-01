#!/usr/bin/env bash
# Runs the live Gateway tests, generating a fresh setup code first.
#
# Setup codes are single use, so the setup-code test needs a new one for every run.
# This script takes care of that.
#
# Usage:
#   scripts/verify-live-gateway.sh [ws://host:port]
#
# The Gateway must be running and reachable.

set -euo pipefail

cd "$(dirname "$0")/.."

URL="${1:-ws://127.0.0.1:18789}"
CODE_FILE="${OPENCLAW_GATEWAY_TEST_SETUP_CODE_FILE:-/tmp/openclaw-setup-code.txt}"

# The shared Gateway token, if one is configured. The gateway reads it from
# OPENCLAW_GATEWAY_AUTH_TOKEN_4 (or the equivalent) in the service environment.
TOKEN="${OPENCLAW_GATEWAY_TOKEN:-${OPENCLAW_GATEWAY_AUTH_TOKEN_4:-${OPENCLAW_GATEWAY_AUTH_TOKEN:-}}}"

export OPENCLAW_GATEWAY_TEST_URL="$URL"
export OPENCLAW_GATEWAY_TEST_SETUP_CODE_FILE="$CODE_FILE"
if [[ -n "$TOKEN" ]]; then
  export OPENCLAW_GATEWAY_TEST_TOKEN="$TOKEN"
fi

# A fresh setup code, so the setup-code test has one that has not been used.
if command -v openclaw >/dev/null 2>&1; then
  openclaw qr --json 2>/dev/null | python3 -c \
    'import json,sys; print(json.load(sys.stdin)["setupCode"])' > "$CODE_FILE" || true
fi

# The live tests reuse ONE persisted device identity (see FileCredentialStore), so
# they need that device to still be paired. If it was removed, the tests fail with
# "pairing required: device is not approved yet".
#
# The pending pairing request only EXISTS AFTER a client tries to connect, so a
# single pre-flight approval finds nothing. Instead: run the suite once, approve
# anything it left pending, then run it again. The second run is the real result.
approve_pending_test_pairings() {
  command -v openclaw >/dev/null 2>&1 || return 0
  local pending_ids
  pending_ids="$(openclaw devices list --json 2>/dev/null | python3 -c \
    'import json,sys
try:
    d = json.load(sys.stdin)
except Exception:
    raise SystemExit(0)
for p in d.get("pending") or []:
    if p.get("clientId") == "openclaw-ios":
        rid = p.get("requestId")
        if rid:
            print(rid)' || true)"
  [[ -z "$pending_ids" ]] && return 0
  local rid
  while read -r rid; do
    [[ -z "$rid" ]] && continue
    echo "approving pending pairing $rid"
    openclaw devices approve "$rid" >/dev/null 2>&1 || true
  done <<< "$pending_ids"
}

# The TLS fingerprint, when the Gateway serves wss:// with a self-signed certificate.
if [[ -f "$HOME/.openclaw/gateway/tls/gateway-cert.pem" ]]; then
  export OPENCLAW_GATEWAY_TEST_TLS_PIN="$(openssl x509 \
    -in "$HOME/.openclaw/gateway/tls/gateway-cert.pem" -noout -fingerprint -sha256 \
    | sed 's/.*=//')"
fi

# The URL argument is consumed above; anything left is forwarded to swift test.
shift || true

# First pass: may leave a pending pairing request if the persisted test device
# was removed. Second pass: after approving, everything should pass.
if swift test --filter Live "$@"; then
  exit 0
fi

echo "First pass failed; checking for a pending test pairing to approve..."
approve_pending_test_pairings

echo "Re-running live tests after approval..."
swift test --filter Live "$@"
