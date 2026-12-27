// Copyright 2024-2025, Parity Holding Ltd.
// SPDX-License-Identifier: BUSL-1.1

pragma solidity 0.8.28;

import {IEnygmaDvp} from "./interfaces/IEnygmaDvp.sol";
import {IGenericGroth16Verifier} from "./interfaces/IGenericGroth16Verifier.sol";

contract GenericGroth16Verifier is IGenericGroth16Verifier {
    uint256 private constant SNARK_SCALAR_FIELD =
        21888242871839275222246405745257275088548364400416034343698204186575808495617;

    uint256 private constant PRIME_Q = 21888242871839275222246405745257275088696311157297823662689037894645226208583;
    uint256 private constant PAIRING_INPUT_SIZE = 24;
    uint256 private constant PAIRING_INPUT_WIDTH = 768; // PAIRING_INPUT_SIZE * 32

    function negate(IEnygmaDvp.G1Point memory p) public pure returns (IEnygmaDvp.G1Point memory) {
        if (p.x == 0 && p.y == 0) return IEnygmaDvp.G1Point(0, 0);

        uint256 rh = mulmod(p.x, p.x, PRIME_Q);
        rh = mulmod(rh, p.x, PRIME_Q);
        rh = addmod(rh, 3, PRIME_Q);
        uint256 lh = mulmod(p.y, p.y, PRIME_Q);
        if (lh != rh) revert PointNotOnCurve();

        return IEnygmaDvp.G1Point(p.x, PRIME_Q - (p.y % PRIME_Q));
    }

    function add(
        IEnygmaDvp.G1Point memory p1,
        IEnygmaDvp.G1Point memory p2
    ) public view returns (IEnygmaDvp.G1Point memory) {
        uint256[4] memory input;
        input[0] = p1.x;
        input[1] = p1.y;
        input[2] = p2.x;
        input[3] = p2.y;

        bool success;
        IEnygmaDvp.G1Point memory result;

        // solhint-disable-next-line no-inline-assembly
        assembly {
            success := staticcall(sub(gas(), 2000), 6, input, 0x80, result, 0x40)
        }

        if (!success) revert EcAddFailed();
        return result;
    }

    function scalarMul(IEnygmaDvp.G1Point memory p, uint256 s) public view returns (IEnygmaDvp.G1Point memory r) {
        uint256[3] memory input;
        input[0] = p.x;
        input[1] = p.y;
        input[2] = s;
        bool success;

        // solhint-disable-next-line no-inline-assembly
        assembly {
            success := staticcall(sub(gas(), 2000), 7, input, 0x60, r, 0x40)
        }
        if (!success) revert EcMulFailed();
    }

    function pairing(
        IEnygmaDvp.G1Point memory _a1,
        IEnygmaDvp.G2Point memory _a2,
        IEnygmaDvp.G1Point memory _b1,
        IEnygmaDvp.G2Point memory _b2,
        IEnygmaDvp.G1Point memory _c1,
        IEnygmaDvp.G2Point memory _c2,
        IEnygmaDvp.G1Point memory _d1,
        IEnygmaDvp.G2Point memory _d2
    ) public view returns (bool) {
        uint256[PAIRING_INPUT_SIZE] memory input = [
            _a1.x,
            _a1.y,
            _a2.x[0],
            _a2.x[1],
            _a2.y[0],
            _a2.y[1],
            _b1.x,
            _b1.y,
            _b2.x[0],
            _b2.x[1],
            _b2.y[0],
            _b2.y[1],
            _c1.x,
            _c1.y,
            _c2.x[0],
            _c2.x[1],
            _c2.y[0],
            _c2.y[1],
            _d1.x,
            _d1.y,
            _d2.x[0],
            _d2.x[1],
            _d2.y[0],
            _d2.y[1]
        ];

        uint256[1] memory out;
        bool success;

        // solhint-disable-next-line no-inline-assembly
        assembly {
            success := staticcall(sub(gas(), 2000), 8, input, PAIRING_INPUT_WIDTH, out, 0x20)
        }

        if (!success) revert PairingFailed();
        return out[0] != 0;
    }

    function verify(
        IEnygmaDvp.VerifyingKey memory _vk,
        IEnygmaDvp.SnarkProof memory _proof,
        uint256[] memory _input
    ) public view returns (bool) {
        if (_input.length + 1 != _vk.ic.length) revert InvalidStatementLength();
        IEnygmaDvp.G1Point memory vkX = IEnygmaDvp.G1Point(0, 0);
        for (uint256 i = 0; i < _input.length; i++) {
            if (_input[i] >= SNARK_SCALAR_FIELD) revert InputNotInField();
            vkX = add(vkX, scalarMul(_vk.ic[i + 1], _input[i]));
        }
        vkX = add(vkX, _vk.ic[0]);
        return pairing(negate(_proof.a), _proof.b, _vk.alpha1, _vk.beta2, vkX, _vk.gamma2, _proof.c, _vk.delta2);
    }
}

