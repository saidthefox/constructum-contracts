// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";

/// Systema Molten (MOLT) — what an ingot becomes when melted: fungible, tradeable, and
/// forgetful. 1 MOLT (18 decimals) per coin the ingot held.
///
/// Minting is ATOMIC with melting: the only address that can pour is the bound
/// SystemaIngot contract, from inside melt(), in the same transaction. The keeper
/// cannot mint MOLT at all — total supply can only grow by ingots actually melting,
/// so a MOLT holder trusts the contracts, not the homelab. The pour is recorded with
/// the ingot it came from — the last provenance a molten coin ever has — and each
/// ingot pours exactly once (redundant with the 721 burn, kept as a local invariant).
///
/// The keeper's only powers here: bind the ingot contract once, and transfer
/// keepership. Built on OpenZeppelin ERC20 + Ownable.
contract SystemaMolten is ERC20, Ownable {
    address public ingot; // bound once; the only address that may pour
    mapping(uint256 => bool) public poured; // ingot tokenId → already poured

    event Poured(uint256 indexed ingotId, address indexed to, uint96 coins, uint256 amount);

    constructor() ERC20("Systema Molten", "MOLT") Ownable(msg.sender) {}

    /// The domain name for the owner: the keeper wires the pair, nothing more.
    function keeper() public view returns (address) {
        return owner();
    }

    /// One-shot: bind the SystemaIngot contract whose melt() pours here. Irreversible
    /// on purpose — a rebindable ingot would let a future keeper mint through a
    /// contract of their choosing, and the whole point is that they can't.
    function bindIngot(address _ingot) external onlyOwner {
        require(ingot == address(0), "already bound");
        require(_ingot != address(0), "zero ingot");
        ingot = _ingot;
    }

    /// Called only by the bound ingot contract, from inside melt().
    function pourOnMelt(uint256 ingotId, address to, uint96 coins) external {
        require(msg.sender == ingot, "ingot only");
        require(!poured[ingotId], "already poured");
        poured[ingotId] = true;
        uint256 amount = uint256(coins) * 1e18;
        _mint(to, amount);
        emit Poured(ingotId, to, coins, amount);
    }
}
