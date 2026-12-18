// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {SystemaCheckpointV2} from "../src/CheckpointV2.sol";

contract CheckpointV2Test is Test {
    bytes32 constant GENESIS = 0xa93e15cb9d4b63169c86b3a1cd58b7acc5e987306e3cb2921b9aea2b75938da7;
    bytes32 constant STATE_100 = 0x678bb6d3739c21d0d647261068939f3ae95e1a98f2771a380c03ae6a83d3abfe;
    bytes32 constant STATE_120 = 0xd4c85d8c181b02739acf9e1e248252fdbd7580fc470fa5bdc008384dfba44114;
    bytes32 constant DIFFERENT = 0x9d6f965ac832e40a5df6c06afe983e3b449c07b843ff51ce76204de05c690d11;
    bytes32 constant OLDER = 0xda925a30e31f7fdaa7044e3e5ba4ae17670de82d677b0e7adf5700428a137a36;
    address poster = makeAddr("poster");
    address nextKeeper = makeAddr("next-keeper");
    SystemaCheckpointV2 checkpoint;

    function setUp() public {
        checkpoint = new SystemaCheckpointV2(GENESIS);
        checkpoint.setPoster(poster);
    }

    function test_BindsEveryPinToOneRecordGenesis() public view {
        assertEq(checkpoint.recordGenesisHash(), GENESIS);
        assertEq(checkpoint.owner(), address(this));
        assertEq(checkpoint.poster(), poster);
    }

    function test_ConstructorRefusesEmptyRealm() public {
        vm.expectRevert(SystemaCheckpointV2.EmptyGenesisHash.selector);
        new SystemaCheckpointV2(bytes32(0));
    }

    function test_OnlyExplicitPosterCanAppend() public {
        vm.expectRevert(SystemaCheckpointV2.PosterOnly.selector);
        checkpoint.checkpoint(100, STATE_100);

        vm.prank(poster);
        checkpoint.checkpoint(100, STATE_100);
        assertEq(checkpoint.stateDigestAt(100), STATE_100);
    }

    function test_PosterCanBeClosedAndRotated() public {
        checkpoint.setPoster(address(0));
        vm.prank(poster);
        vm.expectRevert(SystemaCheckpointV2.PosterOnly.selector);
        checkpoint.checkpoint(100, STATE_100);

        address replacement = makeAddr("replacement-poster");
        checkpoint.setPoster(replacement);
        vm.prank(replacement);
        checkpoint.checkpoint(100, STATE_100);
        assertEq(checkpoint.latestSeq(), 100);
    }

    function test_SequenceStrictlyAdvancesAndHistoryCannotChange() public {
        vm.prank(poster);
        checkpoint.checkpoint(100, STATE_100);

        vm.prank(poster);
        vm.expectRevert(SystemaCheckpointV2.SequenceMustAdvance.selector);
        checkpoint.checkpoint(100, DIFFERENT);
        vm.prank(poster);
        vm.expectRevert(SystemaCheckpointV2.SequenceMustAdvance.selector);
        checkpoint.checkpoint(99, OLDER);

        vm.prank(poster);
        checkpoint.checkpoint(120, STATE_120);
        assertEq(checkpoint.stateDigestAt(100), STATE_100);
        (uint64 seq, bytes32 digest) = checkpoint.latest();
        assertEq(seq, 120);
        assertEq(digest, STATE_120);
    }

    function test_EmptyDigestRefused() public {
        vm.prank(poster);
        vm.expectRevert(SystemaCheckpointV2.EmptyStateDigest.selector);
        checkpoint.checkpoint(1, bytes32(0));
    }

    function test_KeepershipTransferRequiresAcceptance() public {
        checkpoint.transferOwnership(nextKeeper);
        assertEq(checkpoint.owner(), address(this));
        assertEq(checkpoint.pendingOwner(), nextKeeper);

        vm.prank(nextKeeper);
        checkpoint.acceptOwnership();
        assertEq(checkpoint.owner(), nextKeeper);
    }

    function test_KeepershipCannotBeRenounced() public {
        vm.expectRevert(SystemaCheckpointV2.KeepershipCannotBeRenounced.selector);
        checkpoint.renounceOwnership();
    }

    function test_NonKeeperCannotRotatePoster() public {
        vm.prank(poster);
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, poster));
        checkpoint.setPoster(poster);
    }
}
