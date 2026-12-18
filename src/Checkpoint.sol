// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";

/// Systema Checkpoint — the internal chain pins its history to a public one.
///
/// The systema-chain is single-writer and tamper-EVIDENT, not trustless: /verify
/// lets anyone replay it, but the operator holds the pen. Each checkpoint posted
/// here makes a conflicting past detectable to anyone who retained or reads that
/// checkpoint: once head hash H at height N is finalized, a later rewrite of
/// blocks ≤ N cannot reproduce H. The operator can still publish another record,
/// withhold data, or checkpoint a head it authored; the public commitment exposes
/// disagreement rather than creating independent consensus.
///
/// The keeper posts; heights must advance monotonically; history is never
/// overwritten. Anyone can read headAt(height) and compare it against a replay
/// of the public chain data.
contract SystemaCheckpoint is Ownable {
    mapping(uint256 => bytes32) public headAt; // internal chain height → head block hash
    uint256 public latestHeight;

    /// Custody split: the keeper (owner) is cold; the poster is the hot key the daily
    /// cron holds. A poster can only append monotonic checkpoints — the worst a leaked
    /// poster does is pin a wrong head, which the keeper rotates away and the next honest
    /// checkpoint outruns. Keeper-set, keeper-revocable.
    address public poster;

    event Checkpointed(uint256 indexed height, bytes32 headHash);
    event PosterChanged(address indexed poster);

    constructor() Ownable(msg.sender) {}

    /// The domain name for the owner: the keeper attests what the chain's head was.
    function keeper() public view returns (address) {
        return owner();
    }

    function setPoster(address p) external onlyOwner {
        poster = p; // address(0) closes the hot path; the keeper can always post
        emit PosterChanged(p);
    }

    function checkpoint(uint256 height, bytes32 headHash) external {
        require(msg.sender == owner() || (poster != address(0) && msg.sender == poster), "keeper or poster only");
        require(headHash != 0, "empty head");
        require(height > latestHeight, "height must advance");
        headAt[height] = headHash;
        latestHeight = height;
        emit Checkpointed(height, headHash);
    }

    function latest() external view returns (uint256 height, bytes32 headHash) {
        return (latestHeight, headAt[latestHeight]);
    }
}
