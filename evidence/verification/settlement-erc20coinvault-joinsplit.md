# Settlement-Side ERC20 JoinSplit Proof

Date: 2026-12-26

## Result

Status: DECODED — NOT INDEPENDENTLY VERIFIED

No manual verification call was performed.

## Transaction context

Transaction:
0x9e0730a4df5ef91d13786b9e838d1fae1a88b652c19e1340b20bb2b591b7eb73

Nested operation: Erc20CoinVault.transferV2

Target: 0x97b5d78DBe06D8c8c843f87b5Aa2d8587b890795

Selector: 0xaacd552c

## Decoded receipt

Inputs: 1
Outputs: 2
Public inputs: 8
Proof coordinates: 8
ciphertextI: 2 entries, each 1088 bytes
ciphertextII: 2 entries, each 108 bytes

## Verification-key selection

SharedVault.sol, function _verificationKeyId:
For m == 2, n == 1, and statement length 8, returns VK_ID_ERC20_JOINSPLIT.

Erc20CoinVault.sol declares:
VK_ID_ERC20_JOINSPLIT = 0.

The source comment identifies slot 0 as the 1-input / 2-output retail payment circuit.

Therefore, this receipt selects legacy verification-key slot 0.

## Evidence artifacts

Original transaction source:
evidence/raw/explorer/settlement.json

Extracted calldata:
evidence/raw/contracts/settlement-erc20coinvault-transferv2-calldata.hex

Decoded proof:
evidence/raw/contracts/settlement-erc20coinvault-transferv2-decoded.json

Calldata SHA-256:
3a6dc201e74ae9cc608effabb5d6e5c36dea0b6c8d9882d866483929ae4f1feb

Decoded JSON SHA-256:
eb523ba50451590c57cc6f4cec4d4f56f00c0f39660f39d121883255cb4b3eaa

## Evidence limitation

The proof was decoded from the preserved transaction calldata.
The verification-key slot was derived from the saved Solidity source.

The proof was not independently submitted to the deployed legacy verifier.
No claim is made that this specific proof returned true.
