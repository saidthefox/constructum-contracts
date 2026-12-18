// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {Ownable2Step} from "@openzeppelin/contracts/access/Ownable2Step.sol";

/// Public commitments to one specific Systema event record.
///
/// Unlike the legacy checkpoint contract, this contract is domain-separated by the record's
/// immutable genesis hash and addresses pins directly by event sequence. A token contract can
/// therefore require a pin at or after a SMELT event without relying on the legacy height offset.
contract SystemaCheckpointV2 is Ownable2Step {
    error EmptyGenesisHash();
    error EmptyStateDigest();
    error PosterOnly();
    error SequenceMustAdvance();
    error KeepershipCannotBeRenounced();

    bytes32 public immutable recordGenesisHash;
    address public poster;
    uint64 public latestSeq;
    mapping(uint64 => bytes32) public stateDigestAt;

    event Checkpointed(uint64 indexed seq, bytes32 stateDigest);
    event PosterChanged(address indexed priorPoster, address indexed newPoster);

    constructor(bytes32 _recordGenesisHash) Ownable(msg.sender) {
        if (_recordGenesisHash == bytes32(0)) revert EmptyGenesisHash();
        recordGenesisHash = _recordGenesisHash;
    }

    function keeper() external view returns (address) {
        return owner();
    }

    function setPoster(address newPoster) external onlyOwner {
        address prior = poster;
        poster = newPoster;
        emit PosterChanged(prior, newPoster);
    }

    /// Only the explicitly named hot poster can append. The cold keeper has no implicit posting
    /// bypass; setting poster=0 closes the path in a way an explorer can verify directly.
    function checkpoint(uint64 seq, bytes32 stateDigest) external {
        if (poster == address(0) || msg.sender != poster) revert PosterOnly();
        if (stateDigest == bytes32(0)) revert EmptyStateDigest();
        if (seq <= latestSeq) revert SequenceMustAdvance();
        stateDigestAt[seq] = stateDigest;
        latestSeq = seq;
        emit Checkpointed(seq, stateDigest);
    }

    function latest() external view returns (uint64 seq, bytes32 stateDigest) {
        seq = latestSeq;
        stateDigest = stateDigestAt[seq];
    }

    /// Losing the only role-rotation key would strand a leaked poster forever.
    function renounceOwnership() public pure override {
        revert KeepershipCannotBeRenounced();
    }
}
