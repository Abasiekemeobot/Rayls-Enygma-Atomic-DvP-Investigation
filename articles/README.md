# How can two banks settle tokenized assets on-chain without revealing their balances to each other?

![Image 1](1.jpg)

Two banks can settle tokenized assets on-chain without revealing their full balances to each other. They do this with permissioned networks, cryptographic privacy tools, or shielded settlement designs that keep amounts and positions private from non-parties while still allowing atomic delivery-versus-payment.

In practice, a bank can prove it has enough funds to complete a trade without exposing its total wallet balance or full transaction history on a public ledger. Traditional public blockchains struggle here because every movement is visible by default, which creates real problems for financial institutions that must protect client confidentiality and competitive positions.

Project Guardian, led by the Monetary Authority of Singapore, showed one practical path. In its first industry pilot, DBS, J.P. Morgan and SBI Digital Asset Holdings completed a live cross-currency trade of tokenized SGD and JPY deposits, and ran a simulated exercise involving tokenized government bonds. The work used a public blockchain with permissioned institutional access enforced through verifiable credentials and adapted protocols, proving that tokenized assets can be traded and settled atomically among verified participants without opening every detail to the open public.

Other programmes and networks have also explored this problem from institutional permissioned ledgers to private settlement designs that keep balances hidden from competitors while still supporting oversight. Before we look at how those projects work, it helps to understand the short history that led to them.

One important boundary runs through all of these approaches: privacy here means shielded from the public, not from the authorized auditor. Regulators and designated auditors can still be given the view they need; competitors and the general public do not.

## Scenario card

If you are still wondering how the settlement itself works, this simple picture helps.

Imagine two kids, Leo and Maya. Each has a piggy bank with rare trading cards and allowance money. Leo wants to trade five rare cards for ten dollars. Neither wants the other to look inside their box and see who has more.

They use a magic glass lockbox operated by a blindfolded robot referee. Leo puts his five cards into Slot A. Maya puts her ten dollars into Slot B. Neither can see inside the other slot. The robot’s scanner does not reveal how much money or how many cards remain at home. It only checks two things: the five cards are real, and the ten-dollar bill is genuine. When both lights turn green, the lockbox flips at the same moment the money drops to Leo’s side and the cards drop to Maya’s hand.

That is the basic idea of atomic Delivery-versus-Payment with privacy: both sides deliver together, and outsiders do not see inside the boxes

# Short History Of Private On-Chain Bank Settlement
![Image 2](2.jpg)

The technical foundation began in 1985, when Shafi Goldwasser, Silvio Micali and Charles Rackoff published the foundational paper on zero-knowledge proofs. It showed that one party can convince another that a statement is true without revealing the underlying data.

In 2016, Zcash brought the first major practical application of zk-SNARKs to a public blockchain, proving that sender, receiver and amount could be shielded on a transparent ledger.

Between 2017 and 2019, enterprise systems such as Quorum (developed by J.P. Morgan) and Corda (by R3) took a different route for institutions. They relied mainly on point-to-point encrypted messaging and need-to-know data sharing so that only the parties to a trade — and authorised observers could see the details, while other network participants could not.

From 2022 onward, institutional programmes combined these ideas with modern privacy tooling. The Monetary Authority of Singapore’s Project Guardian, networks such as Canton, and solutions such as EY Nightfall explored how permissioned access, zero-knowledge techniques, encrypted channels and trusted execution environments could support tokenised settlement while keeping balances private from non-parties and still meeting regulatory expectations.

In short, zero-knowledge proofs and related privacy designs made it possible to move from fully transparent public ledgers to settlement that can hide balances from competitors while remaining auditable.

# How It Works (Project Guardian)

![Image 3](3.jpg)


Project Guardian is a collaborative programme led by the Monetary Authority of Singapore (MAS). It brings policymakers and financial institutions together to test asset tokenisation, digital-asset networks and related market designs while keeping financial stability in view.

