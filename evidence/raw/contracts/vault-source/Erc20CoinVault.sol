// Copyright 2024-2025, Parity Holding Ltd.
// SPDX-License-Identifier: BUSL-1.1

pragma solidity 0.8.28;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {IERC20Permit} from "@openzeppelin/contracts/token/ERC20/extensions/IERC20Permit.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";

import {IEnygmaDvp, paymentCommitmentsOutOffset} from "./interfaces/IEnygmaDvp.sol";
// WITHDRAW_MESSAGE is the StMessage of a withdrawal proof, rendered from the
// circuits (payment.MessageWithdraw). The Payment-family circuits (Payment,
// Payment2in, PaymentRelayerFeePublic) accept StMessage 0, a payment, or
// WITHDRAW_MESSAGE, a withdrawal, and every settlement function takes only its
// own value: EnygmaDvp.payment*/the vault's transfer* require 0, the vault's
// partialWithdraw/partialWithdrawWithRelayerFee/withdrawV2 require
// WITHDRAW_MESSAGE. With one value for both, anyone could settle a pending
// withdrawal as a payment first, turning the withdrawn amount into a note no
// one can spend, or as a full withdrawal that drops the change note.
import {
    WITHDRAW_MESSAGE,
    PaymentStatementLayout as Psl,
    PAYMENT_LEN,
    PAYMENT2IN_LEN,
    PAYMENT_FEE_LEN,
    PAYMENT_RELAYER_FEE_LEN,
    USDR_FEE_LEN
} from "./generated/PaymentStatementLayout.sol";
import {IPoseidonWrapper} from "./interfaces/IPoseidonWrapper.sol";
import {IVerifier} from "./interfaces/IVerifier.sol";
import {AbstractCoinVault} from "./AbstractCoinVault.sol";
import {CiphertextHash} from "./CiphertextHash.sol";

// EIP-3009's receive-side transfer, as USDr's native ERC-20 precompile implements it: the function name is
// capitalized (axyl native_erc20/abi.rs), so its selector differs from EIP-3009's receiveWithAuthorization.
interface IERC3009 {
    // solhint-disable-next-line func-name-mixedcase
    function ReceiveWithAuthorization(
        address from,
        address to,
        uint256 value,
        uint256 validAfter,
        uint256 validBefore,
        bytes32 nonce,
        uint8 v,
        bytes32 r,
        bytes32 s
    ) external;
}

// EIP-3009's receive-side transfer as the standard defines it, as USDC (Circle's FiatToken) implements it on Ethereum.
interface IReceiveWithAuthorization {
    function receiveWithAuthorization(
        address from,
        address to,
        uint256 value,
        uint256 validAfter,
        uint256 validBefore,
        bytes32 nonce,
        uint8 v,
        bytes32 r,
        bytes32 s
    ) external;
}

