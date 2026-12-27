#!/usr/bin/env bash

set -euo pipefail

OUT="evidence/raw/explorer"
REPORT="analysis/dvp-stage-summary.txt"

: > "$REPORT"

for LABEL in offer settlement; do
    {
        echo
        echo "=================================================="
        echo "STAGE: $LABEL"
        echo "=================================================="

        TX="$OUT/$LABEL.json"
        LOGS="$OUT/$LABEL-logs.json"

        if [ ! -s "$TX" ]; then
            echo "TRANSACTION FILE MISSING: $TX"
            continue
        fi

        echo
        echo "--- TRANSACTION SUMMARY ---"

        jq '{
          hash,
          block,
          timestamp,
          status,
          from: (.from.hash // .from),
          to: (.to.hash // .to),
          value,
          gas_used,
          gas_price,
          fee,
          method,
          result
        }' "$TX"

        echo
        echo "--- EVENT INVENTORY ---"

        if [ ! -s "$LOGS" ]; then
            echo "EVENT LOG FILE MISSING: $LOGS"
            continue
        fi

        jq -r '
          (.items // .result // .) |
          if type == "array" then
            .[] |
            [
              (.index // ""),
              (.decoded.method_call // .method_call // "UNDECODED"),
              (.address.name // .address.hash // "UNKNOWN")
            ] | @tsv
          else
            "Unexpected log response structure"
          end
        ' "$LOGS"

        echo
        echo "--- EVENT COUNT ---"

        jq '(.items // .result // .) | length' "$LOGS"

        echo
        echo "--- DECODED EVENT PARAMETERS ---"

        jq '
          (.items // .result // .) |
          if type == "array" then
            map({
              index,
              event: (.decoded.method_call // .method_call // "UNDECODED"),
              parameters: [
                (.decoded.parameters // [])[]
                | select(
                    .name != "ciphertextI" and
                    .name != "ciphertextII"
                  )
                | {
                    name,
                    type,
                    value
                  }
              ]
            })
          else .
          end
        ' "$LOGS"

        echo
        echo "--- ENCRYPTED NOTE BYTE LENGTHS ---"

        jq '
          [
            (.items // .result // .)[]?
            | select(
                (.decoded.method_call // "") |
                startswith("EncryptedNote")
              )
            | {
                index,
                vaultId: (
                  [.decoded.parameters[]? | select(.name == "vaultId") | .value][0]
                ),
                commitment: (
                  [.decoded.parameters[]? | select(.name == "commitment") | .value][0]
                ),
                ciphertextI_bytes: (
                  (([.decoded.parameters[]? | select(.name == "ciphertextI") | .value][0] // "0x" | length) - 2) / 2
                ),
                ciphertextII_bytes: (
                  (([.decoded.parameters[]? | select(.name == "ciphertextII") | .value][0] // "0x" | length) - 2) / 2
                )
              }
          ]
        ' "$LOGS"

    } 2>&1 | tee -a "$REPORT"
done

echo
echo "===== REPORT SAVED ====="
echo "$REPORT"

echo
echo "===== REPORT CHECKSUM ====="
sha256sum "$REPORT"

echo
echo "===== RAW EVIDENCE CHECKSUMS ====="
sha256sum "$OUT"/offer.json "$OUT"/offer-logs.json \
          "$OUT"/settlement.json "$OUT"/settlement-logs.json 2>&1

echo
echo "===== GIT STATUS ====="
git status --short
