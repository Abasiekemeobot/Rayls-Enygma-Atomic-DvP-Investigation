#!/usr/bin/env bash
set -euo pipefail

cd /workspaces/Rayls-Enygma-Atomic-DvP-Investigation

python3 - <<'PY'
import json
import urllib.request
import hashlib
from pathlib import Path
from Crypto.Hash import keccak

rpc = "https://testnet-rpc.rayls.com"
verifier = "0xa943494e4ab918d959b15786d87da911c5788260"
out = Path("evidence/raw/contracts/verifier/reads")
out.mkdir(parents=True, exist_ok=True)

def selector(signature):
    h = keccak.new(digest_bits=256)
    h.update(signature.encode())
    return h.hexdigest()[:8]

calls = [
    ("slot-0", "verifiers(uint256)", 0),
    ("slot-16", "verifiers(uint256)", 16),
    ("slot-17", "verifiers(uint256)", 17),
    ("legacy-address", "LEGACY()", None),
    ("legacy-retired", "legacyRetired()", None),
    ("owner", "owner()", None),
]

for name, signature, slot in calls:
    data = "0x" + selector(signature)
    if slot is not None:
        data += format(slot, "064x")

    payload = json.dumps({
        "jsonrpc": "2.0",
        "method": "eth_call",
        "params": [{"to": verifier, "data": data}, "latest"],
        "id": 1
    }).encode()

    request = urllib.request.Request(
        rpc,
        data=payload,
        headers={"Content-Type": "application/json"}
    )

    print(f"\n===== {name}: {signature} =====")

    try:
        with urllib.request.urlopen(request, timeout=30) as response:
            body = response.read()
            headers = str(response.status) + "\n" + str(response.headers)
    except Exception as exc:
        body = json.dumps({"request_error": str(exc)}).encode()
        headers = "REQUEST FAILED\n" + str(exc)

    json_path = out / f"{name}.json"
    headers_path = out / f"{name}.headers"

    json_path.write_bytes(body)
    headers_path.write_text(headers)

    print(body.decode(errors="replace"))
    print("JSON SHA-256:", hashlib.sha256(body).hexdigest())
    print("Headers SHA-256:",
          hashlib.sha256(headers.encode()).hexdigest())

PY