In its first industry pilot, DBS, J.P. Morgan and SBI Digital Asset Holdings took part. They completed a live cross-currency trade of tokenised SGD and JPY deposits. They also ran a simulated exercise involving tokenised government bonds.

The practical problem was simple. On a fully open public ledger, counterparties and other observers can often see balances and activity. Banks do not want competitors to read their positions.

The pilot used a public blockchain (Polygon) with permissioned institutional access. Verifiable credentials and adapted institutional DeFi protocols limited who could take part. The design aimed at atomic settlement among verified participants: both sides of the trade could complete together without opening every balance to the open public.

In plain terms: the parties locked the relevant tokenised value into the arrangement, proved they met the conditions required for the trade, and the settlement moved as one coordinated step. Other network participants were not given a full view of each bank’s overall position.

That is the core idea Project Guardian helped demonstrate: institutions can settle tokenised value on-chain while restricting who sees what.

![Screenshot](jpg%20screenshot.webp)

Public record note: The tokenised SGD deposit contract used in the Project Guardian pilot is still visible on Polygonscan at 0x5E85C16A31284cCa21d3eD0f8d86002B00D73142. This supports the public record that the pilot ran on a public chain with restricted institutional access.

# Other Projects That Approached The Same Problem

![Image 4](4.jpg)

Several programmes have worked on the same problem: settle tokenised value between institutions without showing full balances to competitors, while still allowing oversight.

## Project Guardian (MAS)
DBS, J.P. Morgan and SBI ran a live cross-currency trade of tokenised SGD and JPY deposits on Polygon. Access was limited with verifiable credentials. The goal was atomic settlement among verified participants without opening every balance to the open public.

## Canton Network
Uses a need-to-know model. Each participant mainly sees the parts of a trade that concern them instead of a full public board of every position.

## Rayls
Rayls describes Delivery-versus-Payment between institutions on its Private Networks using Enygma. Enygma Sovereign is presented as the production path for private institutional settlement. Rayls also took part in Brazil’s Drex pilot work, and Núclea has used Rayls for production tokenisation of corporate receivables since 2024. The open Enygma Public testnet is the place where independent checks (like the ones in this article) are easiest to run and document.

Other efforts (Cari/Prividium-style designs, Project Mandala, Hyperledger Besu privacy toolkits, and privacy-layer work such as Aztec with exchanges) follow the same basic idea with different technical mixes: permissioned access, zero-knowledge proofs, encrypted notes, or need-to-know ledgers.

## Projects Comparison (summary)
![Comparison](comaparison.jpg)

# Privacy Tools Used For This Kind Of Settlement

Institutions usually combine more than one technique:

## Zero-knowledge proofs (zk-SNARKs and similar systems) : 
Prove a condition is true (enough funds, correct rules) without showing the full underlying balance.

## Commitments and shielded notes : 
Represent value as cryptographic commitments or encrypted notes instead of plain account balances on a public board.
Sub-transaction / need-to-know ledgers : Only the parties (and authorised roles) receive the data relevant to their leg of the trade.

## Selective disclosure and viewing keys : 
Designated auditors or regulators can be given a controlled view; competitors are not.

## Permissioned access and credentials :
Only verified institutions can take part.

## Secure multi-party computation or related methods (in some designs):
Joint checks without fully sharing raw private inputs.

Different projects weight these tools differently. Some lean on need-to-know networks. Others lean on zero-knowledge or encrypted notes. The shared goal is the same: settle without broadcasting full positions to the market.

# Where Rayls fits
![Where Rayls fits](where%20rayls%20fit.jpg)


Rayls approaches the problem in layers:

## Rayls Sovereign
Each institution can run its own private EVM chain. Internal tokenised deposits and assets stay inside that institution’s controlled environment.

## Rayls Private Network + Enygma Sovereign
Several institutions connect their Sovereign chains through a private hub. This is the path Rayls describes for private interbank settlement and DvP — atomic exchange between institutions with confidentiality from other members and the public, plus an auditor/operator path for oversight. Rayls states this institutional DvP path is already in use on Private Networks.

