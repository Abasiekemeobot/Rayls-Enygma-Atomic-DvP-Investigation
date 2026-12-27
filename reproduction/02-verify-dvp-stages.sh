#!/usr/bin/env bash

set -u

BASE="https://testnet-explorer.rayls.com/api/v2"
OUT="evidence/raw/explorer"

OFFER="0x48055891069e1ba0f575a6e92b9b40c21b8f84b47d3930d0fe1208800ce70eb1"
SETTLEMENT="0x9e0730a4df5ef91d13786b9e838d1fae1a88b652c19e1340b20bb2b591b7eb73"

for ENTRY in "offer:$OFFER" "settlement:$SETTLEMENT"; do
    LABEL="${ENTRY%%:*}"
    HASH="${ENTRY#*:}"

    echo
    echo "=========================================="
    echo "STAGE: $LABEL"
    echo "HASH: $HASH"
    echo "=========================================="

    curl -sS --retry 2 \
      -D "$OUT/$LABEL.headers" \
      -o "$OUT/$LABEL.json" \
      -w "Transaction HTTP status: %{http_code}\n" \
      "$BASE/transactions/$HASH"

    curl -sS --retry 2 \
      -D "$OUT/$LABEL-logs.headers" \
      -o "$OUT/$LABEL-logs.json" \
      -w "Logs HTTP status: %{http_code}\n" \
      "$BASE/transactions/$HASH/logs"

    echo
    echo "--- TRANSACTION SUMMARY ---"

    if jq -e . "$OUT/$LABEL.json" >/dev/null 2>&1; then
      jq '{
        hash,
        block,
        timestamp,
        status,
        from,
        to,
        value,
        fee,
        gas_used,
        gas_price,
        method,
        result
      }' "$OUT/$LABEL.json"
    else
      echo "Transaction response was not valid JSON:"
      sed -n '1,25p' "$OUT/$LABEL.json"
    fi

    echo
    echo "--- EVENT LOG SUMMARY ---"

    if jq -e . "$OUT/$LABEL-logs.json" >/dev/null 2>&1; then
      jq 'if type == "array" then
        map({
          address,
          block_number,
          transaction_hash,
          topics,
          data
        })
      else . end' "$OUT/$LABEL-logs.json"
    else
      echo "Log response was not valid JSON:"
      sed -n '1,25p' "$OUT/$LABEL-logs.json"
    fi

    echo
    echo "--- FILE CHECKSUMS ---"
    sha256sum "$OUT/$LABEL.json" "$OUT/$LABEL-logs.json"
done

echo
echo "=========================================="
echo "GIT STATUS"
git status --short
