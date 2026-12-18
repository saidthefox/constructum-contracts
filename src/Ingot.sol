// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {ERC721} from "@openzeppelin/contracts/token/ERC721/ERC721.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {Strings} from "@openzeppelin/contracts/utils/Strings.sol";
import {SystemaMolten} from "./Molten.sol";

/// Systema Constructum — Ingot (phase B, deploy to World Chain mainnet).
///
/// A discrete cast of internal coins whose provenance travels with it: tokenId = the
/// ingot serial, manifestHash = sha256 of the manifest anchored on the internal chain
/// (house-signed ATTESTATION ingot-smelt:<id>), tokenURI points at the public explorer.
/// Minting is keeper-signed (the internal chain is the source of truth for what was
/// cast); the ERC-721 transfer log IS the custody history. melt() burns the token,
/// emits Melted — the explicit, recorded act of shedding provenance — and in the SAME
/// transaction pours coins × 1e18 MOLT to the melter via the bound SystemaMolten.
/// No keeper sits between melt and pour: that narrow owner action is atomic and non-custodial.
/// This does not make the custodial internal sequencer or the bridge as a whole trustless.
///
/// Built on OpenZeppelin ERC721 + Ownable: full approval semantics, safe-transfer
/// receiver checks, ERC-165 — so wallets and marketplaces treat it as a real 721.
/// The keeper is the contract owner; keepership itself is transferable (to a hardware
/// wallet or multisig) via Ownable.transferOwnership.
///
/// Invariants carried over from the first cut, on purpose:
///  - a serial can be smelted exactly once, EVER — melting does not free it;
///  - a melted ingot keeps its story: manifestHash, coins, and tokenURI answer forever.
contract SystemaIngot is ERC721, Ownable {
    string public baseURI; // e.g. https://systema.quartermachines.website/api/ingot/manifest/
    SystemaMolten public immutable molt; // pours on melt, atomically

    /// Custody split: the keeper (owner) is COLD — keystore or hardware wallet, touched
    /// only for admin acts (roles, baseURI, keepership). The smelter is the HOT
    /// operational key automation may hold: it can mint what the internal chain cast and
    /// nothing else — no baseURI, no roles, no keepership. Keeper-set, keeper-revocable;
    /// a leaked smelter is a rotation, not a catastrophe.
    address public smelter;

    mapping(uint256 => bytes32) public manifestHashOf;
    mapping(uint256 => uint96) public coinsOf;

    event Smelted(uint256 indexed tokenId, address indexed to, bytes32 manifestHash, uint96 coins);
    event Melted(uint256 indexed tokenId, address indexed by, bytes32 manifestHash, uint96 coins);
    event SmelterChanged(address indexed smelter);

    constructor(string memory _baseURI, SystemaMolten _molt)
        ERC721("Systema Constructum Ingot", "INGOT")
        Ownable(msg.sender)
    {
        baseURI = _baseURI;
        molt = _molt;
    }

    /// The domain name for the owner: the keeper signs what the internal chain cast.
    function keeper() public view returns (address) {
        return owner();
    }

    function setSmelter(address s) external onlyOwner {
        smelter = s; // address(0) closes the hot path; the keeper can always smelt
        emit SmelterChanged(s);
    }

    function smelt(uint256 tokenId, address to, bytes32 manifestHash, uint96 coins) external {
        require(msg.sender == owner() || (smelter != address(0) && msg.sender == smelter), "keeper or smelter only");
        require(manifestHash != 0, "empty manifest");
        // manifestHashOf survives melt, so this also refuses re-smelting a melted serial.
        require(manifestHashOf[tokenId] == 0, "already smelted");
        manifestHashOf[tokenId] = manifestHash;
        coinsOf[tokenId] = coins;
        _safeMint(to, tokenId);
        emit Smelted(tokenId, to, manifestHash, coins);
    }

    /// Shedding provenance is the owner's own act — an approved operator may sell an
    /// ingot on the owner's behalf, but never melt it. The melt burns the 721 and
    /// pours the MOLT in one transaction: either both happen or neither does.
    function melt(uint256 tokenId) external {
        require(ownerOf(tokenId) == msg.sender, "not owner");
        uint96 coins = coinsOf[tokenId];
        emit Melted(tokenId, msg.sender, manifestHashOf[tokenId], coins);
        _burn(tokenId);
        molt.pourOnMelt(tokenId, msg.sender, coins);
        // manifestHashOf and coinsOf are retained forever — melted ingots keep their story
    }

    /// Answers for melted ingots too (their manifest outlives their custody), which is
    /// why this keys on manifestHashOf rather than current ownership.
    function tokenURI(uint256 tokenId) public view override returns (string memory) {
        require(manifestHashOf[tokenId] != 0, "no such ingot");
        return string.concat(baseURI, Strings.toString(tokenId));
    }

    function setBaseURI(string calldata b) external onlyOwner {
        baseURI = b;
    }
}
