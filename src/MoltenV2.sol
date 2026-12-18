// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";

interface ISystemaIngotDomainV2 {
    function recordGenesisHash() external view returns (bytes32);
}

/// Fungible output of a provenance-preserving Systema ingot.
///
/// Supply has exactly one door: the irreversibly bound IngotV2 contract, during melt(). Internal
/// coin base units use 8 decimals; MOLT uses the ERC-20 convention of 18, so one base unit pours
/// 1e10 token atoms and one whole internal coin pours 1e18.
contract SystemaMoltenV2 is ERC20, Ownable {
    error AlreadyBound();
    error EmptyGenesisHash();
    error IngotOnly();
    error InvalidIngot();
    error RealmMismatch();
    error ZeroAddress();
    error ZeroYield();
    error AlreadyPoured();

    uint256 public constant BASE_TO_MOLT_SCALE = 1e10;
    bytes32 public immutable recordGenesisHash;
    address public ingot;

    mapping(uint256 => bool) public poured;
    mapping(uint256 => bytes32) public sourceIdOf;

    event IngotBound(address indexed ingot);
    event Poured(
        uint256 indexed ingotId,
        bytes32 indexed sourceId,
        address indexed to,
        uint128 yieldBase,
        uint256 amount,
        bytes32 manifestHash
    );

    constructor(bytes32 _recordGenesisHash) ERC20("Systema Molten", "MOLT") Ownable(msg.sender) {
        if (_recordGenesisHash == bytes32(0)) revert EmptyGenesisHash();
        recordGenesisHash = _recordGenesisHash;
    }

    /// One-shot realm-checked binding. The deployment script renounces this otherwise powerless
    /// owner immediately after binding, leaving no administrative mint or rebind path.
    function bindIngot(address newIngot) external onlyOwner {
        if (ingot != address(0)) revert AlreadyBound();
        if (newIngot == address(0)) revert ZeroAddress();
        if (newIngot.code.length == 0) revert InvalidIngot();
        if (ISystemaIngotDomainV2(newIngot).recordGenesisHash() != recordGenesisHash) revert RealmMismatch();
        ingot = newIngot;
        emit IngotBound(newIngot);
    }

    function pourOnMelt(uint256 ingotId, bytes32 sourceId, address to, uint128 yieldBase, bytes32 manifestHash)
        external
    {
        if (msg.sender != ingot || ingot == address(0)) revert IngotOnly();
        if (poured[ingotId]) revert AlreadyPoured();
        if (yieldBase == 0) revert ZeroYield();
        poured[ingotId] = true;
        sourceIdOf[ingotId] = sourceId;
        uint256 amount = uint256(yieldBase) * BASE_TO_MOLT_SCALE;
        _mint(to, amount);
        emit Poured(ingotId, sourceId, to, yieldBase, amount, manifestHash);
    }
}
