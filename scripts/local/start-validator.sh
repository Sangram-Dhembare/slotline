#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/../.." && pwd)"
LOCAL_DIR="${ROOT_DIR}/.local"
# Note: Use Linux native filesystem (ext4) for ledger so Unix domain sockets (admin.rpc) work in WSL
LEDGER_DIR="${SLOTLINE_LEDGER:-${HOME}/.slotline/ledger}"
PID_FILE="${LOCAL_DIR}/validator.pid"
RPC_PORT=8899
WS_PORT=8900
FAUCET_PORT=9900

mkdir -p "${LOCAL_DIR}"

# 1. Check if port is already in use
if command -v ss >/dev/null 2>&1; then
  if ss -tuln | grep -q ":${RPC_PORT}\b"; then
    echo "ERROR: Port ${RPC_PORT} is already in use. Refusing to start validator." >&2
    exit 1
  fi
elif command -v nc >/dev/null 2>&1; then
  if nc -z 127.0.0.1 "${RPC_PORT}" 2>/dev/null; then
    echo "ERROR: Port ${RPC_PORT} is already in use. Refusing to start validator." >&2
    exit 1
  fi
fi

# 2. Check if already running via PID file
if [ -f "${PID_FILE}" ]; then
  OLD_PID="$(cat "${PID_FILE}")"
  if kill -0 "${OLD_PID}" 2>/dev/null; then
    echo "ERROR: Validator already running with PID ${OLD_PID}." >&2
    exit 1
  else
    rm -f "${PID_FILE}"
  fi
fi

# 3. Detect if --alpenglow is supported
VALIDATOR_BIN="$(which solana-test-validator 2>/dev/null || echo "$HOME/.local/share/solana/install/active_release/bin/solana-test-validator")"
EXTRA_FLAGS=()
if "${VALIDATOR_BIN}" --help 2>&1 | grep -q -- '--alpenglow'; then
  EXTRA_FLAGS+=("--alpenglow")
fi

echo "Starting solana-test-validator..."
nohup "${VALIDATOR_BIN}" \
  --reset \
  --ledger "${LEDGER_DIR}" \
  --ticks-per-slot 32 \
  --rpc-port "${RPC_PORT}" \
  --faucet-port "${FAUCET_PORT}" \
  --faucet-sol 100000 \
  "${EXTRA_FLAGS[@]}" </dev/null > "${LOCAL_DIR}/validator.log" 2>&1 &

VALIDATOR_PID=$!
disown "${VALIDATOR_PID}" 2>/dev/null || true
echo "${VALIDATOR_PID}" > "${PID_FILE}"
echo "Validator process started with PID ${VALIDATOR_PID}."

# 4. Poll getHealth
echo "Waiting for validator RPC to be healthy on port ${RPC_PORT}..."
HEALTH_OK=0
for i in {1..30}; do
  if [ ! -d "/proc/${VALIDATOR_PID}" ]; then
    echo "ERROR: Validator process died unexpectedly. Check ${LOCAL_DIR}/validator.log" >&2
    rm -f "${PID_FILE}"
    exit 1
  fi
  HEALTH_STATUS="$(curl -s -m 2 -X POST -H 'Content-Type: application/json' -d '{"jsonrpc":"2.0","id":1,"method":"getHealth"}' "http://127.0.0.1:${RPC_PORT}" 2>/dev/null || true)"
  if echo "${HEALTH_STATUS}" | grep -q '"result":"ok"'; then
    HEALTH_OK=1
    break
  fi
  sleep 1
done

if [ "${HEALTH_OK}" -ne 1 ]; then
  echo "ERROR: Timed out waiting for validator health." >&2
  exit 1
fi

echo "=========================================="
echo "Solana Test Validator is ready!"
echo "RPC URL:       http://127.0.0.1:${RPC_PORT}"
echo "WebSocket URL: ws://127.0.0.1:${WS_PORT}"
echo "Faucet Port:   ${FAUCET_PORT}"
echo "PID:           ${VALIDATOR_PID} (stored in ${PID_FILE})"
echo "=========================================="
