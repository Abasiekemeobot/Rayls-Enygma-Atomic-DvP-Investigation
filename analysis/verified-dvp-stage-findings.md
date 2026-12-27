# Atomic Shielded DvP on Rayls Enygma Public Testnet
## On-chain Investigation Findings and Verification Limitations

- **Investigation period:** 25–27 December 2026
- **Network:** Rayls Enygma Public Testnet
- **Chain ID:** 7295799 (`0x6f5337`)
**Status:** Investigation concluded with documented limitations

## Executive summary

This investigation examined an observed shielded Delivery versus Payment (DvP) flow on Rayls Enygma Public Testnet. It examined the offer and settlement transactions, their event-level relationship, nested contract calls, proof-verifier behaviour, encrypted-note events, fee accounting, and the documented auditor-escrow architecture.

The principal findings are:

1. The offer and settlement transactions both succeeded. The `commitB` in the `Offered` event matches the `commitB` in the later `Settled` event. The nullifier in `CoinLocked` matches the nullifier in `CoinUnlocked`.
2. The verified EnygmaRelay implementation executes supplied application calls sequentially and settles fees after those calls. A propagated failure reverts the outer transaction. This supports transaction-level atomicity for the observed relay execution path; no live failure-injection test was performed.
3. Three proof-verifier calls were manually observed to return `true` through the Blockscout Read Contract interface. A fourth settlement-side proof was decoded but not independently verified.
4. The investigation checkpoint records auditor-encrypted view-key escrow records for both participants. The documented testnet auditor is the Rayls Foundation. Independent auditor decryption of the escrow records or DvP notes was not performed.
5. The offer-side fee supplied during handover differs from the fee total reported by the on-chain events by 0.20 RLS. This discrepancy remains unresolved.

These findings do not establish that every aspect of the DvP protocol was independently verified, nor do they demonstrate successful auditor decryption.

## 1. Scope and evidence classification

The investigation used the following evidence classes.

### 1.1 On-chain and contract evidence

- Blockscout transaction API responses and event-log responses.
- Decoded transaction input and nested application-call calldata.
- Verified contract source and implementation metadata.
- Runtime contract getter responses.
- Manually entered proof-verifier calls through the Blockscout Read Contract interface.

### 1.2 Researcher-supplied observations

The original handover observations are preserved without modification in:

`evidence/transactions/researcher-supplied-observations.md`

They include reported balances, fee figures, displayed proof-generation times, and end-to-end timings. Their arithmetic can be checked, but the original UI screenshots and timing instrumentation were not archived. They must not be presented as independently established on-chain balances or performance benchmarks.

### 1.3 Investigation notes

The session checkpoint records some findings whose original raw responses were not retained in the current evidence directory. Such findings are identified as checkpoint-documented rather than represented as independently reproducible from a preserved raw response.

## 2. Transaction evidence

### 2.1 Offer transaction

**Transaction hash**

`0x48055891069e1ba0f575a6e92b9b40c21b8f84b47d3930d0fe1208800ce70eb1`

- Block: `30228117`
- Timestamp: `2026-12-25T14:56:23Z`
- Explorer API status: `ok`
- Execution result: `success`
- Method: `relay`
- Gas used: `1,805,281`
- Gas price: `48 Gwei`
- Event count: `15`

Important event types include:

- `CoinLocked`
- `EncryptedNote`
- `Offered`
- `Nullifier`
- `Commitment`
- `FeePaidOut`
- `FeeSettled`

The `Offered` event contains this `commitB`:

`17538291589826605938797640403873112274242649171510341580884776449416415731373`

The `CoinLocked` event contains this nullifier:

`13367181603125967467995593522044689746984790515975907655353953930576044746336`

### 2.2 Settlement transaction

**Transaction hash**

`0x9e0730a4df5ef91d13786b9e838d1fae1a88b652c19e1340b20bb2b591b7eb73`

- Block: `30228551`
- Timestamp: `2026-12-25T15:00:22Z`
- Explorer API status: `ok`
- Execution result: `success`
- Method: `relay`
- Gas used: `2,587,360`
- Gas price: `48 Gwei`
- Event count: `17`

Important event types include:

- `CoinUnlocked`
- `Nullifier`
- `Commitment`
- `EncryptedNote`
- `Settled`
- `FeeSettled`

The `Settled` event contains the same `commitB` recorded in the earlier `Offered` event.

The `CoinUnlocked` event contains the same nullifier recorded in the earlier `CoinLocked` event.

### 2.3 Event-level interpretation

The matching commitment and nullifier provide strong event-level evidence linking the settlement transaction to the earlier offer.

This is a correlation based on the preserved transaction event logs. It is not, by itself, a complete independent reconstruction of every internal contract state transition.

### 2.4 Participant attribution and relay