## Rayls Enygma Public (testnet pilot)
A public pilot where anyone can try private token-for-token settlement (DvP) with test tokens. Activity is shielded from the public, not from the auditor. This is a pilot, not production interbank volume.

In short: Sovereign and Private Networks are the institutional settlement path; Enygma Public is the open pilot where independent checks are easiest to run and document.

# Independent verification
I ran a shielded Delivery-versus-Payment (DvP) test on the Rayls Enygma Public Testnet.

The offer-side account, “drexter”, offered 2 RLS in exchange for 2 shielded USDR from “IconerRealms”.

![Drexter offered](drexter%20offered.webp)

![IconerRealms acceptance](iconerrealms%20acceptance.webp)


The offer transaction was: https://testnet-explorer.rayls.com/tx/0x48055891069e1ba0f575a6e92b9b40c21b8f84b47d3930d0fe1208800ce70eb1

![DvP offering](dvp%20offering.webp)

The settlement transaction was: https://testnet-explorer.rayls.com/tx/0x9e0730a4df5ef91d13786b9e838d1fae1a88b652c19e1340b20bb2b591b7eb73
![DvP settlement](dvp%20settlemnt.webp)


I checked the transaction records and found that the commitment linked the offer to the settlement. The nullifier also linked the coin-locking stage to the coin-unlocking stage.

I checked three proof verifiers on Blockscout. All three returned “true”. I decoded one additional proof, but I did not verify it.

The public explorer views mainly showed gas fees, the Foundation fee component, and gas price. They did not show the trade amounts or the full trade details in the views I checked.

The investigation also found auditor view-key escrow records. However, I did not have the Rayls Foundation’s private auditor key. I therefore did not decrypt the escrow records or transaction notes.

The investigation, evidence files, and reproduction scripts are available here: https://github.com/Abasiekemeobot/Rayls-Enygma-Atomic-DvP-Investigation

# Public vs shielded comparison
I also compared one shielded transfer with one public transfer on the same testnet. Both transfers involved 20 RLS from “drexter” to “IconerRealms”.

## Shielded transfer
Transaction: https://testnet-explorer.rayls.com/tx/0x20e73477e5f89fa893dc412f8e9f7ba943a70c7e927b692973a0f46edd1f6aa3

Amount sent: 20 shielded RLS

Total gas fee: 70.95 RLS

Approximate network fee: 61.69 RLS

Approximate Foundation fee: 9.25 RLS

Client-side proof time: about 18 seconds

Starting wallet balances observed: 1,328.913 shielded RLS and 197.6 public RLS
Explorer block: 30,511,417

The explorer showed the gas fee, Foundation fee component, and gas price. It did not show the 20 RLS transfer amount in the view I checked.

![Shielded transactions](shielded%20trs.webp)


## Public transfer
Transaction: https://testnet-explorer.rayls.com/tx/0x49339e5147bf18e90f45fdbed35650dec7d3b8909a30f442de21f0bb32dfd285

Amount sent: 20 public RLS

Total gas fee: 78.04 RLS

Approximate network fee: 67.86 RLS

Approximate Foundation fee: 10.18 RLS

Client-side proof time: about 11.5 seconds

Explorer block: 30,511,663

This time, the explorer showed the 20 RLS amount, gas fee, Foundation fee component, and transaction fee in USD.

![Public view](pubiic%20sho.webp)


# How to reproduce this experiment

You can repeat the basic test yourself on the Rayls Enygma Public Testnet. You do not need to run a blockchain node.

Open the testnet: https://enygma-testnet.rayls.com/

Create your own account using a passkey, then get the test tokens provided by the testnet.

Shield some RLS first. Shielded payments use shielded RLS to pay their gas fees.

Send a small shielded payment to another registered test account. Check the transaction in the explorer and compare what is visible with a normal public transfer.

For the DvP investigation, use the evidence and reproduction instructions in my GitHub repository: https://github.com/Abasiekemeobot/Rayls-Enygma-Atomic-DvP-Investigation