contract Erc20CoinVault is AbstractCoinVault {
    // SECURITY: transferFrom/transfer return a bool per the ERC20 standard,
    // but several widely-used real tokens (most notably USDT on Ethereum
    // mainnet) don't reliably follow that convention — some return false on
    // failure instead of reverting, others don't return a value at all.
    // Calling these unchecked let a failed transfer still be treated as a
    // successful deposit/withdrawal (Slither: unchecked-transfer). SafeERC20
    // reverts on any of those failure shapes instead of silently continuing.
    using SafeERC20 for IERC20;

    ///////////////////////////////////////////////
    //              Constants
    //////////////////////////////////////////////

    // 1-input / 2-output retail payment circuit (VK slot 0).
    uint256 public constant VK_ID_ERC20_JOINSPLIT = 0;
    // 2-input / 2-output consolidation/payment circuit (VK slot 1).
    // VULN-2 fix: 1-in and 2-in circuits have different R1CS constraint counts and
    // therefore different Groth16 VKs.  They MUST NOT share the same VK slot.
    uint256 public constant VK_ID_ERC20_JOINSPLIT_2INPUT = 1;
    // 1-input / 2-output fee payment circuit (VK slot 2).
    // Same topology as JOINSPLIT but has an extra StFee public signal (8-element statement).
    uint256 public constant VK_ID_ERC20_JOINSPLIT_FEE = 2;
    // 1-input / 3-output relayer fee payment circuit (VK slot 3).
    // Alice pays Bob (output 0), keeps change (output 1), relayer earns spendable note (output 2).
    uint256 public constant VK_ID_ERC20_JOINSPLIT_RELAYER = 3;
    // 1-input / 2-output USDr circuit (VK slot 4) — a second, independent
    // relayer-fee asset. Same topology as JOINSPLIT_FEE but StTokenId is a
    // PUBLIC signal here (private everywhere else), giving it a 9-element
    // statement — distinct from JOINSPLIT's 7 and JOINSPLIT_FEE's 8, so it
    // gets its own dispatch case below rather than colliding with either.
    // Fee is paid (output[0], a real spendable note), not burned like FEE's.
    uint256 public constant VK_ID_ERC20_USDR = 4;
    // Former 10-input join-split slot. No longer accepted: its circuit was
    // removed, and its nullifier, Poseidon(sk, pathIndex), differs from the
    // tree-bound one every current circuit uses for notes past the first tree,
    // which would let one note be spent once through each.
    uint256 public constant VK_ID_ERC20_10INPUT = 6;
    // DvP Initiator circuit: circuit id=24 in enygmadvp.config.json → VK slot 23 (0-indexed)
    uint256 public constant VK_ID_DVP_INITIATOR = 23;

    // Exclusive upper bound on the public StFee of a PaymentFee proof: the range
    // bound the circuits put on every note value (TmRange, 10^36 in the gnark
    // handlers). No honest fee reaches it, since a fee is part of an input note's
    // value.
    uint256 public constant MAX_FEE_AMOUNT = 10 ** 36;

    ///////////////////////////////////////////////
    //              Constructor
    //////////////////////////////////////////////

    // The gas forwarder (RlsGasForwarder) whose calls carry the account they are made for, appended to the calldata
    // (ERC-2771). A deposit it relays pulls the tokens from that account, so an account with no native token for gas
    // can shield through the relayer. address(0) trusts no forwarder.
    address private immutable TRUSTED_FORWARDER;

    constructor(address zkDvpContractAddress, address trustedForwarder) AbstractCoinVault(zkDvpContractAddress) {
        _name = "ZkDvp - ERC20 Coin Vault";
        TRUSTED_FORWARDER = trustedForwarder;
    }

    function isTrustedForwarder(address forwarder) public view returns (bool) {
        return forwarder != address(0) && forwarder == TRUSTED_FORWARDER;
    }

    // The account a deposit is pulled from: the caller, or, for a call from the trusted forwarder, the account it
    // appended to the calldata. Through the forwarder the account signed the whole call, params and ciphertexts
    // included, so nobody else can point its tokens at another note.
    function _depositor() internal view returns (address) {
        if (msg.sender == TRUSTED_FORWARDER && msg.sender != address(0) && msg.data.length >= 20) {
            return address(bytes20(msg.data[msg.data.length - 20:]));
        }
        return msg.sender;
    }

    // C-1 fix: commitment is now computed on-chain from the caller-supplied key material
    // so the deposited amount is binding.  Previously the caller passed a pre-computed
    // commitment that could encode any amount, allowing vault drain via inflated deposits.
    //
    // params[0] = amount to deposit
    // params[1] = pkSpend  — recipient's BabyJubJub spend public key (x-coordinate)
    // params[2] = salt     — random field element chosen by the depositor
    // params[3] = tokenId  — token identifier (0 for plain ERC20 vaults)
    function deposit(uint256[] memory params) public override returns (bool) {
        uint256 amount = params[0];
        uint256 pkSpend = params[1];
        uint256 salt = params[2];
        uint256 tokenId = params[3];

        IERC20(_assetContractAddress).safeTransferFrom(msg.sender, address(this), amount);

        // Commitment = Poseidon4(pkSpend, salt, amount, tokenId) — on-chain, binding amount.
        uint256 commitment = IPoseidonWrapper(_hashContractAddress).poseidon4([pkSpend, salt, amount, tokenId]);

        uint256[] memory commitments = new uint256[](1);
        commitments[0] = commitment;

        insertLeaves(commitments);

        emit Commitment(_vaultId, commitment);

        return true;
    }

    // depositV2 — non-interactive flow.
    // Same as deposit but also emits EncryptedNote so that the recipient can
    // scan the chain and discover notes sent to them without prior interaction.
    //
    // params[0]    = amount to deposit
    // params[1]    = pkSpend  — recipient's BabyJubJub spend public key (x-coordinate)
    // params[2]    = salt     — random field element chosen by the depositor
    // params[3]    = tokenId  — token identifier (0 for plain ERC20 vaults)
    // ciphertextI  = ML-KEM-768 capsule (1088 bytes)
    // ciphertextII = ChaCha20-Poly1305 ciphertext of tokenId||amount
    function depositV2(
        uint256[] memory params,
        bytes calldata ciphertextI,
        bytes calldata ciphertextII
    ) public returns (bool) {
        IERC20(_assetContractAddress).safeTransferFrom(_depositor(), address(this), params[0]);
        _insertDeposit(params, ciphertextI, ciphertextII);
        return true;
    }

    // An EIP-2612 permit from the depositor to this vault, for the deposit's amount. deadline == 0 means none: the
    // allowance is already in place.
    struct DepositPermit {
        uint256 value;
        uint256 deadline;
        uint8 v;
        bytes32 r;
        bytes32 s;
    }

    // depositWithPermit is depositV2 for a token with EIP-2612 but no EIP-3009 (RLS): the permit replaces the approval
    // transaction, so the deposit needs no native token for gas when the trusted forwarder relays it. The tokens are
    // pulled from _depositor(), never from the permit's signer as such: a permit someone else submits only sets an
    // allowance this vault uses for that account's own deposits. The permit may already have been used (anyone can
    // submit one); then the allowance is in place and the transfer below succeeds, and if it isn't, the transfer fails.
    function depositWithPermit(
        uint256[] memory params,
        bytes calldata ciphertextI,
        bytes calldata ciphertextII,
        DepositPermit calldata permit
    ) public nonReentrant returns (bool) {
        address depositor = _depositor();
        if (permit.deadline != 0) {
            try
                IERC20Permit(_assetContractAddress).permit(
                    depositor,
                    address(this),
                    permit.value,
                    permit.deadline,
                    permit.v,
                    permit.r,
                    permit.s
                )
            {} catch {} // solhint-disable-line no-empty-blocks
        }
        IERC20(_assetContractAddress).safeTransferFrom(depositor, address(this), params[0]);
        _insertDeposit(params, ciphertextI, ciphertextII);
        return true;
    }

    // An EIP-3009 authorization by `from` to move the deposit's amount to this vault (USDr's
    // precompile on the Rayls chains, USDC on Ethereum). Its nonce is depositNonce(...), which
    // commits to the note.
    struct DepositAuthorization {
        address from;
        uint8 v;
        uint256 validAfter;
        uint256 validBefore;
        bytes32 r;
        bytes32 s;
    }

    // depositWithAuthorization is depositV2 without an approval: the depositor signs an
    // EIP-3009 authorization and anyone (a relayer, through RlsGasForwarder) submits it,
    // so a depositor needs no native token for gas. receiveWithAuthorization only lets
    // this vault pull the funds, and the nonce commits to the note (params and
    // ciphertexts), so whoever submits it can't redirect the deposit to another note.
    function depositWithAuthorization(
        uint256[] memory params,
        bytes calldata ciphertextI,
        bytes calldata ciphertextII,
        DepositAuthorization calldata auth
    ) public nonReentrant returns (bool) {
        IERC3009(_assetContractAddress).ReceiveWithAuthorization(
            auth.from,
            address(this),
            params[0],
            auth.validAfter,
            auth.validBefore,
            depositNonce(params, ciphertextI, ciphertextII),
            auth.v,
            auth.r,
            auth.s
        );
        _insertDeposit(params, ciphertextI, ciphertextII);
        return true;
    }

    // depositWithAuthorization for a token with standard EIP-3009 (USDC on Ethereum): the same deposit, pulled with
    // receiveWithAuthorization, whose name and signed struct type differ from USDr's. The nonce rule is the same.
    function depositWithReceiveAuthorization(
        uint256[] memory params,
        bytes calldata ciphertextI,
        bytes calldata ciphertextII,
        DepositAuthorization calldata auth
    ) public nonReentrant returns (bool) {
        IReceiveWithAuthorization(_assetContractAddress).receiveWithAuthorization(
            auth.from,
            address(this),
            params[0],
            auth.validAfter,
            auth.validBefore,
            depositNonce(params, ciphertextI, ciphertextII),
            auth.v,
            auth.r,
            auth.s
        );
        _insertDeposit(params, ciphertextI, ciphertextII);
        return true;
    }

    // The EIP-3009 nonce a depositWithAuthorization or depositWithReceiveAuthorization authorization must carry.
    function depositNonce(
        uint256[] memory params,
        bytes calldata ciphertextI,
        bytes calldata ciphertextII
    ) public pure returns (bytes32) {
        return keccak256(abi.encode(params, keccak256(ciphertextI), keccak256(ciphertextII)));
    }

    function _insertDeposit(uint256[] memory params, bytes calldata ciphertextI, bytes calldata ciphertextII) internal {
        uint256 amount = params[0];
        uint256 pkSpend = params[1];
        uint256 salt = params[2];
        uint256 tokenId = params[3];

        // C-1 fix: compute commitment on-chain to bind it to the actual transferred amount.
        uint256 commitment = IPoseidonWrapper(_hashContractAddress).poseidon4([pkSpend, salt, amount, tokenId]);

        uint256[] memory commitments = new uint256[](1);
        commitments[0] = commitment;

        insertLeaves(commitments);

        emit Commitment(_vaultId, commitment);
        emit EncryptedNote(_vaultId, commitment, ciphertextI, ciphertextII);
    }

    // transfer()/transferV2() are open to any caller, so they must only settle
    // receipts that are complete on their own. A DvP Initiator receipt (one
    // input, numberOfOutputs == 1, non-zero StMessage) is one half of a swap:
    // it must only settle through EnygmaDvp.submitPartialSettlement, together
    // with the counterparty's leg. checkReceiptConditions dispatches such a
    // receipt to the initiator verification key and accepts it, so without this
    // guard anyone holding the receipt (the counterparty, or a mempool observer)
    // could spend the initiator's input note and insert commitB with nothing
    // delivered in return. Retail transfer proofs carry StMessage == 0 and at
    // least two outputs.
    function _requireStandaloneTransfer(IEnygmaDvp.ProofReceipt memory receipt) internal pure {
        if (receipt.statement[0] != 0) {
            revert IEnygmaDvp.InvalidPaymentMessage();
        }
        if (receipt.numberOfOutputs < 2) {
            revert IEnygmaDvp.InvalidNumberOfOutputs();
        }
    }

    function transfer(IEnygmaDvp.ProofReceipt memory receipt) public override nonReentrant returns (bool) {
        _requireStandaloneTransfer(receipt);
        // Emits no ciphertexts, so a proof made for transferV2's can't be settled here instead.
        checkReceiptConditions(receipt, CiphertextHash.ofNone());
        // NEW-1 fix: nullify inputs before inserting outputs (CEI).
        // Reversed order opened a reentrancy window via the Poseidon precompile
        // call inside insertLeaves() — a re-entrant transfer() would find the
        // input notes un-nullified and could spend them a second time.
        _nullifyFromReceipt(receipt);
        _insertCommitmentsFromReceipt(receipt);
        return true;
    }

    // transferV2 — non-interactive flow.
    // Same as transfer but also emits one EncryptedNote per output commitment
    // so that recipients can scan for notes sent to them.
    //
    // ciphertextI[i]  — ML-KEM capsule for output note i
    // ciphertextII[i] — AEAD ciphertext of tokenId||amount for output note i
    //
    // Statement layout (mirrors checkReceiptConditions):
    //   [0]           message
    //   [1..nIn]      treeNumbers
    //   [1+nIn..nIn]  merkleRoots
    //   [1+2nIn..]    nullifiers
    //   [1+3nIn..]    commitments  ← EncryptedNote emitted for each
    function transferV2(
        IEnygmaDvp.ProofReceipt memory receipt,
        bytes[] calldata ciphertextI,
        bytes[] calldata ciphertextII
    ) public nonReentrant returns (bool) {
        if (ciphertextI.length != receipt.numberOfOutputs || ciphertextII.length != receipt.numberOfOutputs) {
            revert CiphertextCountMismatch();
        }

        _requireStandaloneTransfer(receipt);

        checkReceiptConditions(receipt, CiphertextHash.ofNotes(ciphertextI, ciphertextII));
        // NEW-1 fix: nullify inputs before inserting outputs (CEI — matches transfer()).
        _nullifyFromReceipt(receipt);
        _insertCommitmentsFromReceipt(receipt);

        // Emit EncryptedNote for each output so recipients can scan
        uint256 commitmentsIndex = 1 + 3 * receipt.numberOfInputs;
        for (uint256 i = 0; i < receipt.numberOfOutputs; i++) {
            uint256 commitment = receipt.statement[commitmentsIndex + i];
            emit EncryptedNote(_vaultId, commitment, ciphertextI[i], ciphertextII[i]);
        }

        return true;
    }

    // withdrawV2 — non-interactive flow.
    // Output commitment encodes the recipient as pk_spend with salt=0:
    //   commitment = Poseidon4(uint160(recipient), 0, amount, tokenId)
    //
    // withdrawParams[0] = amount
    // withdrawParams[1] = tokenId (must match the value used when input notes were created)
    //
    // The same as partialWithdraw without the change note's EncryptedNote: it
    // takes the same withdrawal receipt (StMessage WITHDRAW_MESSAGE) and also
    // inserts the change note, so a withdrawal settled here instead never
    // loses its change. It used to accept a payment receipt (StMessage 0) and
    // drop output[1], and it marked inputs spent without refusing locked
    // ones; both made a pending withdrawal destroyable by whoever settled its
    // receipt first through another function.
    function withdrawV2(
        uint256[] memory withdrawParams,
        address recipient,
        IEnygmaDvp.ProofReceipt memory receipt
    ) public nonReentrant returns (bool) {
        _requirePlainPaymentShape(receipt);
        _settlePartialWithdraw(withdrawParams, recipient, receipt, "", "");
        return true;
    }

    // partialWithdraw — take part of a note out of the vault and keep the rest
    // as a new note, e.g. withdraw 10 from a note of 100 and get a note of 90.
    //
    // The receipt is a plain Payment proof (1-in/2-out, VK slot 0, or
    // 2-in/2-out, VK slot 1) bound to this vault:
    //   output[0] = Poseidon4(uint160(recipient), 0, amount, tokenId) — the
    //               withdrawn part; checked here, never inserted, paid out.
    //   output[1] = the change note, Poseidon4(pkSpend, salt, rest, tokenId);
    //               inserted into the tree. The circuit enforces
    //               sum(in) == amount + rest, so the change holds exactly the
    //               remainder.
    //
    // withdrawParams[0] = amount
    // withdrawParams[1] = tokenId (must match the value used when input notes were created)
    // ciphertextI/II    = EncryptedNote payload for the change note, so the
    //                     owner's wallet can rediscover it from chain events.
    //                     The proof binds them (CiphertextHash), and the
    //                     circuit also fixes the change salt to Poseidon(nk,
    //                     nullifier0), so the owner can rebuild the change note
    //                     from its nullifier key and this transaction's
    //                     Nullifier and PartialWithdrawal events without them
    //                     (crypto.WithdrawChangeNote).
    function partialWithdraw(
        uint256[] memory withdrawParams,
        address recipient,
        IEnygmaDvp.ProofReceipt memory receipt,
        bytes calldata ciphertextI,
        bytes calldata ciphertextII
    ) public nonReentrant returns (bool) {
        _requirePlainPaymentShape(receipt);
        _settlePartialWithdraw(withdrawParams, recipient, receipt, ciphertextI, ciphertextII);
        return true;
    }

    // Only the plain Payment circuits: Payment (1 input) or Payment2in, 2
    // outputs. The fee circuits would burn or pay part of the input outside
    // the two outputs.
    function _requirePlainPaymentShape(IEnygmaDvp.ProofReceipt memory receipt) internal pure {
        if (receipt.numberOfInputs != 1 && receipt.numberOfInputs != 2) {
            revert InvalidNumberOfInputs();
        }
        if (receipt.numberOfOutputs != 2) {
            revert InvalidNumberOfOutputs();
        }
        uint256 statementLen = receipt.numberOfInputs == 1 ? PAYMENT_LEN : PAYMENT2IN_LEN;
        if (receipt.statement.length != statementLen) {
            revert InvalidStatmentSize();
        }
    }

    // partialWithdrawWithRelayerFee — partialWithdraw for a relayer, which
    // submits the transaction and is paid from the note instead of the owner
    // paying gas, e.g. withdraw 10 from a note of 100, pay the relayer 1 and
    // keep a note of 89.
    //
    // The receipt is a PaymentRelayerFeePublic proof (1-in/3-out, VK slot 3)
    // bound to this vault:
    //   output[0] = Poseidon4(uint160(recipient), 0, amount, tokenId) — paid out
    //   output[1] = the change note; the circuit requires the sender's own key
    //   output[2] = the relayer's fee note, value StFee
    // and sum(in) == amount + change + StFee. The change and fee notes are
    // inserted. Anyone may submit the receipt: the recipient, the amount and
    // the fee note's owner are all fixed by the proof, so a different
    // submitter cannot redirect anything. The fee is the one the owner proved;
    // a relayer checks that it is acceptable, and addressed to its key, before
    // relaying.
    //
    // withdrawParams, ciphertextI/II: as for partialWithdraw (the ciphertexts
    // are the change note's). The relayer keeps its fee note's opening itself.
    function partialWithdrawWithRelayerFee(
        uint256[] memory withdrawParams,
        address recipient,
        IEnygmaDvp.ProofReceipt memory receipt,
        bytes calldata ciphertextI,
        bytes calldata ciphertextII
    ) public nonReentrant returns (bool) {
        if (receipt.numberOfInputs != 1) {
            revert InvalidNumberOfInputs();
        }
        if (receipt.numberOfOutputs != 3) {
            revert InvalidNumberOfOutputs();
        }
        if (receipt.statement.length != PAYMENT_RELAYER_FEE_LEN) {
            revert InvalidStatmentSize();
        }
        _settlePartialWithdraw(withdrawParams, recipient, receipt, ciphertextI, ciphertextII);
        return true;
    }

    // Shared by withdrawV2, partialWithdraw and partialWithdrawWithRelayerFee
    // once each has checked the receipt's shape: output[0] is the withdrawal,
    // every later output (the change note, then any relayer fee note) is
    // inserted.
    function _settlePartialWithdraw(
        uint256[] memory withdrawParams,
        address recipient,
        IEnygmaDvp.ProofReceipt memory receipt,
        bytes memory ciphertextI,
        bytes memory ciphertextII
    ) internal {
        uint256 amount = withdrawParams[0];
        uint256 tokenId = withdrawParams[1];

        if (amount == 0) {
            revert ZeroWithdrawAmount();
        }
        // A withdrawal proof, not a payment one (see WITHDRAW_MESSAGE).
        if (receipt.statement[Psl.PAYMENT_MESSAGE_OFFSET] != WITHDRAW_MESSAGE) {
            revert IEnygmaDvp.InvalidPaymentMessage();
        }

        uint256 commitmentsOffset = paymentCommitmentsOutOffset(receipt.numberOfInputs);

        uint256 withdrawCommitment = IPoseidonWrapper(_hashContractAddress).poseidon4(
            [uint256(uint160(recipient)), 0, amount, tokenId]
        );
        if (receipt.statement[commitmentsOffset] != withdrawCommitment) {
            revert InvalidOpening();
        }

        // Checks the vault binding, the ciphertexts emitted below, distinct
        // outputs, roots, unspent nullifiers and the proof.
        checkReceiptConditions(
            receipt,
            ciphertextI.length == 0 ? CiphertextHash.ofNone() : CiphertextHash.ofNote(ciphertextI, ciphertextII)
        );

        // Effects: nullify the inputs (refusing locked ones), then insert
        // every output but the withdrawal.
        _nullifyFromReceipt(receipt);

        uint256[] memory commitments = new uint256[](receipt.numberOfOutputs - 1);
        for (uint256 i = 0; i < commitments.length; i++) {
            commitments[i] = receipt.statement[commitmentsOffset + 1 + i];
            emit Commitment(_vaultId, commitments[i]);
        }
        insertLeaves(commitments);

        // Read from the statement, not commitments[0]: insertLeaves uses its
        // argument as scratch space for the tree's inner hashes.
        uint256 changeCommitment = receipt.statement[commitmentsOffset + 1];
        if (ciphertextI.length != 0) {
            emit EncryptedNote(_vaultId, changeCommitment, ciphertextI, ciphertextII);
        }
        emit PartialWithdrawal(_vaultId, recipient, amount, changeCommitment);

        // Interaction: transfer tokens after all state changes
        IERC20(_assetContractAddress).safeTransfer(recipient, amount);
    }

    function withdraw(
        uint256[] memory withdrawParams,
        address recipient,
        IEnygmaDvp.ProofReceipt memory receipt
    ) public override nonReentrant returns (bool) {
        //     receipt.statement;
        //     message;
        //     treeNumbers[numberOfInputs];
        //     merkleRoots[numberOfInputs];
        //     nullifiers[numberOfInputs];
        //     commitments[numberOfOutputs];

        uint256 amount = withdrawParams[0];

        uint256 treeNumbersIndex = 1;
        uint256 merkleRootsIndex = 1 + receipt.numberOfInputs;
        uint256 nullifiersIndex = merkleRootsIndex + receipt.numberOfInputs;
        uint256 commitmentsIndex = nullifiersIndex + receipt.numberOfInputs;

        uint256[] memory assetParams = new uint256[](2);
        assetParams[0] = amount;
        assetParams[1] = uint256(uint160(_assetContractAddress));
        uint256 uid = generateUniqueId(assetParams);

        uint256 commitment = IPoseidonWrapper(_hashContractAddress).poseidon([uid, uint256(uint160(recipient))]);

        if (receipt.statement[commitmentsIndex] != commitment) {
            revert InvalidOpening();
        }

        checkReceiptConditions(receipt, CiphertextHash.ofNone());

        // Effects: nullify input coins before external transfer (checks-effects-interactions)
        for (uint256 i = 0; i < receipt.numberOfInputs; i++) {
            if (receipt.statement[nullifiersIndex + i] != 0) {
                setNullifier(receipt.statement[treeNumbersIndex + i], receipt.statement[nullifiersIndex + i]);
                emit Nullifier(
                    _vaultId,
                    receipt.statement[treeNumbersIndex + i],
                    receipt.statement[nullifiersIndex + i]
                );
            }
        }

        // Interaction: transfer tokens after all state changes
        IERC20(_assetContractAddress).safeTransfer(recipient, amount);

        return true;
    }

    ///////////////////////////////////////////////
    //       Generic functions
    //////////////////////////////////////////////
    function generateUniqueId(uint256[] memory params) public view override returns (uint256) {
        uint256 amount = params[0];
        return IPoseidonWrapper(_hashContractAddress).poseidon([uint256(uint160(_assetContractAddress)), amount]);
    }

    function checkReceiptConditions(
        IEnygmaDvp.ProofReceipt memory receipt,
        uint256 ciphertextHash
    ) public view override returns (bool) {
        // jsReceipt.inputs;
        // message;
        // treeNumbers[numberOfInputs];
        // merkleRoots[numberOfInputs];
        // nullifiers[numberOfInputs];
        // commitments[numberOfOutputs];

        uint256 jInputSize = receipt.numberOfInputs;
        uint256 jTreeNumbersIndex = 1;
        uint256 jRootsIndex = jTreeNumbersIndex + jInputSize;
        uint256 jNullifiersIndex = jRootsIndex + jInputSize;
        uint256 jCommitmentsIndex = jNullifiersIndex + jInputSize;

        // VULN-5 fix: verify the proof is bound to THIS vault contract.
        // statement layout: [...commitments, contractAddress] — contractAddress is last.
        // Retail payment proofs (1-in/2-out and 1-in/3-out and 2-in/2-out) carry StContractAddress.
        // DvP Initiator proofs (numberOfOutputs == 1) do not include it.
        if (receipt.numberOfOutputs == 2 || receipt.numberOfOutputs == 3) {
            uint256 contractAddrIdx = jCommitmentsIndex + receipt.numberOfOutputs;
            if (receipt.statement[contractAddrIdx] != uint256(uint160(address(this)))) {
                revert ProofNotBoundToVault();
            }
            // The ciphertexts the caller emits are the ones the proof was made for: their hash is the statement's
            // last public input (CiphertextHash.sol).
            if (receipt.statement[receipt.statement.length - 1] != ciphertextHash) {
                revert CiphertextHashMismatch();
            }
        }

        if (receipt.statement[jCommitmentsIndex] == receipt.statement[jCommitmentsIndex + 1]) {
            revert JoinSplitWithSameCommitments();
        }

        for (uint256 i = 0; i < jInputSize; i++) {
            if (receipt.statement[jRootsIndex + i] != 0) {
                if (!isValidRoot(receipt.statement[jTreeNumbersIndex + i], receipt.statement[jRootsIndex + i])) {
                    revert InvalidMerkleRoot();
                }

                if (
                    isValidNullifier(receipt.statement[jTreeNumbersIndex + i], receipt.statement[jNullifiersIndex + i])
                ) {
                    revert InvalidNullifier();
                }
            }
        }

        if (
            !IVerifier(_verifierContractAddress).verifyProof(
                _verificationKeyId(receipt),
                receipt.proof,
                receipt.statement
            )
        ) {
            revert InvalidProof();
        }

        return true;
    }

    // The verifying key slot for a receipt's circuit, chosen by its shape. Also bounds the fee of a fee-circuit receipt.
    function _verificationKeyId(IEnygmaDvp.ProofReceipt memory receipt) internal pure returns (uint256) {
        if (receipt.numberOfInputs != 1 && receipt.numberOfInputs != 2) {
            revert InvalidNumberOfInputs();
        }
        if (receipt.numberOfInputs == 1 && receipt.numberOfOutputs == 2) {
            // PaymentFee adds a public StFee (PAYMENT_FEE_LEN); UsdrFee adds
            // StFee and a public StTokenId (USDR_FEE_LEN).
            // Payment (PAYMENT_LEN) has neither, so the statement length tells them apart.
            if (receipt.statement.length == PAYMENT_FEE_LEN) {
                // PaymentFeeCircuit enforces  sum(in) == sum(out) + StFee  in the
                // field but did not range-check StFee, so a prover could pick
                // StFee = Fr - d and spend a note of value v into outputs worth
                // v + d: value created from nothing, then withdrawn from other
                // depositors' funds. payment() does not look at the fee at all and
                // paymentWithFee() only compares it with a value the caller
                // supplies, so the bound is enforced here, on every path that
                // verifies a receipt of this shape.
                if (receipt.statement[Psl.PAYMENT_FEE_FEE_OFFSET] >= MAX_FEE_AMOUNT) {
                    revert IEnygmaDvp.FeeOutOfRange();
                }
                return VK_ID_ERC20_JOINSPLIT_FEE;
            }
            if (receipt.statement.length == USDR_FEE_LEN) {
                return VK_ID_ERC20_USDR;
            }
            // Retail Payment circuit: 1-input/2-output, VK registered at slot 0.
            return VK_ID_ERC20_JOINSPLIT;
        }
        if (receipt.numberOfInputs == 1 && receipt.numberOfOutputs == 3) {
            // PaymentRelayer circuit: 1-in/3-out, 8-element statement.
            // output[0]=Bob, output[1]=Alice change, output[2]=relayer fee note.
            return VK_ID_ERC20_JOINSPLIT_RELAYER;
        }
        if (receipt.numberOfInputs == 1) {
            // DvP Initiator: 1-input/3-output circuit with 8-element statement
            // (…, revertCommitA, counterVault).
            // numberOfOutputs is reported as 1 on-chain so only statement[4]=commitB
            // is inserted into the vault; the full 7-element statement is used for VK verification.
            // numberOfOutputs comes from the caller, so it must be exactly 1: with more, the same
            // proof would also insert commitA and revertCommitA, giving the initiator the refund
            // note on top of the swap (October 2026 audit, DvP initiator receipts).
            if (receipt.numberOfOutputs != 1) {
                revert InvalidNumberOfOutputs();
            }
            return VK_ID_DVP_INITIATOR;
        }
        // 2-input/2-output circuit uses its own VK slot — VULN-2 fix. Its statement has two outputs.
        if (receipt.numberOfOutputs != 2) {
            revert InvalidNumberOfOutputs();
        }
        return VK_ID_ERC20_JOINSPLIT_2INPUT;
    }

    function verifyOwnership(
        uint256[] memory params_,
        IEnygmaDvp.ProofReceipt memory receipt_
    ) public override returns (bool) {
        // params:
        // 0: amount
        uint256 amount = params_[0];

        // receipt.statement:
        // 0 challenge;
        // 1 treeNumber;
        // 2 merkleRoot;
        // 3 nullifier;
        // 4 commitment;
        uint256 challenge = receipt_.statement[0];

        IEnygmaDvp(_zkDvpContractAddress).checkAndRegisterChallenge(challenge);

        uint256[] memory uparams = new uint256[](2);
        uparams[0] = amount;
        // regenerating uniqueId and commitment to verify
        uint256 uid = generateUniqueId(uparams);

        uint256 commitment = IPoseidonWrapper(_hashContractAddress).poseidon([uid, uint256(uint160(0))]);

        if (receipt_.statement[4] != commitment) {
            revert InvalidOpening();
        }

        // checking generic conditions of Ownership receipt.

        // Ownership receipts aren't Payment-family proofs and carry no ciphertext hash.
        checkReceiptConditions(receipt_, 0);
        // firing the receipt event
        emit OwnershipVerificationReceipt(
            challenge,
            _vaultId,
            0, // there is no token Id for erc20
            amount
        );

        return true;
    }
}

