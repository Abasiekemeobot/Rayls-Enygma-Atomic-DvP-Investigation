// SPDX-License-Identifier: SSPL-1.0
pragma solidity 0.8.28;

import {ISwapVault, PrivateSwaps} from "./PrivateSwaps.sol";

// Where the live EnygmaRelay is: the gas forwarder names it (RlsGasForwarder.relay), and the owners repoint it there.
interface IRelaySource {
    function relay() external view returns (address);
}

// PrivateSwaps that takes its calls (offer, accept, take back, edit, reclaim) only from the EnygmaRelay the gas
// forwarder names (docs/dvp.md, "Versions"; docs/fees.md, "Fees onchain"). EnygmaRelay runs each step only beside its
// gas, a shielded RLS payment to the relayer's note it checks against EnygmaFeeTable at the signed price (FeeTooLow),
// and pays the Rayls Foundation its 15% commission in the same transaction; so no step skips the fee, as a direct call
// to the first versions did. The relay is read from the forwarder on every call, so a later EnygmaRelay the owners point
// the forwarder at takes over with no new PrivateSwaps.
contract RelayedPrivateSwaps is PrivateSwaps {
    IRelaySource public immutable FORWARDER;

    constructor(
        ISwapVault vault,
        uint256 offerKey,
        uint256 acceptKey,
        IRelaySource forwarder
    ) PrivateSwaps(vault, offerKey, acceptKey) {
        FORWARDER = forwarder;
    }

    function _onlyRelay() internal view override {
        if (msg.sender != FORWARDER.relay()) revert NotRelay(msg.sender);
    }
}

