// SPDX-License-Identifier: SSPL-1.0
pragma solidity 0.8.28;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";

import {IEnygmaDvp} from "./interfaces/IEnygmaDvp.sol";
import {IPoseidonWrapper} from "./interfaces/IPoseidonWrapper.sol";
import {Erc20CoinVault} from "./Erc20CoinVault.sol";
import {EnygmaFeeTable} from "./EnygmaFeeTable.sol";
import {RlsGasForwarder} from "./RlsGasForwarder.sol";
import {SignedRlsRate} from "./SignedRlsRate.sol";

interface IRelayVault {
    function getHashContractAddress() external view returns (address);
    function getAssetContractAddress() external view returns (address);
}

interface IRelayRegistry {
    function getKeys(address user) external view returns (uint256 pkSpend, bytes memory pkView);
}

// EnygmaRelay is how the relayer sends what an account pays for from shielded RLS (docs/fees.md, "Shielded fees"): a
// private send, a private unshield, a DvP step, a swap, an auction's bid or deletion, or a forwarded request whose gas a
// shielded payment pays. It runs the calls in one transaction, each required to succeed, like Multicall3, and in the
// same transaction checks the fee and pays the treasury:
//   - the fee is a note for the relayer's registered keys, an output of one of the calls' transferV2 proofs: its
//     commitment is rebuilt from the relayer's spend key, the salt and the amount the relayer passes, with the vault's
//     own Poseidon, so the amount is the note's;
//   - it is at least what EnygmaFeeTable says the action costs (actionFee at this block's base fee, in the note's
//     token), else FeeTooLow: a send's fee is fixed in its proof, so it is priced upfront from the table, not measured;
//   - the Rayls Foundation's commission in it (splitFee) goes from the relayer's public balance of that token to the
//     treasury. The relayer keeps the note.
//
// Only the relayer the forwarder names calls it, and it calls only the targets its owner (the OwnerMultisig) lists:
// the vaults, PrivateSwaps, the forwarder. The shared vault takes sends, deposits and withdrawals only from the
// forwarder, this contract, AuctionHouse and the relayer (SharedVault, SETTLER_ROLE), so no account settles there
// without the fee.
//
// Every call carries the rate its fees convert at (docs/fees.md, "The rate"): a price the fee service signed offchain,
// which the relay verifies first with the table's SignedRlsRate (signer, age, bounds) and which then holds for the rest
// of the transaction. A forwarded request paid from public RLS comes through `forward`, so the forwarder charges at it
// too. This second version replaced the first, which read a pushed rate (RlsOracle); the relayer drives either, by the
// rate source the live table names.
contract EnygmaRelay {
    using SafeERC20 for IERC20;

    struct Call {
        address target;
        bytes data;
    }

    // Fee.callIndex for a fee the relayer's own account was paid inside a larger payment it checked itself: a swap whose
    // gas is in the account's payment to the market maker, which is the relayer's account (docs/swaps.md). The
    // commission is paid all the same.
    uint256 public constant NO_NOTE = type(uint256).max;
    // Fee.callIndex for a fee the calls pay to this contract in public: a Transfer circuit's fee, which the shared vault
    // pays out to whoever settles the proof (docs/circuits.md, "Fees in the proof"). The amount is what arrived here
    // during the calls, never what the relayer says; it is checked as any fee, the treasury gets its share and the
    // relayer the rest, all in the same transaction.
    uint256 public constant RECEIVED = type(uint256).max - 1;

    // Which note pays: calls[callIndex]'s transferV2 output `output`, of `amount` of `token` (its id in the shared vault is
    // the token's address, 0 in a single-token vault), opened by `salt`; `action` names its gas in the fee table, and
    // `beside` says it is a payment of its own beside the action.
    struct Fee {
        uint256 callIndex;
        uint256 output;
        address token;
        bool beside;
        uint256 salt;
        uint256 amount;
        bytes32 action;
    }

    RlsGasForwarder public immutable FORWARDER;
    IRelayRegistry public immutable REGISTRY;
    // The shared vault, whose notes' token id is their token's address.
    address public immutable SHARED_VAULT;

    address public owner;
    mapping(address => bool) public isTarget;

    event FeeSettled(
        bytes32 indexed action,
        address indexed token,
        uint256 amount,
        uint256 relayerPart,
        uint256 treasuryPart
    );
    event TargetSet(address indexed target, bool allowed);
    event OwnershipTransferred(address indexed previousOwner, address indexed newOwner);

    error NotOwner(address caller);
    error NotRelayer(address caller);
    error TargetNotAllowed(address target);
    error NotAFeePayment();
    error FeeNoteMismatch(uint256 commitment, uint256 expected);
    error FeeTooLow(uint256 amount, uint256 minimum);
    error WrongToken(address token);
    error NotAForwardedCall(bytes4 selector);

    constructor(RlsGasForwarder forwarder, IRelayRegistry registry, address sharedVault, address owner_) {
        FORWARDER = forwarder;
        REGISTRY = registry;
        SHARED_VAULT = sharedVault;
        owner = owner_;
        emit OwnershipTransferred(address(0), owner_);
    }

    modifier onlyOwner() {
        if (msg.sender != owner) revert NotOwner(msg.sender);
        _;
    }

    function setTargets(address[] calldata targets, bool allowed) external onlyOwner {
        for (uint256 i = 0; i < targets.length; i++) {
            isTarget[targets[i]] = allowed;
            emit TargetSet(targets[i], allowed);
        }
    }

    function transferOwnership(address newOwner) external onlyOwner {
        emit OwnershipTransferred(owner, newOwner);
        owner = newOwner;
    }

    // Verifies `price`, runs `calls`, checks `fee` and pays the treasury its part. Bubbles the first revert.
    function relay(
        Call[] calldata calls,
        Fee calldata fee,
        SignedRlsRate.Price calldata price,
        bytes calldata priceSignature
    ) external {
        address relayer = FORWARDER.relayer();
        if (msg.sender != relayer) revert NotRelayer(msg.sender);
        EnygmaFeeTable table = _verifyPrice(price, priceSignature);
        bool received = fee.callIndex == RECEIVED;
        if (fee.callIndex != NO_NOTE && !received) _checkNote(calls[fee.callIndex], fee, relayer);
        uint256 balanceBefore = received ? IERC20(fee.token).balanceOf(address(this)) : 0;

        for (uint256 i = 0; i < calls.length; i++) {
            Call calldata c = calls[i];
            if (!isTarget[c.target]) revert TargetNotAllowed(c.target);
            // solhint-disable-next-line avoid-low-level-calls
            (bool ok, bytes memory result) = c.target.call(c.data);
            if (!ok) {
                // solhint-disable-next-line no-inline-assembly
                assembly {
                    revert(add(result, 32), mload(result))
                }
            }
        }

        _settle(
            table,
            fee,
            relayer,
            received ? IERC20(fee.token).balanceOf(address(this)) - balanceBefore : fee.amount,
            received
        );
    }

    // Checks the fee, `amount`, against the table (FeeTooLow) and pays the treasury its part: from what this contract
    // received (RECEIVED), the rest to the relayer, or else from the relayer's balance.
    function _settle(EnygmaFeeTable table, Fee calldata fee, address relayer, uint256 amount, bool received) private {
        (bool priced, uint256 minimum) = table.inToken(
            fee.token,
            table.actionFee(fee.action, fee.beside, block.basefee)
        );
        if (priced && amount < minimum) revert FeeTooLow(amount, minimum);
        (uint256 relayerPart, uint256 treasuryPart) = priced ? table.splitFee(amount) : (amount, 0);
        if (received) {
            if (treasuryPart != 0) IERC20(fee.token).safeTransfer(FORWARDER.treasury(), treasuryPart);
            if (relayerPart != 0) IERC20(fee.token).safeTransfer(relayer, relayerPart);
        } else if (treasuryPart != 0) {
            IERC20(fee.token).safeTransferFrom(relayer, FORWARDER.treasury(), treasuryPart);
        }
        emit FeeSettled(fee.action, fee.token, amount, relayerPart, treasuryPart);
    }

    // A signed request the account pays for from public RLS (RlsGasForwarder.execute or executeWithTokenFee, encoded):
    // verifies `price`, then has the forwarder run it, which charges at that rate. Returns what the forwarder returned.
    function forward(
        bytes calldata forwarderCall,
        SignedRlsRate.Price calldata price,
        bytes calldata priceSignature
    ) external returns (bytes memory result) {
        if (msg.sender != FORWARDER.relayer()) revert NotRelayer(msg.sender);
        bytes4 selector = forwarderCall.length < 4 ? bytes4(0) : bytes4(forwarderCall[:4]);
        if (selector != RlsGasForwarder.execute.selector && selector != RlsGasForwarder.executeWithTokenFee.selector) {
            revert NotAForwardedCall(selector);
        }
        _verifyPrice(price, priceSignature);
        bool ok;
        // solhint-disable-next-line avoid-low-level-calls
        (ok, result) = address(FORWARDER).call(forwarderCall);
        if (!ok) {
            // solhint-disable-next-line no-inline-assembly
            assembly {
                revert(add(result, 32), mload(result))
            }
        }
    }

    // The forwarder's fee table, with `price` verified by its rate source for the rest of the transaction.
    function _verifyPrice(
        SignedRlsRate.Price calldata price,
        bytes calldata signature
    ) private returns (EnygmaFeeTable table) {
        table = FORWARDER.feeTable();
        SignedRlsRate(address(table.gasRate())).verify(price, signature);
    }

    // The fee note is an output of a vault's transferV2 payment, for the relayer's keys, of `amount` of `token`.
    function _checkNote(Call calldata c, Fee calldata fee, address relayer) private view {
        if (c.data.length < 4 || bytes4(c.data[:4]) != Erc20CoinVault.transferV2.selector || !isTarget[c.target]) {
            revert NotAFeePayment();
        }
        (IEnygmaDvp.ProofReceipt memory receipt, , ) = abi.decode(
            c.data[4:],
            (IEnygmaDvp.ProofReceipt, bytes[], bytes[])
        );
        if (receipt.statement[0] != 0 || fee.output >= receipt.numberOfOutputs) revert NotAFeePayment();
        uint256 tokenId;
        if (c.target == SHARED_VAULT) {
            tokenId = uint256(uint160(fee.token));
        } else if (IRelayVault(c.target).getAssetContractAddress() != fee.token) {
            revert WrongToken(fee.token);
        }
        uint256 commitment = receipt.statement[1 + 3 * receipt.numberOfInputs + fee.output];
        (uint256 pkSpend, ) = REGISTRY.getKeys(relayer);
        uint256 expected = IPoseidonWrapper(IRelayVault(c.target).getHashContractAddress()).poseidon4(
            [pkSpend, fee.salt, fee.amount, tokenId]
        );
        if (commitment != expected) revert FeeNoteMismatch(commitment, expected);
    }
}
