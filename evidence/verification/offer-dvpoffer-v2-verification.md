# Offer-Side DvpOfferV2 Proof Verification

Date: 2026-12-26

## Verification result

Result: TRUE

The deployed verifier returned `true` through the Blockscout
Read Contract interface after the proof tuple and public inputs
were entered manually.

## Contract details

Verifier: 0x95c1BcD4d9d40bFE39bCECa1F563c2C75458e963
Verifier name: DvpOfferV2Verifier
PinnedVerifier slot: 16
Circuit: DvpOfferV2
Function: verify
Function selector: 0xffaee644
Public inputs: 9

## Transaction context

Transaction:
0x48055891069e1ba0f575a6e92b9b40c21b8f84b47d3930d0fe1208800ce70eb1

Nested operation: RelayedPrivateSwaps.offer

Target contract: 0x6980b68Ba0e43636dEcA7335360A8c2915acdd40

Decoded proof source:
evidence/raw/contracts/offer-relayed-private-swaps-offer-decoded.json

Original nested-call calldata:
evidence/raw/contracts/offer-relayed-private-swaps-offer-calldata.hex

## Observation method

Manual read-only call through the Blockscout contract interface.

The user reported that the displayed result was:

(bool): true

No blockchain transaction was submitted.

## Interpretation

The deployed DvpOfferV2Verifier accepted the supplied proof
and its 9 public inputs.

This establishes successful verification of this specific proof.
It does not establish verification of the remaining settlement-side
proofs or the correctness of the complete DvP workflow.

## Evidence limitation

The result was observed in the Blockscout UI and reported by the
user. A raw machine-readable response from the UI was not captured.

The proof and public inputs were decoded from the original nested
transaction calldata. A separate encoded verify-call calldata
artifact was not captured.