The researcher-supplied handover identifies the offer-side account as
`drexter` and the accept-side account as `IconerRealms`, and describes
the exchange as 2 RLS for 2 shielded USDR.

The archived raw evidence does not independently establish the wallet
addresses corresponding to these account labels. The participant
transaction hashes were also marked as not yet supplied in the original
handover.

The outer relay submitter was:

`0xa5f0C684EB49866a9f62f901Cd85f98a19DA0Ac8`

The outer transaction destination was EnygmaRelay:

`0x57029f958917C80Db8cce0ab02d380fE9778B6c3`

The relay submitter is not identified here as either DvP participant.
The participant labels and roles are reported from the investigation
handover; their address-level attribution remains unverified.

## 3. Nested application calls

The decoded offer transaction contains the following application operations:

1. `RelayedPrivateSwaps.offer(...)`, selector `0x586aa271`, target `0x6980b68Ba0e43636dEcA7335360A8c2915acdd40`.
2. `SharedVault.transferV2(...)`, selector `0xaacd552c`, target `0x9C5Ad5e5Ea5b5910E7fD1E1CC7b70ce0e4bF06c2`.

The decoded settlement transaction contains:

1. `RelayedPrivateSwaps.accept(...)`, selector `0xf5d54f8b`, target `0x6980b68Ba0e43636dEcA7335360A8c2915acdd40`.
2. `Erc20CoinVault.transferV2(...)`, selector `0xaacd552c`, target `0x97b5d78DBe06D8C8c843F87b5Aa2d8587b890795`.

These nested calls are supplied through their respective outer `EnygmaRelay.relay` transactions.

## 4. Transaction-level atomicity

### 4.1 Verified relay implementation

The verified EnygmaRelay source is preserved at:

- `evidence/raw/contracts/enygma-relay.json`
- `evidence/raw/contracts/vault-source/EnygmaRelay.sol`

The implementation's `relay()` function iterates over the supplied application calls. For each call, it checks the target through `isTarget`, executes the call, and checks the returned success flag. If a target call fails, the relay bubbles the revert data.

### 4.2 Fee settlement ordering

The verified source calls `_settle()` after the application-call loop. Fee validation and distribution occur during this settlement stage.

A failure that propagates from an application call or fee settlement reverts the outer EVM transaction. Earlier state changes made within that same transaction are consequently rolled back.

### 4.3 Atomicity conclusion and boundary

The verified implementation supports transaction-level atomic execution for the application calls and fee settlement supplied to the observed relay path.

The offer transaction and settlement transaction are separate outer transactions. Atomicity within the settlement transaction does not mean that the earlier offer transaction and later settlement transaction form one single EVM transaction.

No live failure-injection experiment was performed. The conclusion is based on verified source behaviour and the observed successful transaction path. It should not be generalized to every possible Rayls DvP implementation without examining that implementation's execution path.

## 5. Proof-verifier observations

Three verifier calls were manually performed through the Blockscout Read Contract interface. The displayed result was `(bool): true` in each case. These were read-only calls; no blockchain transaction was submitted.

| Stage | Verifier | Slot | Public inputs | Observed result |
|---|---|---:|---:|---|
| Offer | DvpOfferV2Verifier | 16 | 9 | `true` |
| Offer | SelfTransfer2inVerifier | 11 | 13 | `true` |
| Settlement | DvpAcceptV2Verifier | 17 | 8 | `true` |
| Settlement | ERC20 JoinSplit | 0 | 8 | Decoded only; not verified |

The three manually observed successful results are documented in:

- `evidence/verification/offer-dvpoffer-v2-verification.md`
- `evidence/verification/offer-selftransfer2in-verification.md`
- `evidence/verification/settlement-dvpaccept-v2-verification.md`

The settlement-side ERC20 JoinSplit decoding is documented in:

- `evidence/verification/settlement-erc20coinvault-joinsplit.md`

The fourth proof was decoded from the preserved transaction calldata. Its verification-key selection was derived from the saved Solidity source. It was not independently submitted to the deployed legacy verifier. No claim is made that it returned `true`.

The three successful results were manually observed and reported from the Blockscout interface. Raw machine-readable UI responses were not captured. The results therefore document the observed verifier outcomes, not a separately archived automated verification transcript.

A successful verifier call establishes acceptance of the particular proof and public inputs supplied to that verifier. It does not independently prove every part of the DvP workflow or establish the correctness of all application-level business rules.

## 6. Runtime verifier configuration

The deployed `RelayedPrivateSwaps` contract returned the following values through successful latest-state getter calls:

- `OFFER_KEY()`: `16`
- `ACCEPT_KEY()`: `17`
- `VAULT()`: `0x9c5ad5e5ea5b5910e7fd1e1cc7b70ce0e4bf06c2`

