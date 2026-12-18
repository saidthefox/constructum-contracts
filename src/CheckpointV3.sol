// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {ECDSA} from "@openzeppelin/contracts/utils/cryptography/ECDSA.sol";
import {EIP712} from "@openzeppelin/contracts/utils/cryptography/EIP712.sol";

/// Threshold-approved commitments to independently replayed Systema forge claims.
///
/// Any account may publish a checkpoint once enough configured verifiers have signed the exact
/// EIP-712 message. The verifier policy can itself change only with the existing threshold's
/// approval: there is no owner, hot poster, or recovery key that can manufacture mint authority.
contract SystemaCheckpointV3 is EIP712 {
    error DuplicateVerifier();
    error EmptyClaimRoot();
    error EmptyGenesisHash();
    error EmptyRecordHeadHash();
    error EmptyRulesetHash();
    error EmptyStateDigest();
    error InsufficientSignatures();
    error InvalidThreshold();
    error InvalidVerifier();
    error SequenceMustAdvance();
    error SignaturesNotSorted();
    error TooManyVerifiers();
    error UnrecognizedVerifier();
    error VerifiersNotSorted();

    uint8 public constant MAX_VERIFIERS = 16;
    bytes32 public constant VERIFIER_SET_HASH_TYPEHASH =
        keccak256("SystemaVerifierSetHashV3(address[] verifiers,uint8 threshold)");
    bytes32 public constant CHECKPOINT_TYPEHASH = keccak256(
        "SystemaCheckpointV3(bytes32 recordGenesisHash,uint64 configurationNonce,bytes32 verifierSetHash,uint64 previousSeq,bytes32 previousRecordHeadHash,bytes32 previousClaimRoot,uint64 seq,bytes32 recordHeadHash,bytes32 claimRoot,bytes32 stateDigest,bytes32 rulesetHash)"
    );
    bytes32 public constant VERIFIER_SET_TYPEHASH = keccak256(
        "SystemaVerifierSetV3(bytes32 recordGenesisHash,uint64 configurationNonce,bytes32 currentVerifierSetHash,uint64 latestSeq,bytes32 currentRecordHeadHash,bytes32 currentClaimRoot,bytes32 newVerifierSetHash)"
    );

    struct Pin {
        bytes32 recordHeadHash;
        bytes32 claimRoot;
        bytes32 stateDigest;
        bytes32 rulesetHash;
    }

    bytes32 public immutable recordGenesisHash;
    uint64 public latestSeq;
    uint64 public configurationNonce;
    uint8 public verifierCount;
    uint8 public threshold;
    bytes32 public currentVerifierSetHash;

    address[] private _verifiers;
    mapping(address => bool) public isVerifier;
    mapping(uint64 => Pin) private _pinAt;

    event Checkpointed(
        uint64 indexed seq,
        bytes32 indexed recordHeadHash,
        bytes32 indexed claimRoot,
        bytes32 stateDigest,
        bytes32 rulesetHash,
        uint8 signatures,
        uint64 configurationNonce
    );
    event VerifierSetChanged(
        uint64 indexed configurationNonce, bytes32 indexed verifierSetHash, uint8 verifierCount, uint8 threshold
    );

    constructor(bytes32 _recordGenesisHash, address[] memory initialVerifiers, uint8 initialThreshold)
        EIP712("Systema Constructum Forge Checkpoint", "3")
    {
        if (_recordGenesisHash == bytes32(0)) revert EmptyGenesisHash();
        recordGenesisHash = _recordGenesisHash;
        _validateVerifierSet(initialVerifiers, initialThreshold);
        _installVerifierSet(initialVerifiers, initialThreshold);
        emit VerifierSetChanged(0, currentVerifierSetHash, verifierCount, threshold);
    }

    function pinAt(uint64 seq) external view returns (Pin memory) {
        return _pinAt[seq];
    }

    function claimRootAt(uint64 seq) external view returns (bytes32) {
        return _pinAt[seq].claimRoot;
    }

    function recordHeadHashAt(uint64 seq) external view returns (bytes32) {
        return _pinAt[seq].recordHeadHash;
    }

    function stateDigestAt(uint64 seq) external view returns (bytes32) {
        return _pinAt[seq].stateDigest;
    }

    function rulesetHashAt(uint64 seq) external view returns (bytes32) {
        return _pinAt[seq].rulesetHash;
    }

    function verifiers() external view returns (address[] memory) {
        return _verifiers;
    }

    function verifierSetHashOf(address[] memory proposedVerifiers, uint8 proposedThreshold)
        public
        pure
        returns (bytes32)
    {
        return keccak256(
            abi.encode(VERIFIER_SET_HASH_TYPEHASH, keccak256(abi.encodePacked(proposedVerifiers)), proposedThreshold)
        );
    }

    /// Digest signed by every verifier. The configuration and current predecessor make a
    /// signature valid for one policy and one append position only.
    function checkpointDigest(
        uint64 seq,
        bytes32 recordHeadHash,
        bytes32 claimRoot,
        bytes32 stateDigest,
        bytes32 rulesetHash
    ) public view returns (bytes32) {
        return _hashTypedDataV4(
            keccak256(
                abi.encode(
                    CHECKPOINT_TYPEHASH,
                    recordGenesisHash,
                    configurationNonce,
                    currentVerifierSetHash,
                    latestSeq,
                    _pinAt[latestSeq].recordHeadHash,
                    _pinAt[latestSeq].claimRoot,
                    seq,
                    recordHeadHash,
                    claimRoot,
                    stateDigest,
                    rulesetHash
                )
            )
        );
    }

    function verifierSetDigest(address[] calldata newVerifiers, uint8 newThreshold) public view returns (bytes32) {
        bytes32 newVerifierSetHash = verifierSetHashOf(newVerifiers, newThreshold);
        return _hashTypedDataV4(
            keccak256(
                abi.encode(
                    VERIFIER_SET_TYPEHASH,
                    recordGenesisHash,
                    configurationNonce,
                    currentVerifierSetHash,
                    latestSeq,
                    _pinAt[latestSeq].recordHeadHash,
                    _pinAt[latestSeq].claimRoot,
                    newVerifierSetHash
                )
            )
        );
    }

    /// Publish a threshold-approved checkpoint. Signatures must be ordered by recovered signer
    /// address, strictly ascending. That both deduplicates them and keeps verification bounded.
    function checkpoint(
        uint64 seq,
        bytes32 recordHeadHash,
        bytes32 claimRoot,
        bytes32 stateDigest,
        bytes32 rulesetHash,
        bytes[] calldata signatures
    ) external {
        if (seq <= latestSeq) revert SequenceMustAdvance();
        if (recordHeadHash == bytes32(0)) revert EmptyRecordHeadHash();
        if (claimRoot == bytes32(0)) revert EmptyClaimRoot();
        if (stateDigest == bytes32(0)) revert EmptyStateDigest();
        if (rulesetHash == bytes32(0)) revert EmptyRulesetHash();
        _verifyCurrentThreshold(checkpointDigest(seq, recordHeadHash, claimRoot, stateDigest, rulesetHash), signatures);

        _pinAt[seq] = Pin({
            recordHeadHash: recordHeadHash, claimRoot: claimRoot, stateDigest: stateDigest, rulesetHash: rulesetHash
        });
        latestSeq = seq;
        emit Checkpointed(
            seq, recordHeadHash, claimRoot, stateDigest, rulesetHash, uint8(signatures.length), configurationNonce
        );
    }

    /// Rotate the verifier policy only when the policy being replaced authorizes the exact new
    /// sorted set and threshold. Any account may relay the result; no account can impose it.
    function replaceVerifierSet(address[] calldata newVerifiers, uint8 newThreshold, bytes[] calldata signatures)
        external
    {
        _validateVerifierSet(newVerifiers, newThreshold);
        bytes32 digest = verifierSetDigest(newVerifiers, newThreshold);
        _verifyCurrentThreshold(digest, signatures);

        for (uint256 i = 0; i < _verifiers.length; ++i) {
            isVerifier[_verifiers[i]] = false;
        }
        delete _verifiers;
        _installVerifierSet(newVerifiers, newThreshold);
        ++configurationNonce;
        emit VerifierSetChanged(configurationNonce, currentVerifierSetHash, verifierCount, threshold);
    }

    function _validateVerifierSet(address[] memory proposedVerifiers, uint8 proposedThreshold) private pure {
        if (proposedVerifiers.length == 0 || proposedVerifiers.length > MAX_VERIFIERS) revert TooManyVerifiers();
        if (proposedThreshold == 0 || proposedThreshold > proposedVerifiers.length) revert InvalidThreshold();
        address prior;
        for (uint256 i = 0; i < proposedVerifiers.length; ++i) {
            address verifier = proposedVerifiers[i];
            if (verifier == address(0)) revert InvalidVerifier();
            if (verifier == prior) revert DuplicateVerifier();
            if (verifier < prior) revert VerifiersNotSorted();
            prior = verifier;
        }
    }

    function _installVerifierSet(address[] memory newVerifiers, uint8 newThreshold) private {
        for (uint256 i = 0; i < newVerifiers.length; ++i) {
            _verifiers.push(newVerifiers[i]);
            isVerifier[newVerifiers[i]] = true;
        }
        verifierCount = uint8(newVerifiers.length);
        threshold = newThreshold;
        currentVerifierSetHash = verifierSetHashOf(newVerifiers, newThreshold);
    }

    function _verifyCurrentThreshold(bytes32 digest, bytes[] calldata signatures) private view {
        if (signatures.length < threshold) revert InsufficientSignatures();
        if (signatures.length > verifierCount) revert TooManyVerifiers();
        address priorSigner;
        for (uint256 i = 0; i < signatures.length; ++i) {
            address signer = ECDSA.recover(digest, signatures[i]);
            if (!isVerifier[signer]) revert UnrecognizedVerifier();
            if (signer <= priorSigner) revert SignaturesNotSorted();
            priorSigner = signer;
        }
    }
}
