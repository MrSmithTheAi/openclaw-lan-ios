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

# The TLS fingerprint, when the Gateway serves wss:// with a self-signed certificate.
if [[ -f "$HOME/.openclaw/gateway/tls/gateway-cert.pem" ]]; then
  export OPENCLAW_GATEWAY_TEST_TLS_PIN="$(openssl x509 \
    -in "$HOME/.openclaw/gateway/tls/gateway-cert.pem" -noout -fingerprint -sha256 \
    | sed 's/.*=//')"
fi

# The URL argument is consumed above; anything left is forwarded to swift test.
shift || true

exec swift test --filter Live "$@"
