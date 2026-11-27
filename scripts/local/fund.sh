#!/usr/bin/env bash
set -euo pipefail

if [ "$#" -lt 1 ]; then
  echo "Usage: $0 <ADDRESS> [SOL_AMOUNT]" >&2
  exit 1
fi

ADDRESS="$1"
SOL_AMOUNT="${2:-2}"
RPC_URL="${RPC_URL:-http://127.0.0.1:8899}"

export PATH="$HOME/.local/share/solana/install/active_release/bin:$HOME/.cargo/bin:$PATH"

echo "Funding address ${ADDRESS} with ${SOL_AMOUNT} SOL on ${RPC_URL}..."

if command -v solana >/dev/null 2>&1; then
  solana airdrop "${SOL_AMOUNT}" "${ADDRESS}" --url "${RPC_URL}"
else
  LAMPORTS=$(( SOL_AMOUNT * 1000000000 ))
  RESPONSE="$(curl -s -X POST -H 'Content-Type: application/json' \
    -d "{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"requestAirdrop\",\"params\":[\"${ADDRESS}\",${LAMPORTS}]}" \
    "${RPC_URL}")"
  if echo "${RESPONSE}" | grep -q '"error"'; then
    echo "Airdrop failed: ${RESPONSE}" >&2
    exit 1
  fi
  echo "Airdrop requested: ${RESPONSE}"
fi

echo "Address funded successfully!"
