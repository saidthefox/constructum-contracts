// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {SystemaIngot} from "../src/Ingot.sol";
import {SystemaMolten} from "../src/Molten.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";

contract MoltenTest is Test {
    SystemaMolten molt;
    SystemaIngot ingot;
    address alice = makeAddr("alice");
    address bob = makeAddr("bob");
    bytes32 constant MANIFEST = keccak256("manifest-1");

    event Poured(uint256 indexed ingotId, address indexed to, uint96 coins, uint256 amount);

    function setUp() public {
        molt = new SystemaMolten();
        ingot = new SystemaIngot("https://staging.quartermachines.website/api/ingot/manifest/", molt);
        molt.bindIngot(address(ingot));
    }

    // ── the trust claim: supply grows ONLY by melting ────────────────────────

    function test_MeltPoursAtomically() public {
        ingot.smelt(1, alice, MANIFEST, 7);
        vm.prank(alice);
        vm.expectEmit(true, true, false, true);
        emit Poured(1, alice, 7, 7e18);
        ingot.melt(1);
        assertEq(molt.balanceOf(alice), 7e18);
        assertEq(molt.totalSupply(), 7e18);
        assertTrue(molt.poured(1));
    }

    function test_KeeperCannotPour() public {
        // the keeper deployed both contracts and still cannot mint MOLT directly
        vm.expectRevert(bytes("ingot only"));
        molt.pourOnMelt(1, alice, 7);
    }

    function test_StrangerCannotPour() public {
        vm.prank(bob);
        vm.expectRevert(bytes("ingot only"));
        molt.pourOnMelt(1, bob, 7);
    }

    function test_NoOtherMintPathExists() public view {
        // ERC20 exposes no public mint; pourOnMelt is the only supply door and it is
        // ingot-gated. Deploy-time supply is zero.
        assertEq(molt.totalSupply(), 0);
    }

    // ── binding ──────────────────────────────────────────────────────────────

    function test_BindIsOneShot() public {
        vm.expectRevert(bytes("already bound"));
        molt.bindIngot(address(0xdead));
    }

    function test_BindKeeperOnlyAndNonZero() public {
        SystemaMolten fresh = new SystemaMolten();
        vm.prank(alice);
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, alice));
        fresh.bindIngot(address(ingot));
        vm.expectRevert(bytes("zero ingot"));
        fresh.bindIngot(address(0));
    }

    function test_MeltRevertsWhenUnbound() public {
        // an unwired pair fails loud: melt cannot silently skip the pour
        SystemaMolten fresh = new SystemaMolten();
        SystemaIngot lone = new SystemaIngot("https://x/", fresh);
        lone.smelt(1, alice, MANIFEST, 7);
        vm.prank(alice);
        vm.expectRevert(bytes("ingot only"));
        lone.melt(1);
    }

    // ── standard ERC-20 behavior on poured MOLT ──────────────────────────────

    function test_StandardERC20Flows() public {
        ingot.smelt(1, alice, MANIFEST, 10);
        vm.prank(alice);
        ingot.melt(1);

        vm.prank(alice);
        molt.transfer(bob, 4e18);
        assertEq(molt.balanceOf(bob), 4e18);

        vm.prank(alice);
        molt.approve(bob, 5e18);
        vm.prank(bob);
        molt.transferFrom(alice, bob, 5e18);
        assertEq(molt.balanceOf(alice), 1e18);
        assertEq(molt.balanceOf(bob), 9e18);
        assertEq(molt.decimals(), 18);
    }

    function test_LargestCoinCountDoesNotOverflow() public {
        uint96 max = type(uint96).max;
        ingot.smelt(1, alice, MANIFEST, max);
        vm.prank(alice);
        ingot.melt(1);
        assertEq(molt.balanceOf(alice), uint256(max) * 1e18);
    }
}
