// SPDX-License-Identifier: SSPL-1.0
pragma solidity 0.8.28;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {IERC20Permit} from "@openzeppelin/contracts/token/ERC20/extensions/IERC20Permit.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {ECDSA} from "@openzeppelin/contracts/utils/cryptography/ECDSA.sol";
import {EIP712} from "@openzeppelin/contracts/utils/cryptography/EIP712.sol";

// RlsGasForwarder lets an account pay its gas in RLS. USDr is the chain's gas token, so a relayer submits the
// transaction and pays the gas in USDr; the forwarder then pays the relayer the fee the account signed for, in RLS.
//
// The account signs a ForwardRequest (EIP-712) for one call. Anyone may submit it: the submitter (msg.sender) is the
// relayer and receives the fee. The call reaches the target with the account appended to its calldata (ERC-2771), so a
// target that trusts this forwarder (ERC2771Context) sees the account as _msgSender().
//
// The fee moves with transferFrom, so the account needs an RLS allowance for this contract. A request can carry an
// EIP-2612 permit for it, so an account's first transaction needs no USDr either.
//
// A call that reverts reverts the whole transaction, fee included: the relayer simulates before submitting.
contract RlsGasForwarder is EIP712 {
    using SafeERC20 for IERC20;

    struct ForwardRequest {
        address from; // the account: signer, payer of the fee and _msgSender() of the call
        address to;
        uint256 gas; // gas forwarded to the call
        uint256 nonce; // must equal nonces[from]
        uint256 deadline; // unix time after which the request can't run
        uint256 fee; // RLS (in wei) paid by `from` to the relayer
        bytes data;
    }

    // An EIP-2612 permit from `from` to this contract. deadline == 0 means none.
    struct Permit {
        uint256 value;
        uint256 deadline;
        uint8 v;
        bytes32 r;
        bytes32 s;
    }

    bytes32 private constant _FORWARD_REQUEST_TYPEHASH = keccak256(
        "ForwardRequest(address from,address to,uint256 gas,uint256 nonce,uint256 deadline,uint256 fee,bytes data)"
    );

    IERC20 private immutable RLS_TOKEN;

    mapping(address => uint256) public nonces;

    event Relayed(address indexed from, address indexed to, uint256 nonce, address indexed relayer, uint256 fee);

    error Expired(uint256 deadline);
    error InvalidNonce(address from, uint256 expected, uint256 got);
    error InvalidSigner(address signer, address from);

    constructor(IERC20 rls_) EIP712("RlsGasForwarder", "1") {
        RLS_TOKEN = rls_;
    }

    // Runs a signed request: checks it, takes the fee in RLS for the caller, then makes the call as `from`. Returns
    // the call's return data; bubbles its revert.
    function execute(
        ForwardRequest calldata req,
        bytes calldata signature,
        Permit calldata permit
    ) external returns (bytes memory) {
        // solhint-disable-next-line gas-strict-inequalities, not-rely-on-time
        if (block.timestamp > req.deadline) revert Expired(req.deadline);
        if (req.nonce != nonces[req.from]) revert InvalidNonce(req.from, nonces[req.from], req.nonce);
        address signer = ECDSA.recover(_hashTypedDataV4(_structHash(req)), signature);
        if (signer != req.from) revert InvalidSigner(signer, req.from);
        nonces[req.from] = req.nonce + 1;

        if (permit.deadline != 0) {
            // Anyone can submit a signed permit, so it may already have been used. Then the allowance is in place and
            // the transfer below succeeds; if it isn't, the transfer fails.
            try
                IERC20Permit(address(RLS_TOKEN)).permit(
                    req.from,
                    address(this),
                    permit.value,
                    permit.deadline,
                    permit.v,
                    permit.r,
                    permit.s
                )
            {} catch {} // solhint-disable-line no-empty-blocks
        }
        if (req.fee != 0) RLS_TOKEN.safeTransferFrom(req.from, msg.sender, req.fee);

        // solhint-disable-next-line avoid-low-level-calls
        (bool success, bytes memory result) = req.to.call{gas: req.gas}(abi.encodePacked(req.data, req.from));
        // A relayer could pass too little gas for the call to run (EIP-150 keeps 1/64 back) and still take the fee.
        // If less than 1/63 of req.gas is left, the call may have been starved, so the transaction fails instead.
        if (gasleft() <= req.gas / 63) {
            // solhint-disable-next-line no-inline-assembly
            assembly {
                invalid()
            }
        }
        if (!success) {
            // solhint-disable-next-line no-inline-assembly
            assembly {
                revert(add(result, 32), mload(result))
            }
        }
        emit Relayed(req.from, req.to, req.nonce, msg.sender, req.fee);
        return result;
    }

    // The token fees are paid in.
    function rls() external view returns (IERC20) {
        return RLS_TOKEN;
    }

    // The EIP-712 domain separator, for off-chain signers that don't read eip712Domain().
    // solhint-disable-next-line func-name-mixedcase
    function DOMAIN_SEPARATOR() external view returns (bytes32) {
        return _domainSeparatorV4();
    }

    function _structHash(ForwardRequest calldata req) private pure returns (bytes32) {
        return
            keccak256(
                abi.encode(
                    _FORWARD_REQUEST_TYPEHASH,
                    req.from,
                    req.to,
                    req.gas,
                    req.nonce,
                    req.deadline,
                    req.fee,
                    keccak256(req.data)
                )
            );
    }
}
