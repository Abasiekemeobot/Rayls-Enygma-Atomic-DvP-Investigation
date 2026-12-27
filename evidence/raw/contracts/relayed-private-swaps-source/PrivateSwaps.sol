// SPDX-License-Identifier: SSPL-1.0
pragma solidity 0.8.28;

import {IEnygmaDvp} from "./interfaces/IEnygmaDvp.sol";
import {CiphertextHash} from "./CiphertextHash.sol";

// The vault calls a swap makes: the shared vault's views, and the DVP role's calls (AbstractCoinVault), which the
// OwnerMultisig grants this contract.
interface ISwapVault {
    function getVaultId() external view returns (uint256);
    function getVerifierContractAddress() external view returns (address);
    function isValidRoot(uint256 treeNumber, uint256 root) external view returns (bool);
    function isValidNullifier(uint256 treeNumber, uint256 nullifier) external view returns (bool);
    function isLocked(uint256 treeNumber, uint256 nullifier) external view returns (bool);
    function lockCoin(uint256 treeNumber, uint256 nullifier) external returns (bool);
    function unlockCoin(uint256 treeNumber, uint256 nullifier) external returns (bool);
    function nullifyCoin(uint256 treeNumber, uint256 nullifier) external returns (bool);
    function registerCoins(uint256[] memory commitments) external returns (bool);
}

interface ISwapVerifier {
    function verifyProof(
        uint256 verificationKeyIndex,
        IEnygmaDvp.SnarkProof memory proof,
        uint256[] memory inputs
    ) external view returns (bool);
}

