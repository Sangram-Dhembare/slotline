#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/../.." && pwd)"
LOCAL_DIR="${ROOT_DIR}/.local"
LEDGER_DIR="${SLOTLINE_LEDGER:-${HOME}/.slotline/ledger}"
PID_FILE="${LOCAL_DIR}/validator.pid"

if [ -f "${PID_FILE}" ]; then
  PID="$(cat "${PID_FILE}")"
  if kill -0 "${PID}" 2>/dev/null; then
    echo "Stopping validator (PID: ${PID})..."
    kill "${PID}"
    # Wait for process to exit
    for i in {1..15}; do
      if ! kill -0 "${PID}" 2>/dev/null; then
        break
      fi
      sleep 1
    done
    if kill -0 "${PID}" 2>/dev/null; then
      echo "Validator did not stop gracefully; sending SIGKILL..."
      kill -9 "${PID}" 2>/dev/null || true
    fi
  else
    echo "No process running with PID ${PID}."
  fi
  rm -f "${PID_FILE}"
fi

echo "Removing local ledger directory..."
rm -rf "${LEDGER_DIR}"
echo "Local validator reset complete."
