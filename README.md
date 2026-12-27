# Rayls Enygma Atomic Shielded DvP Investigation

An independent, evidence-based investigation of an observed shielded Delivery versus Payment (DvP) flow on the Rayls Enygma Public Testnet.

The investigation examines the offer and settlement transactions, their on-chain relationship, nested contract execution, proof-verifier observations, fee accounting, encrypted-note data, and the documented auditor-escrow architecture.

## Investigation scope

- Trace the DvP offer and settlement transactions.
- Correlate the offer commitment with the settlement event.
- Correlate the locked nullifier with its subsequent unlock event.
- Examine the EnygmaRelay execution path and fee-settlement ordering.
- Record manually observed proof-verifier results and distinguish them from decoded-only proofs.
- Compare researcher-supplied fee observations with on-chain fee events.
- Examine encrypted-note payloads and the documented auditor view-key escrow design.

## Principal findings

- Both observed outer relay transactions succeeded.
- The offer and settlement events contain matching commitment values.
- The corresponding lock and unlock events contain matching nullifier values.
- Verified EnygmaRelay source supports sequential application-call execution and fee settlement after those calls. This supports transaction-level atomicity for the observed execution path; no live failure-injection test was performed.
- Three proof-verifier calls were manually observed to return `true` through the Blockscout Read Contract interface. A fourth settlement-side proof was decoded but not independently verified.
- The offer-side fee total has an unresolved 0.20 RLS discrepancy between the supplied observation and the on-chain event total.
- Auditor-encrypted view-key escrow records for both participants are recorded in the investigation checkpoint. Independent auditor decryption was not performed.

## Important limitations

This is a bounded investigation of an observed testnet flow. It is not a formal verification, security audit, or production-readiness assessment.

In particular:

- The settlement-side ERC20 JoinSplit proof was not independently verified.
- Raw machine-readable responses for the three manually observed verifier results were not archived.
- The auditor escrow retrieval is checkpoint-documented; its raw registry responses are not included in the current evidence directory.
- The Rayls Foundation's private auditor key and an authorized auditor interface were unavailable. No independent decryption of escrow records or DvP notes was performed.
- Historical verifier configuration could not be queried at the settlement block because the RPC node reported that the required state was pruned.
- The offer-side fee discrepancy remains unresolved.
- Researcher-supplied balances and timing measurements are not independently established on-chain results.

See the full report for evidence qualifications and the complete limitations list.

## Main report

[On-chain Investigation Findings and Verification Limitations](analysis/verified-dvp-stage-findings.md)

## Repository structure

| Path | Contents |
|---|---|
| `analysis/` | Findings, decoded stage summary, and interpretation |
| `evidence/raw/explorer/` | Preserved transaction and event-log responses |
| `evidence/raw/contracts/` | Contract source, calldata, metadata, and runtime reads |
| `evidence/verification/` | Proof-verifier observations and decoded-only proof record |
| `evidence/transactions/` | Researcher-supplied transaction observations |
| `reproduction/` | Shell scripts and Python environment lockfile |
| `logs/` | Investigation logs |
| `SESSION_CHECKPOINT_2026-12-26.md` | Investigation handover and checkpoint findings |

## Reproduction and evidence safety

Review each script before running it.

- `02-verify-dvp-stages.sh` fetches explorer data and overwrites preserved transaction and log response files.
- `03-compact-stage-summary.sh` rebuilds and overwrites `analysis/dvp-stage-summary.txt`.
- `03-query-pinned-verifier.sh` makes RPC calls and overwrites verifier-read response files. The configured RPC endpoint returned HTTP 403 during this investigation.

Do not run these scripts over the preserved evidence without first making backups.

The shell scripts require `curl`, `jq`, and `sha256sum`. The pinned-verifier script additionally requires Python 3 and `pycryptodome`. The requirements lockfile represents a broader research environment, not a minimal dependency specification.

## Network

- Network: Rayls Enygma Public Testnet
- Chain ID: `7295799` (`0x6f5337`)

## Research integrity

Raw evidence, researcher-supplied observations, checkpoint notes, and analytical conclusions are kept distinct. A result is not described as independently verified unless the corresponding evidence supports that description. Unresolved discrepancies and unavailable verification steps are disclosed rather than inferred.
