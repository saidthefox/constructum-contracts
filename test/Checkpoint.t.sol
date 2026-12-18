// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {SystemaCheckpoint} from "../src/Checkpoint.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";

contract CheckpointTest is Test {
    SystemaCheckpoint ckpt;
    address alice = makeAddr("alice");

    event Checkpointed(uint256 indexed height, bytes32 headHash);

    function setUp() public {
        ckpt = new SystemaCheckpoint();
    }

    function test_CheckpointRecordsAndAdvances() public {
        bytes32 h1 = keccak256("head-9527");
        vm.expectEmit(true, false, false, true);
        emit Checkpointed(9527, h1);
        ckpt.checkpoint(9527, h1);
        assertEq(ckpt.headAt(9527), h1);
        (uint256 height, bytes32 hash) = ckpt.latest();
        assertEq(height, 9527);
        assertEq(hash, h1);
    }

    function test_HeightMustAdvance() public {
        ckpt.checkpoint(9527, keccak256("a"));
        vm.expectRevert(bytes("height must advance"));
        ckpt.checkpoint(9527, keccak256("b")); // same height: history is never overwritten
        vm.expectRevert(bytes("height must advance"));
        ckpt.checkpoint(9000, keccak256("c")); // going back is rewriting
        ckpt.checkpoint(9600, keccak256("d"));
        assertEq(ckpt.latestHeight(), 9600);
        assertEq(ckpt.headAt(9527), keccak256("a")); // old points remain readable
    }

    function test_EmptyHeadRefused() public {
        vm.expectRevert(bytes("empty head"));
        ckpt.checkpoint(1, bytes32(0));
    }

    function test_KeeperOnly() public {
        vm.prank(alice);
        vm.expectRevert(bytes("keeper or poster only"));
        ckpt.checkpoint(1, keccak256("x"));
    }

    function test_PosterCanPostOnly() public {
        address hot = makeAddr("hot");
        ckpt.setPoster(hot);
        vm.prank(hot);
        ckpt.checkpoint(100, keccak256("h"));
        assertEq(ckpt.latestHeight(), 100);
        // still monotonic for the poster, and no admin power
        vm.prank(hot);
        vm.expectRevert(bytes("height must advance"));
        ckpt.checkpoint(100, keccak256("h2"));
        vm.prank(hot);
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, hot));
        ckpt.setPoster(hot);
    }

    function test_PosterRevocable() public {
        address hot = makeAddr("hot");
        ckpt.setPoster(hot);
        ckpt.setPoster(address(0));
        vm.prank(hot);
        vm.expectRevert(bytes("keeper or poster only"));
        ckpt.checkpoint(1, keccak256("x"));
        ckpt.checkpoint(1, keccak256("x")); // keeper can always post
    }

    function test_KeepershipIsTransferable() public {
        ckpt.transferOwnership(alice);
        assertEq(ckpt.keeper(), alice);
        vm.prank(alice);
        ckpt.checkpoint(1, keccak256("x"));
        assertEq(ckpt.latestHeight(), 1);
    }
}