// PrivateSwaps settles private swaps between two accounts in the shared vault (docs/dvp.md): delivery versus payment,
// with nobody in the middle. Alice offers part of one of her notes for an amount of another token, to one account
// (Bob); her proof (DvpOffer) locks her note and publishes the notes and terms, each encrypted with ML-KEM to its
// owner's view key. Bob accepts with his proof (DvpAccept), which pays what she asked for from one of his notes and names
// the note her offer pays him: both notes are spent and the four new ones inserted in one call, or nothing happens.
// Until then Alice can take her offer back (`takeBack`) or replace it (`edit`) with her take-back key. If it has a
// deadline and Bob doesn't accept by then, anyone can return her whole note to her (`reclaim`).
//
// Nothing here names an account or an amount: the public sees that a swap was offered and settled. The auditor reads
// every note with the escrowed view keys. The relayer submits the calls, so no account's address is in them. This
// version takes them from anyone, so a direct call pays no fee; RelayedPrivateSwaps takes them only from EnygmaRelay,
// which checks each step's fee against EnygmaFeeTable in the same transaction (docs/dvp.md, "Versions").
contract PrivateSwaps {
    // DvpOffer's statement (protocol/circuits/dvp): [treeNumber, root, nullifier, commitB, changeA, commitA,
    // revertCommitA, vault, ciphertextHash].
    uint256 private constant OFFER_LEN = 9;
    uint256 private constant OFFER_COMMIT_B = 3;
    uint256 private constant OFFER_CHANGE_A = 4;
    uint256 private constant OFFER_COMMIT_A = 5;
    uint256 private constant OFFER_REVERT = 6;
    uint256 private constant OFFER_VAULT = 7;
    uint256 private constant OFFER_CIPHERTEXTS = 8;
    // DvpAccept's: [treeNumber, root, nullifier, commitA, changeB, commitB, vault, ciphertextHash].
    uint256 private constant ACCEPT_LEN = 8;
    uint256 private constant ACCEPT_COMMIT_A = 3;
    uint256 private constant ACCEPT_CHANGE_B = 4;
    uint256 private constant ACCEPT_COMMIT_B = 5;
    uint256 private constant ACCEPT_VAULT = 6;
    uint256 private constant ACCEPT_CIPHERTEXTS = 7;
    // Both start [treeNumber, root, nullifier].
    uint256 private constant TREE = 0;
    uint256 private constant ROOT = 1;
    uint256 private constant NULLIFIER = 2;

    // An offer's notes, in the order its proof binds their ciphertexts: COMMIT_B, CHANGE_A, COMMIT_A, REVERT_COMMIT_A,
    // then the two terms for Bob (the asked token and amount; pkAlice and saltA).
    uint256 private constant OFFER_NOTES = 4;
    uint256 private constant OFFER_CIPHERTEXT_COUNT = 6;

    // The soonest an offer may close, so Bob has time to accept. There's no latest: Alice can take it back any time.
    uint256 public constant MIN_DURATION = 5 minutes;
    // The deadline of an offer that stays open until it's accepted or taken back.
    uint256 public constant NO_DEADLINE = type(uint256).max;

    ISwapVault public immutable VAULT;
    // The DvpOffer and DvpAccept verifying keys' slots in the vault's Verifier (spec/keys.json).
    uint256 public immutable OFFER_KEY;
    uint256 public immutable ACCEPT_KEY;

    struct Offer {
        uint256 deadline;
        uint256 treeNumber;
        uint256 nullifier;
        uint256 changeA;
        uint256 commitA;
        uint256 revertCommitA;
        // keccak256 of Alice's take-back key, which takes the offer back or edits it before it settles.
        bytes32 takeBackHash;
    }

    // An offer as Alice submits it: her DvpOffer proof, the six ciphertexts it binds, when it closes (NO_DEADLINE:
    // never) and the hash of her take-back key. The proof binds the last two as well (`_boundHash`).
    struct NewOffer {
        IEnygmaDvp.SnarkProof proof;
        uint256[] statement;
        bytes[] capsules;
        bytes[] encNotes;
        uint256 deadline;
        bytes32 takeBackHash;
    }

    // Open offers by COMMIT_B, the note they pay Bob; closed ones can't open again.
    mapping(uint256 => Offer) private _offers;
    mapping(uint256 => bool) public closed;

    // The vault's own event, so a wallet scanning the vault's notes finds a swap's the same way.
    event EncryptedNote(uint256 indexed vaultId, uint256 indexed commitment, bytes ciphertextI, bytes ciphertextII);
    // An offer, with the terms Bob opens with his view key.
    event Offered(
        uint256 indexed commitB,
        uint256 commitA,
        uint256 deadline,
        bytes termsCapsule,
        bytes termsNote,
        bytes keysCapsule,
        bytes keysNote
    );
    event Settled(uint256 indexed commitB);
    // Alice's whole note came back to her: taken back, or reclaimed after the deadline.
    event Reclaimed(uint256 indexed commitB);
    // Alice replaced her offer with another of the same note (`next`, its COMMIT_B, offered in the same call).
    event Edited(uint256 indexed commitB, uint256 indexed next);

    error BadDeadline();
    error WrongVault();
    error CiphertextHashMismatch();
    error InvalidProof();
    error InvalidMerkleRoot();
    error NoteSpentOrLocked();
    error OfferExists();
    error NoSuchOffer();
    error OfferExpired();
    error OfferStillOpen();
    error AnotherAsk();
    error WrongKey();
    error AnotherNote();
    // RelayedPrivateSwaps: the call didn't come through the live EnygmaRelay.
    error NotRelay(address caller);

    constructor(ISwapVault vault, uint256 offerKey, uint256 acceptKey) {
        VAULT = vault;
        OFFER_KEY = offerKey;
        ACCEPT_KEY = acceptKey;
    }

    function offerOf(uint256 commitB) external view returns (Offer memory) {
        return _offers[commitB];
    }

    // Alice's offer. Her note is locked until it settles or comes back to her.
    function offer(NewOffer calldata next) external {
        _onlyRelay();
        _offer(next);
    }

    // Bob's acceptance: his proof pays the offer's COMMIT_A and names its COMMIT_B. Both notes are spent and the four new
    // ones inserted: Bob's COMMIT_B and change, Alice's change and COMMIT_A.
    function accept(
        IEnygmaDvp.SnarkProof calldata proof,
        uint256[] calldata statement,
        bytes calldata capsule,
        bytes calldata encNote
    ) external {
        _onlyRelay();
        if (statement.length != ACCEPT_LEN) revert InvalidProof();
        uint256 commitB = statement[ACCEPT_COMMIT_B];
        Offer memory o = _offers[commitB];
        if (o.deadline == 0) revert NoSuchOffer();
        if (block.timestamp > o.deadline) revert OfferExpired();
        if (statement[ACCEPT_COMMIT_A] != o.commitA) revert AnotherAsk();
        if (statement[ACCEPT_VAULT] != uint256(uint160(address(VAULT)))) revert WrongVault();
        if (statement[ACCEPT_CIPHERTEXTS] != CiphertextHash.ofNote(capsule, encNote)) revert CiphertextHashMismatch();
        _checkNote(statement);
        _verify(ACCEPT_KEY, proof, statement);

        _close(commitB);
        VAULT.unlockCoin(o.treeNumber, o.nullifier);
        VAULT.nullifyCoin(o.treeNumber, o.nullifier);
        VAULT.nullifyCoin(statement[TREE], statement[NULLIFIER]);
        uint256[] memory notes = new uint256[](4);
        notes[0] = commitB;
        notes[1] = o.changeA;
        notes[2] = o.commitA;
        notes[3] = statement[ACCEPT_CHANGE_B];
        VAULT.registerCoins(notes);

        emit EncryptedNote(VAULT.getVaultId(), statement[ACCEPT_CHANGE_B], capsule, encNote);
        emit Settled(commitB);
    }

    // Alice takes her open offer back, before or after its deadline: her whole note comes back (REVERT_COMMIT_A).
    function takeBack(uint256 commitB, bytes32 key) external {
        _onlyRelay();
        _refund(commitB, _closeWithKey(commitB, key));
    }

    // Alice replaces her open offer with another of the same note, to change what she gives or asks, who it's to, or
    // when it closes. The note stays locked throughout, and the old offer's notes never enter the tree.
    function edit(uint256 commitB, bytes32 key, NewOffer calldata next) external {
        _onlyRelay();
        Offer memory o = _closeWithKey(commitB, key);
        if (
            next.statement.length != OFFER_LEN ||
            next.statement[TREE] != o.treeNumber ||
            next.statement[NULLIFIER] != o.nullifier
        ) revert AnotherNote();
        VAULT.unlockCoin(o.treeNumber, o.nullifier);
        emit Edited(commitB, next.statement[OFFER_COMMIT_B]);
        _offer(next);
    }

    // Returns Alice's whole note (REVERT_COMMIT_A) once her offer expired unaccepted. Anyone may ask for it: the note
    // can only go back to her.
    function reclaim(uint256 commitB) external {
        _onlyRelay();
        Offer memory o = _offers[commitB];
        if (o.deadline == 0) revert NoSuchOffer();
        if (block.timestamp <= o.deadline) revert OfferStillOpen();
        _close(commitB);
        _refund(commitB, o);
    }

    // Who may call: anyone here; RelayedPrivateSwaps narrows it to EnygmaRelay.
    // solhint-disable-next-line no-empty-blocks
    function _onlyRelay() internal view virtual {}

    function _offer(NewOffer calldata next) private {
        uint256[] calldata statement = next.statement;
        if (next.deadline < block.timestamp + MIN_DURATION) revert BadDeadline();
        if (statement.length != OFFER_LEN || next.capsules.length != OFFER_CIPHERTEXT_COUNT) revert InvalidProof();
        if (next.encNotes.length != OFFER_CIPHERTEXT_COUNT) revert InvalidProof();
        if (statement[OFFER_VAULT] != uint256(uint160(address(VAULT)))) revert WrongVault();
        if (statement[OFFER_CIPHERTEXTS] != _boundHash(next)) revert CiphertextHashMismatch();
        uint256 commitB = statement[OFFER_COMMIT_B];
        if (_offers[commitB].deadline != 0 || closed[commitB]) revert OfferExists();
        _checkNote(statement);
        _verify(OFFER_KEY, next.proof, statement);

        VAULT.lockCoin(statement[TREE], statement[NULLIFIER]);
        _offers[commitB] = Offer({
            deadline: next.deadline,
            treeNumber: statement[TREE],
            nullifier: statement[NULLIFIER],
            changeA: statement[OFFER_CHANGE_A],
            commitA: statement[OFFER_COMMIT_A],
            revertCommitA: statement[OFFER_REVERT],
            takeBackHash: next.takeBackHash
        });

        uint256 vaultId = VAULT.getVaultId();
        for (uint256 i = 0; i < OFFER_NOTES; i++) {
            emit EncryptedNote(vaultId, statement[OFFER_COMMIT_B + i], next.capsules[i], next.encNotes[i]);
        }
        emit Offered(
            commitB,
            statement[OFFER_COMMIT_A],
            next.deadline,
            next.capsules[OFFER_NOTES],
            next.encNotes[OFFER_NOTES],
            next.capsules[OFFER_NOTES + 1],
            next.encNotes[OFFER_NOTES + 1]
        );
    }

    // The ciphertext hash an offer's proof binds: its six ciphertexts' and, as a seventh pair, its deadline and take-back
    // hash with nothing after them (spec/format.md, "Ciphertext hash"). So nobody who copies the proof from the mempool
    // can submit it with another deadline or take-back key.
    function _boundHash(NewOffer calldata next) private pure returns (uint256) {
        bytes32[] memory parts = new bytes32[](2 * OFFER_CIPHERTEXT_COUNT + 2);
        for (uint256 i = 0; i < OFFER_CIPHERTEXT_COUNT; i++) {
            parts[2 * i] = keccak256(next.capsules[i]);
            parts[2 * i + 1] = keccak256(next.encNotes[i]);
        }
        parts[2 * OFFER_CIPHERTEXT_COUNT] = keccak256(abi.encode(next.deadline, next.takeBackHash));
        parts[2 * OFFER_CIPHERTEXT_COUNT + 1] = keccak256("");
        return uint256(keccak256(abi.encodePacked(parts))) % CiphertextHash.SNARK_SCALAR_FIELD;
    }

    // Closes Alice's open offer with her take-back key, before or after its deadline.
    function _closeWithKey(uint256 commitB, bytes32 key) private returns (Offer memory o) {
        o = _offers[commitB];
        if (o.deadline == 0) revert NoSuchOffer();
        if (keccak256(abi.encode(key)) != o.takeBackHash) revert WrongKey();
        _close(commitB);
    }

    function _close(uint256 commitB) private {
        delete _offers[commitB];
        closed[commitB] = true;
    }

    // Spends Alice's locked note into REVERT_COMMIT_A, her whole note again.
    function _refund(uint256 commitB, Offer memory o) private {
        VAULT.unlockCoin(o.treeNumber, o.nullifier);
        VAULT.nullifyCoin(o.treeNumber, o.nullifier);
        uint256[] memory notes = new uint256[](1);
        notes[0] = o.revertCommitA;
        VAULT.registerCoins(notes);
        emit Reclaimed(commitB);
    }

    // The spent note is in the vault's tree, and neither spent nor locked in another offer.
    function _checkNote(uint256[] calldata statement) private view {
        if (!VAULT.isValidRoot(statement[TREE], statement[ROOT])) revert InvalidMerkleRoot();
        if (
            VAULT.isValidNullifier(statement[TREE], statement[NULLIFIER]) ||
            VAULT.isLocked(statement[TREE], statement[NULLIFIER])
        ) revert NoteSpentOrLocked();
    }

    function _verify(uint256 key, IEnygmaDvp.SnarkProof calldata proof, uint256[] calldata statement) private view {
        if (!ISwapVerifier(VAULT.getVerifierContractAddress()).verifyProof(key, proof, statement))
            revert InvalidProof();
    }
}