The official testnet guide explains how to register, get tokens, shield, send and unshield. The test tokens have no monetary value, so this is an experiment, not a real-money transfer.


Testnet guide: https://docs.rayls.com/docs/try-enygma-public-on-testnet?utm_source=the_rail&utm_medium=medium&utm_campaign=deep_answer&utm_content=IconerRealms

# Comparison Summary

![Comparison 2](comapriosn%202.jpg)


The comparison shows a clear difference in what the public explorer displayed. The shielded transfer amount was not shown, while the public transfer amount was visible. The DvP offer and settlement transactions also did not show their trade amounts in the public explorer views I checked. Those views mainly showed fee information.

These are test transactions, not a general fee or performance benchmark.

# How to use the GitHub code to repeat this investigation
You can also use the code in my GitHub repository to repeat the on-chain investigation. You do not need to write the scripts yourself.

Step 1: Open the repository

Visit:

https://github.com/Abasiekemeobot/Rayls-Enygma-Atomic-DvP-Investigation

Click the green Code button and copy the HTTPS link.

Step 2: Download the code

Open a terminal on your computer , Run:

git clone https://github.com/Abasiekemeobot/Rayls-Enygma-Atomic-DvP-Investigation.git
Enter the downloaded folder:

cd Rayls-Enygma-Atomic-DvP-Investigation
Step 3: Install the basic tools

The main reproduction scripts use curl, jq, and sha256sum.

On Ubuntu or a similar Linux environment, you can install the required tools with:

sudo apt-get update
sudo apt-get install -y curl jq coreutils
Step 4: Retrieve the two transactions

Run:

bash reproduction/02-verify-dvp-stages.sh
This script retrieves the offer transaction and settlement transaction from the Rayls testnet explorer. It also retrieves their event logs and saves the responses inside:

evidence/raw/explorer/

The script displays transaction information, event information and file checksums.

Step 5: Create the shorter investigation report

Run:

bash reproduction/03-compact-stage-summary.sh
This script reads the transaction and event files collected in the previous step. It produces a shorter report here:

analysis/dvp-stage-summary.txt

The report helps you examine the offer and settlement stages, their event records, and the encrypted-note information.

Step 6: Compare the results with the investigation

Open the full findings report:

analysis/verified-dvp-stage-findings.md

Compare the offer and settlement records. In particular, look for the matching commitment value in the Offered and Settled events, and the matching nullifier in the CoinLocked and CoinUnlocked events.

You can also open the original transaction records in the evidence/raw/explorer/ folder and inspect the other evidence included in the repository.

# Important notes

The repository contains the evidence and scripts used in this investigation. The two main scripts above retrieve and summarise the transaction records; they do not independently repeat every manual verification step.

Three proof-verifier results were manually observed through Blockscout and returned true. The separate RPC script is included in the repository, but its configured endpoint returned HTTP 403 during our investigation. It should not be treated as a successful reproduction of those three results.

The Foundation’s private auditor key and an authorised auditor interface were also unavailable, so the investigation did not independently decrypt the auditor escrow records.

If you want to repeat the commands inside an existing copy of the repository, make a backup of the evidence first. The scripts can overwrite existing evidence and summary files.

You can find the scripts, transaction records, contract evidence and full findings here:

https://github.com/Abasiekemeobot/Rayls-Enygma-Atomic-DvP-Investigation

# Checklist

Before using a shielded settlement system, I would check the following:

Public visibility: What can an outside observer see on the explorer?
Balances and amounts: Are account balances and transaction amounts hidden from other participants?
Fees: Can users still see the network fee and other fee components?
Proof verification: Which proofs have been independently checked, and what were the results?
Auditor access: Is there a documented way for an authorized auditor to view transaction details?
Key control: Who holds the auditor key, and how is access controlled?
Evidence: Can another researcher reproduce the transaction checks using public records and available scripts?

# Limitations

This investigation has some limits.

