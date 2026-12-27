# Researcher-Supplied DvP Observations

## Evidence status

The following figures were supplied in the investigation handover.
They are recorded verbatim as reported observations, not yet independently
verified against explorer records, raw RPC responses or screenshots.

Do not silently modify these figures. Any later discrepancy must be recorded
in a separate verification note.

## Trade description

- Transaction type: Instant shielded Delivery versus Payment (DvP)
- Offer-side account: drexter
- Accept-side account: IconerRealms
- Trade: 2 RLS offered by drexter in exchange for 2 shielded USDR from IconerRealms.

## drexter — offer side

| Measurement | Supplied observation |
|---|---:|
| Initial shielded RLS balance | 2,500 RLS |
| RLS offered | 2 RLS |
| USDR received | 2 USDR |
| Total gas fee | 126.76 RLS |
| Network fee component | 110.40 RLS |
| Rayls Foundation component | 16.56 RLS |
| Foundation share | 15% |
| Displayed ZK proof generation time | 14 seconds |
| Reported end-to-end time | 48.58 seconds |
| Calculated final RLS balance | 2,371.24 RLS |
| Reported final USDR balance | 2 USDR |

Arithmetic:
2,500 - 2 - 126.76 = 2,371.24 RLS.

## IconerRealms — accept side

| Measurement | Supplied observation |
|---|---:|
| Initial shielded RLS balance | 4,500 RLS |
| Initial shielded USDR balance | 7 USDR |
| USDR given | 2 USDR |
| RLS received | 2 RLS |
| Total gas fee | 154.56 RLS |
| Network fee component | 134.40 RLS |
| Rayls Foundation component | 20.16 RLS |
| Foundation share | 15% |
| Displayed ZK proof generation time | 12 seconds |
| Reported end-to-end time | 25 seconds |
| Calculated final RLS balance | 4,347.44 RLS |
| Calculated final USDR balance | 5 USDR |

Arithmetic:
4,500 + 2 - 154.56 = 4,347.44 RLS.
7 - 2 = 5 USDR.

## Initial timing observations

| Measurement | drexter | IconerRealms |
|---|---:|---:|
| Displayed ZK proof time | 14 seconds | 12 seconds |
| End-to-end time | 48.58 seconds | 25 seconds |

Observed differences:
- Displayed proof-time difference: 2 seconds.
- End-to-end time difference: 23.58 seconds.

These differences require investigation. They do not, by themselves, establish why the two sides took different amounts of time.

## Missing identifiers required for independent verification

- drexter transaction hash: NOT YET SUPPLIED
- IconerRealms transaction hash: NOT YET SUPPLIED
- Transaction block numbers: NOT YET VERIFIED
- Transaction timestamps: NOT YET VERIFIED
- Raw explorer responses: NOT YET RETRIEVED
- Raw event logs: NOT YET RETRIEVED
- Screenshots of timing displays: NOT YET ARCHIVED
- Auditor access result: NOT YET TESTED

## Verification boundaries

The balances, fees, timing values and trade description above are handover
observations. Their arithmetic has been checked, but their on-chain
correspondence and measurement methodology remain to be established.
