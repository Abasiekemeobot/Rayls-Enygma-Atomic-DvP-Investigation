// SPDX-License-Identifier: BUSL-1.1
pragma solidity 0.8.28;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {Initializable} from "@openzeppelin/contracts/proxy/utils/Initializable.sol";
import {UUPSUpgradeable} from "@openzeppelin/contracts/proxy/utils/UUPSUpgradeable.sol";

import {IEnygmaDvp} from "./interfaces/IEnygmaDvp.sol";
import {DepositEscrow} from "./DepositEscrow.sol";
import {Erc20CoinVault} from "./Erc20CoinVault.sol";
import {NftCustody} from "./NftCustody.sol";

// SharedVault is one shielded vault for every ERC-20, in one Merkle tree (docs/shared-vault.md). A note's token id is
// its token's address: the vault pulls a deposit's tokens from the token its params[3] names and pays a withdrawal in
// the token its withdrawParams[1] names. Nothing else changes from Erc20CoinVault, and no circuit does: every note's
// commitment already binds its token id, and each proof uses one token id for all its inputs and outputs, so a proof
// can't turn one token's notes into another's, and a withdrawal (whose payout commitment the vault rebuilds from the
// id it pays) can only pay a note's own token. Payments name no token at all, so they hide which token moved.
//
// Any token can be deposited, with no vault to register first. A token that misbehaves (doesn't move what it says,
// blocks transfers) can only hurt the notes of that token, since every token's notes can only be paid from the vault's
// balance of it, and deposits check what arrived (Erc20CoinVault._requireReceived).
//
// ERC-721 and ERC-1155 tokens are in the same tree (docs/shared-vault.md, "NFTs"): an NFT's note carries
// NftCustody.assetId(standard, token, id), a hash above 160 bits, so it never names an ERC-20. NftCustody holds the
// tokens, since this contract's code is at the EVM's size limit: depositNftV2 has it pull them, and a withdrawal of an
// NFT's id has it pay them out. Payments, private swaps and auctions don't change: they never name a token.
//
// A USDr deposit's authorization names its DepositEscrow, not the vault (docs/shared-vault.md, "USDr deposits"), so a
// front-runner who submits it first only moves the USDr there, where the deposit still collects it.
//
// It accepts only the payment circuits the wallet proves (Payment, Payment2in, PaymentRelayerFeePublic): a receipt for
// any other verifying key slot, such as the DvP initiator's (23), which no key fills, is refused, and the legacy
// functions the app never calls (deposit without ciphertexts, transfer, withdrawV2, partialWithdrawWithRelayerFee,
// withdraw, verifyOwnership, EnygmaDvp's pending receipts) revert (November 2026 audit).
//
// It sits behind SharedVaultProxy (ERC-1967) and is upgradeable (UUPS): the owner role, the OwnerMultisig's once the
// deployer hands it over, points the proxy at a new implementation, and the tree, its notes and every token stay where
// they are. A new implementation must keep this contract's storage layout and its bases' (AbstractCoinVault, Merkle,
// AccessControl, ReentrancyGuard) and only add variables after them.
// USDr's precompile's TransferWithAuthorization: anyone may submit it (axyl native_erc20/abi.rs).
interface IUsdrTransferAuthorization {
    // solhint-disable-next-line func-name-mixedcase
    function TransferWithAuthorization(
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

contract SharedVault is Erc20CoinVault, Initializable, UUPSUpgradeable {
    // Who may call the functions that move value besides the forwarder (docs/fees.md, "Who submits"): EnygmaRelay,
    // which checks a shielded fee and pays the treasury in the same transaction, AuctionHouse, and the relayer itself
    // (the faucet, the market maker). Granted by initializeFees, in the upgrade's own call.
    bytes32 public constant SETTLER_ROLE = keccak256("SETTLER");

    // A token id that isn't a token's address.
    error InvalidTokenId(uint256 tokenId);
    // A deposit, send or withdrawal from anyone but the forwarder or a settler.
    error NotSettler(address caller);
    // A SelfTransfer bound to a nullifier that is neither its own first one nor spent earlier in the transaction.
    error UnboundFee(uint256 boundNullifier);

    // The most Transfer proofs one withdrawal takes (partialWithdraw): 9 parts of 8 notes.
    uint256 public constant MAX_WITHDRAWAL_PARTS = 9;

    // Which token a withdrawal paid out, next to its PartialWithdrawal: withdrawals are public, and the auditor, who
    // can't rebuild the withdrawn note, reads the token here.
    event PaidOut(uint256 indexed vaultId, address indexed token, address indexed recipient, uint256 amount);
    // A Transfer circuit's public fee, paid to whoever settled the proof (EnygmaRelay, which pays the treasury its share).
    event FeePaidOut(uint256 indexed vaultId, address indexed token, address indexed to, uint256 amount);

    // The EnygmaDvp the proxy grants the DVP role to: it registers the vault (initializeVault) and settles swaps.
    address private immutable DVP;

    // Where the vault's ERC-721 and ERC-1155 tokens are: set once by the owner (initializeNfts). After every base's
    // storage, as an upgrade must add it.
    NftCustody public nftCustody;

    // The implementation's constructor: the DVP and the forwarder are part of its code (Erc20CoinVault keeps the
    // forwarder immutable), so a new implementation names them again. The implementation itself is never initialized.
    // Only one forwarder: since fees are taken onchain (docs/fees.md), the earlier ones, which anyone could submit to
    // with no fee, are no longer trusted.
    /// @custom:oz-upgrades-unsafe-allow constructor
    constructor(
        address zkDvpContractAddress,
        address trustedForwarder
    ) Erc20CoinVault(zkDvpContractAddress, trustedForwarder) {
        DVP = zkDvpContractAddress;
        _disableInitializers();
    }

    // USDr's depositWithAuthorization: the authorization names depositEscrow(...), the vault submits it (or finds it
    // submitted already) and collects exactly the amount from the escrow. An authorization naming the vault itself, as
    // wallets signed before this version, still works as before.
    function depositWithAuthorization(
        uint256[] memory params,
        bytes calldata ciphertextI,
        bytes calldata ciphertextII,
        DepositAuthorization calldata auth
    ) public override nonReentrant returns (bool) {
        _checkCaller();
        address token = _tokenOf(params[3]);
        uint256 amount = params[0];
        bytes32 nonce = depositNonce(params, ciphertextI, ciphertextII);
        address escrow = depositEscrow(nonce, token, amount);
        // Anyone may have submitted it already; then the USDr waits in the escrow.
        try
            IUsdrTransferAuthorization(token).TransferWithAuthorization(
                auth.from,
                escrow,
                amount,
                auth.validAfter,
                auth.validBefore,
                nonce,
                auth.v,
                auth.r,
                auth.s
            )
        {} catch {} // solhint-disable-line no-empty-blocks
        // solhint-disable-next-line gas-strict-inequalities
        if (IERC20(token).balanceOf(escrow) >= amount) {
            uint256 balanceBefore = IERC20(token).balanceOf(address(this));
            new DepositEscrow{salt: nonce}(IERC20(token), amount);
            _requireReceived(IERC20(token), balanceBefore, amount);
        } else {
            _receiveWithAuthorization(token, amount, nonce, auth, false);
        }
        _insertDeposit(params, ciphertextI, ciphertextII);
        return true;
    }

    // Where a USDr deposit's authorization sends the tokens: a CREATE2 address of this vault's, from the deposit's nonce
    // (which commits to its note), the token and the amount.
    function depositEscrow(bytes32 nonce, address token, uint256 amount) public view returns (address) {
        bytes32 initCode = keccak256(abi.encodePacked(type(DepositEscrow).creationCode, abi.encode(token, amount)));
        return address(uint160(uint256(keccak256(abi.encodePacked(bytes1(0xff), address(this), nonce, initCode)))));
    }

    // The circuits this vault accepts, by a receipt's shape (docs/circuits.md): the Transfer and SelfTransfer circuits at
    // 2, 4 and 8 inputs (PinnedVerifier slots 10 to 15, statement length 3n + 7, two outputs or one), and the legacy
    // Payment (0), Payment2in (1) and PaymentRelayerFeePublic (3), which the verifier accepts until its owner retires
    // them. Any other slot, the DvP initiator's (23) above all, could hold a key the owners register later without a
    // circuit behind it that keeps value in balance.
    function _verificationKeyId(IEnygmaDvp.ProofReceipt memory receipt) internal pure override returns (uint256) {
        uint256 n = receipt.numberOfInputs;
        uint256 m = receipt.numberOfOutputs;
        uint256 len = receipt.statement.length;
        if (_isTransfer(receipt))
            return
                10 +
                (
                    n == 2
                        ? 0
                        : n == 4
                            ? 2
                            : 4
                ) +
                (m == 1 ? 1 : 0);
        if (m == 2 && n == 1 && len == 8) return VK_ID_ERC20_JOINSPLIT;
        if (m == 2 && n == 2 && len == 11) return VK_ID_ERC20_JOINSPLIT_2INPUT;
        if (m == 3 && n == 1 && len == 10) return VK_ID_ERC20_JOINSPLIT_RELAYER;
        revert InvalidStatmentSize();
    }

    // A Transfer or SelfTransfer circuit's receipt: 2, 4 or 8 inputs, two outputs or one, statement length 3n + 7.
    function _isTransfer(IEnygmaDvp.ProofReceipt memory receipt) private pure returns (bool) {
        uint256 n = receipt.numberOfInputs;
        uint256 m = receipt.numberOfOutputs;
        return (n == 2 || n == 4 || n == 8) && (m == 1 || m == 2) && receipt.statement.length == 3 * n + 7;
    }

    // Every receipt this vault takes carries its address and the ciphertexts' hash, a SelfTransfer's (one output) too.
    function _bindsVault(IEnygmaDvp.ProofReceipt memory) internal pure override returns (bool) {
        return true;
    }

    // transferV2 settles payments (two outputs) and, from the Transfer circuits on, merges and fee legs (one output).
    function _requireStandaloneTransfer(IEnygmaDvp.ProofReceipt memory receipt) internal pure override {
        if (receipt.statement[0] != 0) revert IEnygmaDvp.InvalidPaymentMessage();
    }

    // A withdrawal's receipt has two outputs: the payout and the change; _verificationKeyId checks the rest.
    function _requirePlainPaymentShape(IEnygmaDvp.ProofReceipt memory receipt) internal pure override {
        if (receipt.numberOfOutputs != 2) revert InvalidNumberOfOutputs();
    }

    // After a Transfer circuit's receipt is settled: its public fee (statement: …, commitments, address, fee, fee token,
    // [bound nullifier,] ciphertext hash) is paid out to whoever settled it, in its token, which the proof binds to its
    // notes' (FeePaidOut, not PaidOut: it is no withdrawal); a SelfTransfer's bound nullifier must be its own first
    // nullifier (a merge, or a fee that pays for no other spend) or one this vault spent earlier in the transaction.
    function _afterSpend(IEnygmaDvp.ProofReceipt memory receipt) internal override {
        if (!_isTransfer(receipt)) return;
        uint256 n = receipt.numberOfInputs;
        uint256 feeIndex = 2 + 3 * n + receipt.numberOfOutputs;
        if (receipt.numberOfOutputs == 1) {
            uint256 bound = receipt.statement[feeIndex + 2];
            if (bound != receipt.statement[1 + 2 * n] && !_spentNow(bound)) revert UnboundFee(bound);
        }
        uint256 fee = receipt.statement[feeIndex];
        if (fee != 0) {
            uint256 tokenId = receipt.statement[feeIndex + 1];
            emit FeePaidOut(_vaultId, _tokenOf(tokenId), msg.sender, fee);
            Erc20CoinVault._payOut(tokenId, msg.sender, fee);
        }
    }

    // partialWithdraw, and a withdrawal in parts (docs/circuits.md, "Withdraw in parts"): up to MAX_WITHDRAWAL_PARTS
    // Transfer proofs of up to 8 notes each, all to `recipient` in one token, in one call. The gas forwarder reads a
    // withdrawal's amount and token from partialWithdraw's withdrawParams[0] and [1] to take its token fee, so a
    // withdrawal in parts keeps that function and those two: withdrawParams is [total, token id, each part's amount],
    // `receipt` the first part, ciphertextI abi.encode(the other parts' receipts) and ciphertextII abi.encode(bytes[]
    // capsules, bytes[] notes), every part's change note's, in order.
    function partialWithdraw(
        uint256[] memory withdrawParams,
        address recipient,
        IEnygmaDvp.ProofReceipt memory receipt,
        bytes calldata ciphertextI,
        bytes calldata ciphertextII
    ) public override nonReentrant returns (bool) {
        _checkCaller();
        if (withdrawParams.length == 2) {
            _requirePlainPaymentShape(receipt);
            _settlePartialWithdraw(withdrawParams, recipient, receipt, ciphertextI, ciphertextII);
            return true;
        }
        _withdrawInParts(withdrawParams, recipient, receipt, ciphertextI, ciphertextII);
        return true;
    }

    function _withdrawInParts(
        uint256[] memory withdrawParams,
        address recipient,
        IEnygmaDvp.ProofReceipt memory first,
        bytes calldata ciphertextI,
        bytes calldata ciphertextII
    ) private {
        uint256 parts = withdrawParams.length - 2;
        IEnygmaDvp.ProofReceipt[] memory rest = abi.decode(ciphertextI, (IEnygmaDvp.ProofReceipt[]));
        (bytes[] memory capsules, bytes[] memory notes) = abi.decode(ciphertextII, (bytes[], bytes[]));
        if (
            parts > MAX_WITHDRAWAL_PARTS ||
            rest.length + 1 != parts ||
            capsules.length != parts ||
            notes.length != parts
        ) {
            revert InvalidNumberOfInputs();
        }
        uint256 total;
        for (uint256 i = 0; i < parts; i++) {
            total += _withdrawPart(withdrawParams, i, recipient, i == 0 ? first : rest[i - 1], capsules[i], notes[i]);
        }
        if (total != withdrawParams[0]) revert ZeroWithdrawAmount();
    }

    function _withdrawPart(
        uint256[] memory withdrawParams,
        uint256 i,
        address recipient,
        IEnygmaDvp.ProofReceipt memory receipt,
        bytes memory capsule,
        bytes memory note
    ) private returns (uint256 amount) {
        if (!_isTransfer(receipt)) revert InvalidStatmentSize();
        _requirePlainPaymentShape(receipt);
        uint256[] memory part = new uint256[](2);
        part[0] = amount = withdrawParams[2 + i];
        part[1] = withdrawParams[1];
        _settlePartialWithdraw(part, recipient, receipt, capsule, note);
    }

    // initialize runs once, through the proxy, in place of the constructor: the vault's roles live in the proxy's
    // storage. `owner` may upgrade the vault and hands that power over with the admin role (the deploy script gives
    // both to the OwnerMultisig). EnygmaDvp.registerVault then initializes the tree.
    function initialize(address owner) external initializer {
        _name = "Enygma shared vault";
        _grantRole(DEFAULT_DVP_ROLE, DVP);
        _grantRole(DEFAULT_OWNER_ROLE, owner);
        _grantRole(DEFAULT_ADMIN_ROLE, owner);
    }

    // The second version's setup, run once by the owner, in the upgrade's own call (upgradeToAndCall) or, in a new
    // deployment, after initialize: the custody that holds the NFTs, made for this vault.
    function initializeNfts(NftCustody custody) external reinitializer(2) onlyRole(DEFAULT_OWNER_ROLE) {
        if (custody.VAULT() != address(this)) revert InvalidTokenId(0);
        nftCustody = custody;
    }

    // The third version's setup, run once by the owner in the upgrade's own call (upgradeToAndCall): from then on only
    // the forwarder and `settlers` move value (docs/fees.md, "Fees onchain"). A vault whose NFTs aren't on yet (no
    // custody) gets `custody` here too, since initializeNfts can't run after this.
    function initializeFees(
        address[] calldata settlers,
        NftCustody custody
    ) external reinitializer(3) onlyRole(DEFAULT_OWNER_ROLE) {
        for (uint256 i = 0; i < settlers.length; i++) _grantRole(SETTLER_ROLE, settlers[i]);
        if (address(nftCustody) == address(0) && address(custody) != address(0)) {
            if (custody.VAULT() != address(this)) revert InvalidTokenId(0);
            nftCustody = custody;
        }
    }

    // The fourth version's setup, run once by the owner in the upgrade's own call (upgradeToAndCall), after
    // initializeFees: the vault verifies with `verifier`, the PinnedVerifier of the Transfer circuits, and `settlers`
    // (the EnygmaRelay that takes the Transfer circuits' fees) may settle. Version 3's setup has run, or this does it:
    // `custody` as initializeFees takes it.
    function initializeCircuits(
        address verifier,
        address[] calldata settlers,
        NftCustody custody
    ) external reinitializer(4) onlyRole(DEFAULT_OWNER_ROLE) {
        _verifierContractAddress = verifier;
        for (uint256 i = 0; i < settlers.length; i++) _grantRole(SETTLER_ROLE, settlers[i]);
        if (address(nftCustody) == address(0) && address(custody) != address(0)) {
            if (custody.VAULT() != address(this)) revert InvalidTokenId(0);
            nftCustody = custody;
        }
    }

    // Only the forwarder (the account's signed request, whose fees it takes) and the settlers move value here: a call
    // from anyone else would skip the fees. From initializeFees on (version 3); a vault before it is open, as it was.
    function _checkCaller() internal view override {
        if (_getInitializedVersion() < 3) return;
        if (!isTrustedForwarder(msg.sender) && !hasRole(SETTLER_ROLE, msg.sender)) revert NotSettler(msg.sender);
    }

    // A deposit of an ERC-721 or an ERC-1155: depositV2's params and ciphertexts, params[3] the asset's id in the
    // custody, and three more naming it: params[4] its standard (1 ERC-721, with params[0] = 1; 2 ERC-1155),
    // params[5] the token, params[6] the token's id. The custody pulls them from the depositor, who approved it.
    function depositNftV2(
        uint256[] memory params,
        bytes calldata ciphertextI,
        bytes calldata ciphertextII
    ) external nonReentrant returns (bool) {
        _checkCaller();
        uint256 assetId = nftCustody.pull(
            _depositor(),
            uint8(params[4]),
            address(uint160(params[5])),
            params[6],
            params[0]
        );
        if (assetId != params[3]) revert InvalidTokenId(params[3]);
        _insertDeposit(params, ciphertextI, ciphertextII);
        return true;
    }

    // A token id is the token's address, so ids above 160 bits, which would name the same token under a second id, and
    // 0, which names none, are refused.
    function _tokenOf(uint256 tokenId) internal pure override returns (address) {
        if (tokenId == 0 || tokenId > type(uint160).max) revert InvalidTokenId(tokenId);
        return address(uint160(tokenId));
    }

    // An NFT's id is above 160 bits: the custody pays it out.
    function _payOut(uint256 tokenId, address recipient, uint256 amount) internal override {
        bool nft = tokenId > type(uint160).max;
        address token = nft ? nftCustody.payOut(tokenId, recipient, amount) : _tokenOf(tokenId);
        emit PaidOut(_vaultId, token, recipient, amount);
        if (!nft) super._payOut(tokenId, recipient, amount);
    }

    // The ERC-20 a token id names: its address, for the wallet and the relayer.
    function tokenOf(uint256 tokenId) external pure returns (address) {
        return _tokenOf(tokenId);
    }

    // The older withdrawal and the ownership proof name no token id; this vault has no single token to give them. The
    // other legacy paths are ones the app never calls: a deposit without its note's ciphertexts, a transfer without
    // them, a withdrawal without the change's, and the relayer-fee withdrawal.
    function withdraw(uint256[] memory, address, IEnygmaDvp.ProofReceipt memory) public pure override returns (bool) {
        revert NotImplemented();
    }

    function verifyOwnership(uint256[] memory, IEnygmaDvp.ProofReceipt memory) public pure override returns (bool) {
        revert NotImplemented();
    }

    function deposit(uint256[] memory) public pure override returns (bool) {
        revert NotImplemented();
    }

    function transfer(IEnygmaDvp.ProofReceipt memory) public pure override returns (bool) {
        revert NotImplemented();
    }

    function withdrawV2(uint256[] memory, address, IEnygmaDvp.ProofReceipt memory) public pure override returns (bool) {
        revert NotImplemented();
    }

    function partialWithdrawWithRelayerFee(
        uint256[] memory,
        address,
        IEnygmaDvp.ProofReceipt memory,
        bytes calldata,
        bytes calldata
    ) public pure override returns (bool) {
        revert NotImplemented();
    }

    // EnygmaDvp's payment functions settle a proof through these two, from any caller and with no fee: refused, like the
    // two-leg DvP's. Private swaps lock, spend and register notes one by one (PrivateSwaps), which stays.
    function nullifyFromReceipt(IEnygmaDvp.ProofReceipt memory) public pure override returns (bool) {
        revert NotImplemented();
    }

    function insertCommitmentsFromReceipt(IEnygmaDvp.ProofReceipt memory) public pure override returns (bool) {
        revert NotImplemented();
    }

    // EnygmaDvp's two-leg DvP settles through these; it never settles in this vault (private swaps use PrivateSwaps).
    function addPendingProofReceipt(IEnygmaDvp.ProofReceipt memory) public pure override returns (bool) {
        revert NotImplemented();
    }

    function getPendingProofReceipt(uint256) public pure override returns (IEnygmaDvp.ProofReceipt memory) {
        revert NotImplemented();
    }

    // Only the owner (the OwnerMultisig) points the proxy at a new implementation; the role is the whole check.
    // solhint-disable-next-line no-empty-blocks
    function _authorizeUpgrade(address) internal override onlyRole(DEFAULT_OWNER_ROLE) {}
}

