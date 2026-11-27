#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/../.." && pwd)"
RPC_URL="${RPC_URL:-http://127.0.0.1:8899}"
RELAY_DIR="${ROOT_DIR}/programs/relay"
SO_PATH="${RELAY_DIR}/target/deploy/slotline_relay.so"
KEYPAIR_PATH="${RELAY_DIR}/target/deploy/slotline_relay-keypair.json"
CONFIG_FILE="${ROOT_DIR}/config/dev.json"

export PATH="$HOME/.local/share/solana/install/active_release/bin:$HOME/.cargo/bin:$PATH"

# 1. Mainnet safety check
if [[ "${RPC_URL}" == *"mainnet"* ]] && [ "${ALLOW_MAINNET:-0}" != "1" ]; then
  echo "ERROR: Refusing to deploy to mainnet without ALLOW_MAINNET=1." >&2
  exit 1
fi

# 2. Check RPC health
echo "Checking RPC at ${RPC_URL}..."
if ! curl -s -m 3 -X POST -H 'Content-Type: application/json' -d '{"jsonrpc":"2.0","id":1,"method":"getHealth"}' "${RPC_URL}" | grep -q '"result":"ok"'; then
  echo "ERROR: Validator RPC is not healthy at ${RPC_URL}. Please start it first with scripts/local/start-validator.sh" >&2
  exit 1
fi

# 3. Build if not already built
if [ ! -f "${SO_PATH}" ]; then
  echo "Building relay program via cargo-build-sbf..."
  (cd "${RELAY_DIR}" && cargo build-sbf)
fi

# 4. Generate keypair if not present
if [ ! -f "${KEYPAIR_PATH}" ]; then
  echo "Generating program keypair at ${KEYPAIR_PATH}..."
  solana-keygen new --no-bip39-passphrase -o "${KEYPAIR_PATH}" --force
fi

PROGRAM_ID="$(solana-keygen pubkey "${KEYPAIR_PATH}")"
echo "Deploying slotline-relay (Program ID: ${PROGRAM_ID}) to ${RPC_URL}..."

solana program deploy "${SO_PATH}" \
  --program-id "${KEYPAIR_PATH}" \
  --url "${RPC_URL}"

echo "Relay deployed successfully!"
echo "Program ID: ${PROGRAM_ID}"

# 5. Update config/dev.json
if [ -f "${CONFIG_FILE}" ]; then
  if command -v node >/dev/null 2>&1; then
    node -e "
      const fs = require('fs');
      const cfg = JSON.parse(fs.readFileSync('${CONFIG_FILE}', 'utf8'));
      cfg.RELAY_PROGRAM_ID = '${PROGRAM_ID}';
      fs.writeFileSync('${CONFIG_FILE}', JSON.stringify(cfg, null, 2) + '\n');
    "
    echo "Updated ${CONFIG_FILE} with RELAY_PROGRAM_ID = ${PROGRAM_ID}"
  elif command -v python3 >/dev/null 2>&1; then
    python3 -c "
import json
with open('${CONFIG_FILE}', 'r') as f:
    cfg = json.load(f)
cfg['RELAY_PROGRAM_ID'] = '${PROGRAM_ID}'
with open('${CONFIG_FILE}', 'w') as f:
    json.dump(cfg, f, indent=2)
    f.write('\n')
"
    echo "Updated ${CONFIG_FILE} with RELAY_PROGRAM_ID = ${PROGRAM_ID}"
  fi
fi

echo "=========================================="
echo "Deployment Complete:"
echo "Cluster:    ${RPC_URL}"
echo "Program ID: ${PROGRAM_ID}"
echo "=========================================="