The test was performed on the Rayls Enygma Public Testnet, not on a live banking network.
The test involved two accounts. It did not involve two real banks.
I did not independently decrypt the auditor escrow records or transaction notes because I did not have the Foundation’s private auditor key.
I found an unresolved 0.20 RLS difference in the offer-side fee figures.
One additional proof was decoded but not verified.
Wallet balances and proof-generation times were taken from the wallet interface.
I did not run failure-injection tests to check what happens when a settlement stage fails.
The testnet investigation should also be kept separate from the institutional Enygma Sovereign design described in Rayls documentation. I did not test a live institutional deployment.

# Conclusion
I ran a real shielded Delivery-versus-Payment on the Rayls Enygma Public testnet and compared it with one public transfer and one shielded transfer.

The offer and settlement were linked by matching commitment and nullifier values. Three proof verifiers returned true. On the public explorer the trade amounts stayed hidden while fees remained visible. The same pattern appeared in the plain shielded transfer.

These results show how the privacy behaviour looks in practice on this testnet. They do not show independent auditor decryption (I did not hold the auditor key). They also do not cover mainnet or every possible failure case.

The full evidence, transaction hashes and limitations are published in the GitHub repository so others can check the same records.

# FAQ
## Can the public see the amount in a shielded transfer?

In my tested shielded transfer, the public explorer view did not show the 20 RLS amount. It did show fee and gas information.

## Can an auditor see the transaction details?

Rayls documentation describes an auditor role that can decrypt shielded transaction details. I did not independently test this because I did not have the Foundation’s private auditor key.

## Was this tested on mainnet?

No. The investigation was performed on the Rayls Enygma Public Testnet.

## Did the DvP offer and settlement match?

Yes. The commitment and nullifier evidence linked the offer stage to the settlement stage.

## Were all the proofs verified?

No. Three proof verifiers returned “true”. One additional proof was decoded but not verified.

## Did the public and shielded transfers show the same information on the explorer?

No. The public transfer view showed the 20 RLS amount. The shielded transfer view did not show its amount.

## Where can someone check the investigation?

The repository contains the report, evidence files, and reproduction scripts: https://github.com/Abasiekemeobot/Rayls-Enygma-Atomic-DvP-Investigation

# References

Investigation repository
https://github.com/Abasiekemeobot/Rayls-Enygma-Atomic-DvP-Investigation

Transactions (Enygma Public testnet)

DvP offer: https://testnet-explorer.rayls.com/tx/0x48055891069e1ba0f575a6e92b9b40c21b8f84b47d3930d0fe1208800ce70eb1

DvP settlement: https://testnet-explorer.rayls.com/tx/0x9e0730a4df5ef91d13786b9e838d1fae1a88b652c19e1340b20bb2b591b7eb73

Shielded transfer: https://testnet-explorer.rayls.com/tx/0x20e73477e5f89fa893dc412f8e9f7ba943a70c7e927b692973a0f46edd1f6aa3

Public transfer: https://testnet-explorer.rayls.com/tx/0x49339e5147bf18e90f45fdbed35650dec7d3b8909a30f442de21f0bb32dfd285

Rayls documentation

Enygma Public: https://docs.rayls.com/docs/enygma-public

Who sees what: https://docs.rayls.com/docs/enygma-public-who-sees-what

Privacy and auditing: https://docs.rayls.com/docs/enygma-privacy-and-auditing

Private Networks: https://docs.rayls.com/docs/rayls-private-networks

Rayls Sovereign intro: https://docs.rayls.com/docs/a-warm-introduction-rayls-sovereign

Enygma intro: https://docs.rayls.com/docs/a-warm-introduction-to-rayls-enygma

Project Guardian / public record

MAS Project Guardian announcement: https://www.mas.gov.sg/news/media-releases/2022/first-industry-pilot-for-digital-asset-and-decentralised-finance-goes-live

Tokenised SGD deposit contract on Polygon: https://polygonscan.com/token/0x5E85C16A31284cCa21d3eD0f8d86002B00D73142

