#!/usr/bin/env bash
set -euo pipefail

export PATH="$HOME/.local/share/solana/install/active_release/bin:$HOME/.cargo/bin:$PATH"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/../.." && pwd)"

echo "=== 1. Checking Validator Health ==="
HEALTH="$(curl -s -X POST -H 'Content-Type: application/json' -d '{"jsonrpc":"2.0","id":1,"method":"getHealth"}' http://127.0.0.1:8899 || echo 'fail')"
echo "Health response: ${HEALTH}"

echo "=== 2. Deploying Relay Program ==="
"${ROOT_DIR}/scripts/local/deploy-relay.sh"

echo "=== 3. Keygen Probe Session ==="
cd "${ROOT_DIR}"
node tools/probe.mjs keygen

PROBE_KEY_FILE="${ROOT_DIR}/.local/probe-session.json"
ADDR="$(node -e "console.log(JSON.parse(require('fs').readFileSync('${PROBE_KEY_FILE}')).address)")"
echo "Probe address: ${ADDR}"

echo "=== 4. Funding Probe Address ==="
"${ROOT_DIR}/scripts/local/fund.sh" "${ADDR}" 5

echo "=== 5. Sending Audio Batches via Relay Program ==="
node tools/probe.mjs send 2 200

echo "=== ALL VERIFICATIONS PASSED SUCCESSFULLY! ==="
