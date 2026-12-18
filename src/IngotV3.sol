// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {ERC721} from "@openzeppelin/contracts/token/ERC721/ERC721.sol";
import {MerkleProof} from "@openzeppelin/contracts/utils/cryptography/MerkleProof.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import {Strings} from "@openzeppelin/contracts/utils/Strings.sol";
import {SystemaCheckpointV3} from "./CheckpointV3.sol";
import {SystemaMoltenV3} from "./MoltenV3.sol";

/// A permissionless, proof-gated export of a finalized Systema SMELT.
///
/// No key can mint. A caller supplies typed claim data and a Merkle proof into a threshold-approved
/// claim root. The SMELT sequence is the token ID, so neither a relayer nor a database projection
/// chooses the asset's identity. Once a claim is checkpointed it remains claimable even if every
/// Systema-operated relayer disappears.
contract SystemaIngotV3 is ERC721, ReentrancyGuard {
    error AlreadyForged();
    error AmountsDoNotConserve();
    error EmptyBaseURI();
    error EmptyBedrockManifestHash();
    error EmptyEventHash();
    error EmptyManifestHash();
    error EmptyRulesetHash();
    error EventAlreadyUsed();
    error InvalidClaimProof();
    error NoSuchIngot();
    error NotTokenOwner();
    error PinDoesNotCoverEvent();
    error PinNotFound();
    error RealmMismatch();
    error ZeroAddress();
    error ZeroAmount();
    error ZeroEventSequence();

    string public constant MANIFEST_SCHEMA = "systema.ingot-manifest.v2";
    bytes32 public constant CLAIM_TYPEHASH = keccak256(
        "SystemaSmeltClaimV3(bytes32 recordGenesisHash,bytes32 claimHash,uint256 chainId,address ingotContract,bytes32 bedrockManifestHash,bytes32 manifestSchemaHash)"
    );
    bytes32 public constant CLAIM_CONTENT_TYPEHASH = keccak256(
        "SystemaSmeltContentV3(uint64 eventSeq,bytes32 eventHash,address to,bytes32 manifestHash,bytes32 rulesetHash,uint128 consumedBase,uint128 yieldBase,uint128 drossBase)"
    );

    struct SmeltClaim {
        uint64 eventSeq;
        bytes32 eventHash;
        address to;
        bytes32 manifestHash;
        bytes32 rulesetHash;
        uint128 consumedBase;
        uint128 yieldBase;
        uint128 drossBase;
    }

    struct Provenance {
        uint64 eventSeq;
        uint64 pinSeq;
        uint128 consumedBase;
        uint128 yieldBase;
        uint128 drossBase;
        bytes32 eventHash;
        bytes32 manifestHash;
        bytes32 rulesetHash;
        bytes32 claimRoot;
        bytes32 sourceId;
    }

    string public baseURI;
    bytes32 public immutable recordGenesisHash;
    bytes32 public immutable bedrockManifestHash;
    bytes32 public immutable manifestSchemaHash;
    SystemaCheckpointV3 public immutable checkpointContract;
    SystemaMoltenV3 public immutable molt;

    mapping(uint256 => Provenance) private _provenanceOf;
    mapping(bytes32 => bool) public sourceEventUsed;

    // Kept ABI-compatible with V2 so finalized receipts cross the existing fixed decoder. In V3,
    // pinDigest is the threshold-approved claim root rather than a bare state digest.
    event Smelted(
        uint256 indexed tokenId,
        bytes32 indexed sourceId,
        address indexed to,
        uint64 eventSeq,
        bytes32 eventHash,
        bytes32 manifestHash,
        bytes32 rulesetHash,
        uint128 consumedBase,
        uint128 yieldBase,
        uint128 drossBase,
        uint64 pinSeq,
        bytes32 pinDigest
    );
    event Melted(
        uint256 indexed tokenId, bytes32 indexed sourceId, address indexed by, uint128 yieldBase, bytes32 manifestHash
    );

    constructor(
        string memory permanentBaseURI,
        bytes32 _bedrockManifestHash,
        SystemaCheckpointV3 _checkpointContract,
        SystemaMoltenV3 _molt
    ) ERC721("Systema Constructum Ingot", "INGOT") {
        if (bytes(permanentBaseURI).length == 0) revert EmptyBaseURI();
        if (_bedrockManifestHash == bytes32(0)) revert EmptyBedrockManifestHash();
        if (address(_checkpointContract) == address(0) || address(_molt) == address(0)) revert ZeroAddress();
        baseURI = permanentBaseURI;
        bedrockManifestHash = _bedrockManifestHash;
        checkpointContract = _checkpointContract;
        recordGenesisHash = _checkpointContract.recordGenesisHash();
        if (_molt.recordGenesisHash() != recordGenesisHash) revert RealmMismatch();
        molt = _molt;
        manifestSchemaHash = sha256(bytes(MANIFEST_SCHEMA));
    }

    function tokenIdFor(uint64 eventSeq) public pure returns (uint256) {
        return uint256(eventSeq);
    }

    function sourceIdFor(uint64 eventSeq, bytes32 eventHash) public view returns (bytes32) {
        return keccak256(abi.encode("systema.ingot-source.v3", recordGenesisHash, eventSeq, eventHash));
    }

    /// StandardMerkleTree-compatible double-hashed leaf. Domain fields make a valid claim useless
    /// on another realm, chain, deployment, bedrock reconstruction, or manifest schema.
    function claimLeaf(SmeltClaim calldata claim) public view returns (bytes32) {
        bytes32 claimHash = keccak256(
            abi.encode(
                CLAIM_CONTENT_TYPEHASH,
                claim.eventSeq,
                claim.eventHash,
                claim.to,
                claim.manifestHash,
                claim.rulesetHash,
                claim.consumedBase,
                claim.yieldBase,
                claim.drossBase
            )
        );
        bytes32 inner = keccak256(
            abi.encode(
                CLAIM_TYPEHASH,
                recordGenesisHash,
                claimHash,
                block.chainid,
                address(this),
                bedrockManifestHash,
                manifestSchemaHash
            )
        );
        return keccak256(bytes.concat(inner));
    }

    /// Anyone may relay a finalized claim; proof, not caller identity, is the authority.
    function forge(SmeltClaim calldata claim, uint64 pinSeq, bytes32[] calldata proof) external nonReentrant {
        if (claim.eventSeq == 0) revert ZeroEventSequence();
        if (claim.eventHash == bytes32(0)) revert EmptyEventHash();
        if (claim.to == address(0)) revert ZeroAddress();
        if (claim.manifestHash == bytes32(0)) revert EmptyManifestHash();
        if (claim.rulesetHash == bytes32(0)) revert EmptyRulesetHash();
        if (claim.consumedBase == 0 || claim.yieldBase == 0 || claim.drossBase == 0) revert ZeroAmount();
        if (uint256(claim.yieldBase) + uint256(claim.drossBase) != uint256(claim.consumedBase)) {
            revert AmountsDoNotConserve();
        }
        if (pinSeq < claim.eventSeq) revert PinDoesNotCoverEvent();
        bytes32 root = checkpointContract.claimRootAt(pinSeq);
        if (root == bytes32(0)) revert PinNotFound();
        if (!MerkleProof.verifyCalldata(proof, root, claimLeaf(claim))) revert InvalidClaimProof();

        uint256 tokenId = tokenIdFor(claim.eventSeq);
        if (_provenanceOf[tokenId].manifestHash != bytes32(0)) revert AlreadyForged();
        if (sourceEventUsed[claim.eventHash]) revert EventAlreadyUsed();

        bytes32 sourceId = sourceIdFor(claim.eventSeq, claim.eventHash);
        sourceEventUsed[claim.eventHash] = true;
        Provenance storage provenance = _provenanceOf[tokenId];
        provenance.eventSeq = claim.eventSeq;
        provenance.pinSeq = pinSeq;
        provenance.consumedBase = claim.consumedBase;
        provenance.yieldBase = claim.yieldBase;
        provenance.drossBase = claim.drossBase;
        provenance.eventHash = claim.eventHash;
        provenance.manifestHash = claim.manifestHash;
        provenance.rulesetHash = claim.rulesetHash;
        provenance.claimRoot = root;
        provenance.sourceId = sourceId;
        _safeMint(claim.to, tokenId);
        _emitSmelted(tokenId, claim.to, provenance);
    }

    function _emitSmelted(uint256 tokenId, address to, Provenance storage provenance) private {
        emit Smelted(
            tokenId,
            provenance.sourceId,
            to,
            provenance.eventSeq,
            provenance.eventHash,
            provenance.manifestHash,
            provenance.rulesetHash,
            provenance.consumedBase,
            provenance.yieldBase,
            provenance.drossBase,
            provenance.pinSeq,
            provenance.claimRoot
        );
    }

    /*
        The field-by-field write above is intentional: keeping the calldata claim live while
        constructing and emitting the twelve-field receipt exceeds the non-via-IR stack boundary.
        The deployed project does not otherwise require via-IR, so the contract stays compatible
        with the existing reproducible compiler profile.
    */

    function melt(uint256 tokenId) external nonReentrant {
        if (ownerOf(tokenId) != msg.sender) revert NotTokenOwner();
        Provenance storage provenance = _provenanceOf[tokenId];
        _burn(tokenId);
        molt.pourOnMelt(tokenId, provenance.sourceId, msg.sender, provenance.yieldBase, provenance.manifestHash);
        emit Melted(tokenId, provenance.sourceId, msg.sender, provenance.yieldBase, provenance.manifestHash);
    }

    function provenanceOf(uint256 tokenId) external view returns (Provenance memory) {
        Provenance memory provenance = _provenanceOf[tokenId];
        if (provenance.manifestHash == bytes32(0)) revert NoSuchIngot();
        return provenance;
    }

    function tokenURI(uint256 tokenId) public view override returns (string memory) {
        if (_provenanceOf[tokenId].manifestHash == bytes32(0)) revert NoSuchIngot();
        return string.concat(baseURI, Strings.toString(tokenId));
    }
}
