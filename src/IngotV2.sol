// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {ERC721} from "@openzeppelin/contracts/token/ERC721/ERC721.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {Ownable2Step} from "@openzeppelin/contracts/access/Ownable2Step.sol";
import {Strings} from "@openzeppelin/contracts/utils/Strings.sol";
import {SystemaCheckpointV2} from "./CheckpointV2.sol";
import {SystemaMoltenV2} from "./MoltenV2.sol";

/// A provenance-preserving export from one domain-separated Systema record.
///
/// Each token commits on chain to the exact SMELT event, retained ruleset, canonical manifest,
/// amount conservation, bedrock reconstruction, and a public state pin at or after the event.
/// The manifest remains the complete lot-level proof; these fields make its critical boundary
/// independently queryable and prevent a serial or event from being minted twice in this realm.
contract SystemaIngotV2 is ERC721, Ownable2Step {
    error AlreadySmelted();
    error AmountsDoNotConserve();
    error EmptyBaseURI();
    error EmptyBedrockManifestHash();
    error EmptyEventHash();
    error EmptyManifestHash();
    error EmptyRulesetHash();
    error EventAlreadyUsed();
    error KeepershipCannotBeRenounced();
    error NoSuchIngot();
    error NotTokenOwner();
    error PinDoesNotCoverEvent();
    error PinNotFound();
    error RealmMismatch();
    error SequenceAlreadyUsed();
    error SmelterOnly();
    error ZeroAmount();
    error ZeroEventSequence();
    error ZeroSerial();
    error ZeroAddress();

    string public constant MANIFEST_SCHEMA = "systema.ingot-manifest.v2";

    struct Provenance {
        uint64 eventSeq;
        uint64 pinSeq;
        uint128 consumedBase;
        uint128 yieldBase;
        uint128 drossBase;
        bytes32 eventHash;
        bytes32 manifestHash;
        bytes32 rulesetHash;
        bytes32 pinDigest;
        bytes32 sourceId;
    }

    string public baseURI;
    bytes32 public immutable recordGenesisHash;
    bytes32 public immutable bedrockManifestHash;
    bytes32 public immutable manifestSchemaHash;
    SystemaCheckpointV2 public immutable checkpointContract;
    SystemaMoltenV2 public immutable molt;
    address public smelter;

    mapping(uint256 => Provenance) private _provenanceOf;
    mapping(uint64 => bool) public sourceSequenceUsed;
    mapping(bytes32 => bool) public sourceEventUsed;

    event SmelterChanged(address indexed priorSmelter, address indexed newSmelter);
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
        SystemaCheckpointV2 _checkpointContract,
        SystemaMoltenV2 _molt
    ) ERC721("Systema Constructum Ingot", "INGOT") Ownable(msg.sender) {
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

    function keeper() external view returns (address) {
        return owner();
    }

    function setSmelter(address newSmelter) external onlyOwner {
        address prior = smelter;
        smelter = newSmelter;
        emit SmelterChanged(prior, newSmelter);
    }

    function sourceIdFor(uint64 eventSeq, bytes32 eventHash) public view returns (bytes32) {
        return sha256(abi.encode("systema.ingot-source.v2", recordGenesisHash, eventSeq, eventHash));
    }

    function smelt(
        uint256 tokenId,
        address to,
        uint64 eventSeq,
        bytes32 eventHash,
        bytes32 manifestHash,
        bytes32 rulesetHash,
        uint128 consumedBase,
        uint128 yieldBase,
        uint128 drossBase,
        uint64 pinSeq
    ) external {
        if (smelter == address(0) || msg.sender != smelter) revert SmelterOnly();
        if (tokenId == 0) revert ZeroSerial();
        if (eventSeq == 0) revert ZeroEventSequence();
        if (eventHash == bytes32(0)) revert EmptyEventHash();
        if (manifestHash == bytes32(0)) revert EmptyManifestHash();
        if (rulesetHash == bytes32(0)) revert EmptyRulesetHash();
        if (consumedBase == 0 || yieldBase == 0 || drossBase == 0) revert ZeroAmount();
        if (uint256(yieldBase) + uint256(drossBase) != uint256(consumedBase)) revert AmountsDoNotConserve();
        if (pinSeq < eventSeq) revert PinDoesNotCoverEvent();
        bytes32 pinDigest = checkpointContract.stateDigestAt(pinSeq);
        if (pinDigest == bytes32(0)) revert PinNotFound();
        if (_provenanceOf[tokenId].manifestHash != bytes32(0)) revert AlreadySmelted();
        if (sourceSequenceUsed[eventSeq]) revert SequenceAlreadyUsed();
        if (sourceEventUsed[eventHash]) revert EventAlreadyUsed();

        bytes32 sourceId = sourceIdFor(eventSeq, eventHash);
        sourceSequenceUsed[eventSeq] = true;
        sourceEventUsed[eventHash] = true;
        _provenanceOf[tokenId] = Provenance({
            eventSeq: eventSeq,
            pinSeq: pinSeq,
            consumedBase: consumedBase,
            yieldBase: yieldBase,
            drossBase: drossBase,
            eventHash: eventHash,
            manifestHash: manifestHash,
            rulesetHash: rulesetHash,
            pinDigest: pinDigest,
            sourceId: sourceId
        });
        _safeMint(to, tokenId);
        emit Smelted(
            tokenId,
            sourceId,
            to,
            eventSeq,
            eventHash,
            manifestHash,
            rulesetHash,
            consumedBase,
            yieldBase,
            drossBase,
            pinSeq,
            pinDigest
        );
    }

    /// Only the present token owner can deliberately shed the NFT's nonfungible custody story.
    /// The burn and fungible pour are one transaction; failure in either reverts both.
    function melt(uint256 tokenId) external {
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

    /// Metadata routing is intentionally permanent. The SHA-256 manifest commitment is the
    /// authority if the host disappears; changing a URL must never change an existing token.
    function tokenURI(uint256 tokenId) public view override returns (string memory) {
        if (_provenanceOf[tokenId].manifestHash == bytes32(0)) revert NoSuchIngot();
        return string.concat(baseURI, Strings.toString(tokenId));
    }

    function renounceOwnership() public pure override {
        revert KeepershipCannotBeRenounced();
    }
}
