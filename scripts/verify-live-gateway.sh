#!/usr/bin/env bash
# Verifies the client's handshake against a live OpenClaw Gateway.
#
# Usage:
#   scripts/verify-live-gateway.sh [ws://host:port]
#
# The Gateway must be running. On the first run the Gateway answers
# PAIRING_REQUIRED; approve the device and run this script again.
set -euo pipefail

cd "$(dirname "$0")/.."

URL="${1:-ws://127.0.0.1:18789}"
TOKEN="${OPENCLAW_GATEWAY_TOKEN:-${OPENCLAW_GATEWAY_AUTH_TOKEN:-}}"

export OPENCLAW_GATEWAY_TEST_URL="$URL"
if [[ -n "$TOKEN" ]]; then
  export OPENCLAW_GATEWAY_TEST_TOKEN="$TOKEN"
fi

exec swift test --filter LiveGatewayTests "$@"
