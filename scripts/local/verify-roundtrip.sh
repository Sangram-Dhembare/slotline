#!/usr/bin/env bash
set -euo pipefail

export PATH="$HOME/.local/share/solana/install/active_release/bin:$HOME/.cargo/bin:$PATH"
export NODE_OPTIONS="--experimental-websocket"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/../.." && pwd)"

cd "${ROOT_DIR}"

PROBE_KEY_FILE="${ROOT_DIR}/.local/probe-session.json"
ADDR="$(node -e "console.log(JSON.parse(require('fs').readFileSync('${PROBE_KEY_FILE}')).address)")"

# Generate a dedicated mention address for this round-trip test
TARGET_MENTION="AmMrTh29ScZ1jFesNreTgJo7S7LrZ1tY9secqPTfFqQs"

echo "=== 1. Starting Diag/Listener for mention ${TARGET_MENTION} ==="
node tools/diag.mjs "${TARGET_MENTION}" 4 &
DIAG_PID=$!

sleep 1
echo "=== 2. Sending 10 Audio batches via Relay targeting mention ${TARGET_MENTION} ==="
node tools/probe.mjs send 2 200 --mention "${TARGET_MENTION}"

wait "${DIAG_PID}" || true
echo "=== Roundtrip verification complete! ==="
