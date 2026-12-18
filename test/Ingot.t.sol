// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {SystemaIngot} from "../src/Ingot.sol";
import {SystemaMolten} from "../src/Molten.sol";
import {IERC721Receiver} from "@openzeppelin/contracts/token/ERC721/IERC721Receiver.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";

contract Receiver is IERC721Receiver {
    function onERC721Received(address, address, uint256, bytes calldata) external pure returns (bytes4) {
        return IERC721Receiver.onERC721Received.selector;
    }
}

contract Rejecter {} // no onERC721Received — safeMint/safeTransfer to this must revert

contract IngotTest is Test {
    SystemaIngot ingot;
    SystemaMolten molt;
    address keeper = address(this); // deployer is keeper
    address alice = makeAddr("alice");
    address bob = makeAddr("bob");
    bytes32 constant MANIFEST = keccak256("manifest-1");

    event Smelted(uint256 indexed tokenId, address indexed to, bytes32 manifestHash, uint96 coins);
    event Melted(uint256 indexed tokenId, address indexed by, bytes32 manifestHash, uint96 coins);

    function setUp() public {
        molt = new SystemaMolten();
        ingot = new SystemaIngot("https://staging.quartermachines.website/api/ingot/manifest/", molt);
        molt.bindIngot(address(ingot));
    }

    // ── smelt ────────────────────────────────────────────────────────────────

    function test_SmeltMintsWithProvenance() public {
        vm.expectEmit(true, true, false, true);
        emit Smelted(1, alice, MANIFEST, 7);
        ingot.smelt(1, alice, MANIFEST, 7);

        assertEq(ingot.ownerOf(1), alice);
        assertEq(ingot.balanceOf(alice), 1);
        assertEq(ingot.manifestHashOf(1), MANIFEST);
        assertEq(ingot.coinsOf(1), 7);
        assertEq(ingot.keeper(), keeper);
    }

    function test_SmeltOnlyKeeper() public {
        vm.prank(alice);
        vm.expectRevert(bytes("keeper or smelter only"));
        ingot.smelt(1, alice, MANIFEST, 7);
    }

    function test_SmeltRefusesDuplicateSerial() public {
        ingot.smelt(1, alice, MANIFEST, 7);
        vm.expectRevert(bytes("already smelted"));
        ingot.smelt(1, bob, keccak256("other"), 3);
    }

    function test_SmeltRefusesEmptyManifest() public {
        vm.expectRevert(bytes("empty manifest"));
        ingot.smelt(1, alice, bytes32(0), 7);
    }

    function test_SmeltToNonReceiverContractReverts() public {
        Rejecter r = new Rejecter();
        vm.expectRevert(); // ERC721InvalidReceiver
        ingot.smelt(1, address(r), MANIFEST, 7);
    }

    function test_SmeltToReceiverContractWorks() public {
        Receiver r = new Receiver();
        ingot.smelt(1, address(r), MANIFEST, 7);
        assertEq(ingot.ownerOf(1), address(r));
    }

    // ── transfer: the thing the hand-rolled version couldn't do ──────────────

    function test_ApprovedOperatorCanTransfer() public {
        ingot.smelt(1, alice, MANIFEST, 7);
        vm.prank(alice);
        ingot.approve(bob, 1);
        vm.prank(bob);
        ingot.transferFrom(alice, bob, 1);
        assertEq(ingot.ownerOf(1), bob);
    }

    function test_SetApprovalForAllWorks() public {
        ingot.smelt(1, alice, MANIFEST, 7);
        vm.prank(alice);
        ingot.setApprovalForAll(bob, true);
        vm.prank(bob);
        ingot.safeTransferFrom(alice, bob, 1);
        assertEq(ingot.ownerOf(1), bob);
    }

    function test_StrangerCannotTransfer() public {
        ingot.smelt(1, alice, MANIFEST, 7);
        vm.prank(bob);
        vm.expectRevert(); // ERC721InsufficientApproval
        ingot.transferFrom(alice, bob, 1);
    }

    // ── melt ─────────────────────────────────────────────────────────────────

    function test_MeltBurnsPoursAndEmitsStory() public {
        ingot.smelt(1, alice, MANIFEST, 7);
        vm.prank(alice);
        vm.expectEmit(true, true, false, true);
        emit Melted(1, alice, MANIFEST, 7);
        ingot.melt(1);
        vm.expectRevert(); // ERC721NonexistentToken
        ingot.ownerOf(1);
        assertEq(ingot.balanceOf(alice), 0);
        assertEq(molt.balanceOf(alice), 7e18); // the pour happened in the same tx
    }

    function test_MeltIsOwnersActNotOperators() public {
        ingot.smelt(1, alice, MANIFEST, 7);
        vm.prank(alice);
        ingot.setApprovalForAll(bob, true);
        vm.prank(bob);
        vm.expectRevert(bytes("not owner"));
        ingot.melt(1);
    }

    function test_MeltedIngotKeepsItsStory() public {
        ingot.smelt(1, alice, MANIFEST, 7);
        vm.prank(alice);
        ingot.melt(1);
        assertEq(ingot.manifestHashOf(1), MANIFEST);
        assertEq(ingot.coinsOf(1), 7);
        assertEq(ingot.tokenURI(1), "https://staging.quartermachines.website/api/ingot/manifest/1");
    }

    function test_MeltedSerialCanNeverResmelt() public {
        ingot.smelt(1, alice, MANIFEST, 7);
        vm.prank(alice);
        ingot.melt(1);
        vm.expectRevert(bytes("already smelted"));
        ingot.smelt(1, bob, keccak256("second life"), 9);
    }

    // ── tokenURI / baseURI ───────────────────────────────────────────────────

    function test_TokenURIUnknownSerialReverts() public {
        vm.expectRevert(bytes("no such ingot"));
        ingot.tokenURI(42);
    }

    function test_SetBaseURIKeeperOnly() public {
        ingot.smelt(1, alice, MANIFEST, 7);
        ingot.setBaseURI("https://systema.quartermachines.website/api/ingot/manifest/");
        assertEq(ingot.tokenURI(1), "https://systema.quartermachines.website/api/ingot/manifest/1");
        vm.prank(alice);
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, alice));
        ingot.setBaseURI("https://evil.example/");
    }

    // ── keepership ───────────────────────────────────────────────────────────

    function test_MeltPoursToMelterNotOriginalOwner() public {
        // provenance follows custody: whoever owns the ingot at melt gets the MOLT
        ingot.smelt(1, alice, MANIFEST, 7);
        vm.prank(alice);
        ingot.transferFrom(alice, bob, 1);
        vm.prank(bob);
        ingot.melt(1);
        assertEq(molt.balanceOf(bob), 7e18);
        assertEq(molt.balanceOf(alice), 0);
    }

    function test_KeepershipIsTransferable() public {
        ingot.transferOwnership(bob);
        assertEq(ingot.keeper(), bob);
        vm.expectRevert(bytes("keeper or smelter only"));
        ingot.smelt(1, alice, MANIFEST, 7);
        vm.prank(bob);
        ingot.smelt(1, alice, MANIFEST, 7);
        assertEq(ingot.ownerOf(1), alice);
    }

    // ── custody split: hot smelter, cold keeper ──────────────────────────────

    function test_SmelterCanSmeltOnly() public {
        address hot = makeAddr("hot");
        ingot.setSmelter(hot);
        vm.prank(hot);
        ingot.smelt(1, alice, MANIFEST, 7);
        assertEq(ingot.ownerOf(1), alice);
        // the hot key holds no admin power
        vm.prank(hot);
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, hot));
        ingot.setBaseURI("https://evil.example/");
        vm.prank(hot);
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, hot));
        ingot.setSmelter(hot);
        vm.prank(hot);
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, hot));
        ingot.transferOwnership(hot);
    }

    function test_SmelterRevocable() public {
        address hot = makeAddr("hot");
        ingot.setSmelter(hot);
        ingot.setSmelter(address(0)); // rotation: the hot path closes
        vm.prank(hot);
        vm.expectRevert(bytes("keeper or smelter only"));
        ingot.smelt(1, alice, MANIFEST, 7);
        ingot.smelt(1, alice, MANIFEST, 7); // the keeper can always smelt
        assertEq(ingot.ownerOf(1), alice);
    }

    function test_StrangerStillCannotSmelt() public {
        ingot.setSmelter(makeAddr("hot"));
        vm.prank(bob);
        vm.expectRevert(bytes("keeper or smelter only"));
        ingot.smelt(1, bob, MANIFEST, 7);
    }

    // ── ERC-165: what makes wallets and marketplaces recognize it ────────────

    function test_SupportsInterfaces() public view {
        assertTrue(ingot.supportsInterface(0x80ac58cd)); // ERC-721
        assertTrue(ingot.supportsInterface(0x5b5e139f)); // ERC-721 Metadata
        assertTrue(ingot.supportsInterface(0x01ffc9a7)); // ERC-165
    }
}
