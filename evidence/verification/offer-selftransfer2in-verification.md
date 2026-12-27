# Offer-Side SelfTransfer2in Proof Verification

Date: 2026-12-26

## Verification result

Result: TRUE

The deployed verifier returned `true` through the Blockscout
Read Contract interface after the proof tuple and public inputs
were entered manually.

## Contract details

Verifier: 0xea857e38a34636ae707a95a66ac7d7760e4019be
Verifier name: SelfTransfer2inVerifier
PinnedVerifier slot: 11
Function: verify
Function selector: 0xffaee644
Public inputs: 13

## Transaction context

Transaction:
0x48055891069e1ba0f575a6e92b9b40c21b8f84b47d3930d0fe1208800ce70eb1

Nested operation: SharedVault.transferV2

Decoded proof source:
evidence/raw/contracts/offer-transferV2-decoded.json

Verification calldata:
evidence/raw/contracts/offer-selftransfer2in-verify-calldata-corrected.hex

Verification calldata SHA-256 (without trailing newline):
68c14174b6ad990c1db0680da6efb0f2994a2c67980c0ca31d0b82be30f3443f

## Observation method

Manual read-only call through the Blockscout contract interface.

The user reported that the displayed result was:

(bool): true

No blockchain transaction was submitted.

## Interpretation

The deployed SelfTransfer2inVerifier accepted the supplied proof
and its 13 public inputs.

This establishes successful verification of this specific proof.
It does not establish verification of the other three proofs or
the correctness of the complete DvP workflow.

## Evidence limitation

The result was observed in the Blockscout UI and reported by the
user. A raw machine-readable response from the UI was not captured.
