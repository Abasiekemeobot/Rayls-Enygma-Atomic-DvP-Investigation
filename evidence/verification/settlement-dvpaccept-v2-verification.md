# Settlement-Side DvpAcceptV2 Proof Verification

Date: 2026-12-26

## Verification result

Result: TRUE

The deployed verifier returned `true` through the Blockscout
Read Contract interface after the proof tuple and public inputs
were entered manually.

## Contract details

Verifier: 0x6d1b51d844944074108931D935EB67Af88F99561
Verifier name: DvpAcceptV2Verifier
PinnedVerifier slot: 17
Circuit: DvpAcceptV2
Function: verify
Function selector: 0xffaee644
Public inputs: 8

## Transaction context

Transaction:
0x9e0730a4df5ef91d13786b9e838d1fae1a88b652c19e1340b20bb2b591b7eb73

Nested operation: RelayedPrivateSwaps.accept

Decoded proof source:
evidence/raw/contracts/settlement-dvpaccept-v2-decoded.json

Original nested-call calldata:
evidence/raw/contracts/settlement-relayed-private-swaps-accept-calldata.hex

## Observation method

Manual read-only call through the Blockscout contract interface.

The user reported that the displayed result was:

(bool): true

No blockchain transaction was submitted.

## Interpretation

The deployed DvpAcceptV2Verifier accepted the supplied proof
and its 8 public inputs.

This establishes successful verification of this specific proof.
It does not establish verification of the remaining settlement-side
Erc20CoinVault transfer proof or the correctness of every aspect
of the complete DvP workflow.

## Evidence limitation

The result was observed in the Blockscout UI and reported by the
user. A raw machine-readable response from the UI was not captured.