The chain ID returned was `7295799` (`0x6f5337`).

These latest-state values match the constructor arguments decoded from the verified deployment metadata.

Attempts to query the getter values at the settlement block returned JSON-RPC error `-32603` with the message:

`state at block #30228552 is pruned`

Accordingly, the current getter values were runtime-confirmed, but their historical values at the settlement block could not be independently queried from that RPC node. This is an endpoint state-retention limitation, not evidence of failed contract execution.

The raw getter responses and headers are preserved under:

`evidence/raw/contracts/reads/`

## 7. Fee accounting and unresolved discrepancy

### 7.1 Offer-side fee

The researcher-supplied offer-side total was `126.76 RLS`.

The offer transaction's fee events report:

- Network component: `110.40 RLS`
- Foundation component: `16.56 RLS`
- Event total: `126.96 RLS`

The event total exceeds the supplied observation by `0.20 RLS`.

The supplied arithmetic was:

`2,500 - 2 - 126.76 = 2,371.24 RLS`

Using the event total instead would produce `2,371.04 RLS`, assuming the same initial balance and transfer amount. This arithmetic difference does not establish the actual final shielded balance.

The discrepancy remains unresolved. The original supplied figure is preserved and has not been silently changed.

### 7.2 Settlement-side fee

The settlement event reports:

- Network component: `134.40 RLS`
- Foundation component: `20.16 RLS`
- Total: `154.56 RLS`

This matches the researcher-supplied settlement fee observation.

### 7.3 Fee interpretation

The observed Foundation component is 15% of the network component in both event breakdowns. The offer-side total discrepancy still requires reconciliation against the original wallet display or other contemporaneous records.

## 8. Researcher-supplied balances and timing

The handover describes an exchange of 2 RLS from `drexter` for 2 shielded USDR from `IconerRealms`.

The following values remain researcher-supplied observations rather than independently established on-chain balances or measured performance results:

| Observation | drexter | IconerRealms |
|---|---:|---:|
| Initial shielded RLS | 2,500 | 4,500 |
| Initial shielded USDR | Not supplied | 7 |
| RLS offered / received | 2 offered | 2 received |
| USDR received / given | 2 received | 2 given |
| Supplied total fee | 126.76 RLS | 154.56 RLS |
| Displayed proof time | 14 seconds | 12 seconds |
| Reported end-to-end time | 48.58 seconds | 25 seconds |
| Calculated final RLS | 2,371.24 | 4,347.44 |
| Calculated final USDR | 2 | 5 |

The application-displayed proof times and the end-to-end stopwatch measurements are different measurements and must not be conflated.

The original screenshots and timing instrumentation were not archived. These observations do not establish a benchmark, a typical latency, or the cause of the difference between the two reported end-to-end times.

## 9. Encrypted notes and transaction privacy

The event logs contain `EncryptedNote` events. The decoded settlement-side JoinSplit receipt contains two output entries, each with:

- `ciphertextI`: 1,088 bytes
- `ciphertextII`: 108 bytes

These are encrypted-note payloads observed in the transaction data. They should not be confused with the auditor view-key escrow payloads described in the next section, which have a different structure.

The presence of encrypted-note payloads supports the observation that note-related data is carried in encrypted form. It does not, by itself, prove that all transaction metadata, event types, addresses, fees, or application interactions are hidden from public observers.

## 10. Auditor escrow architecture and investigation result

### 10.1 Architecture reviewed

The investigation reviewed the Enygma Public auditor design in the upstream Enygma source and official Rayls documentation.

The reviewed registry design uses an ML-KEM-768-based auditor escrow mechanism. The architecture described in the source includes:

- A user view public key (`pkView`) of 1,184 bytes.
- An auditor public key of 1,184 bytes.
- An ML-KEM auditor capsule (`mlKemAuditCt`) of 1,088 bytes.
- An AES-256-GCM ciphertext (`aesAuditCt`) of 92 bytes protecting the user's view-key seed.

The described recovery flow uses the auditor's private key to decapsulate the ML-KEM capsule, derives key material, and decrypts the AES-GCM-protected view-key seed. The capsule is used as authenticated additional data.

This is a description of the reviewed architecture and source implementation. It is not evidence that the investigation independently performed the auditor recovery process.

### 10.2 Participant escrow records

The final investigation checkpoint records that UserRegistry
auditor-encrypted view-key escrow records were retrieved for the
accounts identified in the checkpoint as:

- `drexter`
- `IconerRealms`

The checkpoint also records the Rayls Foundation as the documented
testnet auditor.

The corresponding raw registry responses and escrow records are not
present in the current `evidence/` file inventory. Consequently,
the existence and account attribution of these records are
checkpoint-documented findings, not independently reproducible
from the raw evidence currently included in this repository.

### 10.3 Decryption limitation

Independent decryption of the escrow records and tested DvP notes was not performed. The Foundation's private auditor key and an authorized auditor interface were not available to the investigation.

No auditor private key was obtained or used. The investigation therefore does not claim that the Rayls Foundation actually decrypted these particular participants' view keys or DvP notes.

The existence of an encrypted escrow record is not equivalent to demonstrating successful auditor decryption or proving the complete operational audit workflow.

## 11. Remaining limitations

The following limitations remain:

1. **Offer fee:** the supplied offer total and on-chain event total differ by `0.20 RLS`.
2. **Proof coverage:** only three of the four identified proof-verifier calls were manually observed to return `true`. The settlement-side ERC20 JoinSplit proof was decoded only.
3. **Verifier evidence format:** the three successful results were observed in the Blockscout UI; raw machine-readable UI responses were not captured.
4. **Auditor decryption:** neither escrow recovery nor independent decryption of the DvP notes was performed.
5. **Auditor raw evidence:** the registry escrow retrieval is recorded in the session checkpoint, but the corresponding raw response files are absent from the current evidence directory.
6. **Historical configuration:** the RPC node had pruned state required to query the relevant getter values at the settlement block.
7. **Merkle root membership:** the offer proof's Merkle-root public input was identified, but its historical membership in the deployed vault's root history at the offer block was not independently checked.
8. **Failure injection:** atomic rollback was assessed from verified source and the successful observed execution path; no deliberate failing transaction was submitted to test rollback.
9. **UI balances and timing:** the original wallet screenshots and timing instrumentation were not archived. Supplied balances and timings remain researcher observations.
10. **RPC availability:** direct requests to `https://testnet-rpc.rayls.com` encountered Cloudflare HTTP 403/code 1010 during the investigation. This prevented some direct RPC checks.

## 12. Evidence map

| Evidence | Repository location |
|---|---|
| Offer transaction and logs | `evidence/raw/explorer/offer.json`, `offer-logs.json` |
| Settlement transaction and logs | `evidence/raw/explorer/settlement.json`, `settlement-logs.json` |
| Verified EnygmaRelay source | `evidence/raw/contracts/vault-source/EnygmaRelay.sol` |
| Vault and DvP source | `evidence/raw/contracts/vault-source/`, `evidence/raw/contracts/relayed-private-swaps-source/` |
| Offer and settlement calldata | `evidence/raw/contracts/` |
| Runtime getter responses | `evidence/raw/contracts/reads/` |
| Verifier metadata and circuit records | `evidence/raw/contracts/verifier/` |
| Three manually observed proof results and one decoded-only proof | `evidence/verification/` |
| Researcher-supplied observations | `evidence/transactions/researcher-supplied-observations.md` |
| Auditor retrieval status and final limitations | `SESSION_CHECKPOINT_2026-12-26.md` |

Raw explorer responses are preserved separately from the analysis. The evidence files should be treated as the primary records for the claims they directly support. Session notes are not substitutes for missing raw responses.

## 13. Reproduction notes

The scripts in `reproduction/` have different side effects:

- `02-verify-dvp-stages.sh` fetches transaction and event-log responses and overwrites the corresponding JSON and header files under `evidence/raw/explorer/`.
- `03-compact-stage-summary.sh` rebuilds `analysis/dvp-stage-summary.txt` from the preserved explorer JSON files and overwrites that summary.
- `03-query-pinned-verifier.sh` performs six `eth_call` requests and overwrites response and header files under `evidence/raw/contracts/verifier/reads/`. The configured RPC endpoint returned HTTP 403 during this investigation; do not treat a rerun as a reproduction of the successful verifier UI observations.

Do not rerun evidence-fetching scripts over preserved raw files without first backing up the current evidence. The scripts require `curl`, `jq`, and `sha256sum`; the pinned-verifier script additionally requires Python 3 and `pycryptodome`.

The Python requirements lockfile captures a broader research environment and is not a minimal dependency list for all three shell scripts.

## 14. Overall conclusion

The preserved transaction records and event logs establish a successful offer transaction followed by a successful settlement transaction, with matching commitment and nullifier values linking the two stages.

The verified EnygmaRelay source supports transaction-level atomicity for the application calls and fee settlement within each observed outer relay transaction. Three associated proof-verifier calls were manually observed to return `true`; one additional settlement-side proof was decoded but not independently verified.

The investigation also identified auditor-encrypted view-key escrow records for both participants in its session notes and reviewed the documented ML-KEM-768/AES-256-GCM escrow architecture. It did not independently decrypt those records or the DvP notes.

The result is a bounded technical investigation of one observed testnet DvP flow, not a security audit, formal verification, production-readiness assessment, or proof of every aspect of the protocol's privacy and compliance guarantees.
