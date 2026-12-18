// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {IERC721Receiver} from "@openzeppelin/contracts/token/ERC721/IERC721Receiver.sol";
import {SystemaCheckpointV2} from "../src/CheckpointV2.sol";
import {SystemaIngotV2} from "../src/IngotV2.sol";
import {SystemaMoltenV2} from "../src/MoltenV2.sol";

contract V2Receiver is IERC721Receiver {
    function onERC721Received(address, address, uint256, bytes calldata) external pure returns (bytes4) {
        return IERC721Receiver.onERC721Received.selector;
    }
}

contract V2Rejecter {}

contract IngotV2Test is Test {
    string constant BASE_URI = "https://staging.quartermachines.website/api/ingot/manifest/";
    bytes32 constant GENESIS = 0xa93e15cb9d4b63169c86b3a1cd58b7acc5e987306e3cb2921b9aea2b75938da7;
    bytes32 constant BEDROCK = 0x49e05ab6869ee2da61a10b4070be59254ce85f2cb87d2df124244b6dc72c1a18;
    bytes32 constant EVENT_HASH = 0xbe169dac97543252870b7e66e331c859940de0a8855dc2115d7490f5a205f658;
    bytes32 constant MANIFEST_HASH = 0x6b02b2e80928ca771a5cd3aae876da8889e3ffff1c5fb57a2e9aa15bef413bdf;
    bytes32 constant RULESET_HASH = 0x99c030754b69261444a37f5d6def839a9df98ec9df8a7666625ce8029c68f7cd;
    bytes32 constant PIN_DIGEST = 0xe1ffcebe184fd3d9e8bdcbb09115b108262f7da3390883df683b46709f130aeb;
    bytes32 constant SCHEMA_HASH = 0xd8a83a079cd2e9fa6003b9505b83b2340835b81c8349c33f0254c876267dec2b;
    bytes32 constant NEXT_EVENT_HASH = 0x3b383d2f2739c37521e8f6497d049d3ee7853b7c5e064988d9bfae6feb8b0fe1;
    bytes32 constant NEXT_MANIFEST_HASH = 0xd2b3fc6c3de90dfec786bf34aec31a57973258c782a9c5f65e854a0001a4898e;
    bytes32 constant OTHER_MANIFEST_HASH = 0x866a4712533d39bb96c7a149688d255dcb9aa806000d3f86d3de14d33c2de8a1;
    uint64 constant EVENT_SEQ = 114_160;
    uint64 constant PIN_SEQ = 114_168;
    uint128 constant CONSUMED_BASE = 200_000_000;
    uint128 constant YIELD_BASE = 100_000_000;
    uint128 constant DROSS_BASE = 100_000_000;

    address hot = makeAddr("hot-smelter");
    address poster = makeAddr("poster");
    address alice = makeAddr("alice");
    address bob = makeAddr("bob");

    SystemaCheckpointV2 checkpoint;
    SystemaMoltenV2 molt;
    SystemaIngotV2 ingot;

    function setUp() public {
        checkpoint = new SystemaCheckpointV2(GENESIS);
        checkpoint.setPoster(poster);
        vm.prank(poster);
        checkpoint.checkpoint(PIN_SEQ, PIN_DIGEST);

        molt = new SystemaMoltenV2(GENESIS);
        ingot = new SystemaIngotV2(BASE_URI, BEDROCK, checkpoint, molt);
        molt.bindIngot(address(ingot));
        molt.renounceOwnership();
        ingot.setSmelter(hot);
    }

    function _smelt(uint256 tokenId, address to, bytes32 eventHash) internal {
        vm.prank(hot);
        ingot.smelt(
            tokenId,
            to,
            EVENT_SEQ,
            eventHash,
            MANIFEST_HASH,
            RULESET_HASH,
            CONSUMED_BASE,
            YIELD_BASE,
            DROSS_BASE,
            PIN_SEQ
        );
    }

    function test_SmeltCommitsTheCompleteCriticalBoundary() public {
        _smelt(11, alice, EVENT_HASH);
        SystemaIngotV2.Provenance memory p = ingot.provenanceOf(11);

        assertEq(ingot.ownerOf(11), alice);
        assertEq(p.eventSeq, EVENT_SEQ);
        assertEq(p.pinSeq, PIN_SEQ);
        assertEq(p.eventHash, EVENT_HASH);
        assertEq(p.manifestHash, MANIFEST_HASH);
        assertEq(p.rulesetHash, RULESET_HASH);
        assertEq(p.consumedBase, CONSUMED_BASE);
        assertEq(p.yieldBase, YIELD_BASE);
        assertEq(p.drossBase, DROSS_BASE);
        assertEq(p.pinDigest, PIN_DIGEST);
        assertEq(p.sourceId, ingot.sourceIdFor(EVENT_SEQ, EVENT_HASH));
        assertEq(ingot.recordGenesisHash(), GENESIS);
        assertEq(ingot.bedrockManifestHash(), BEDROCK);
        assertEq(ingot.manifestSchemaHash(), SCHEMA_HASH);
        assertEq(ingot.tokenURI(11), string.concat(BASE_URI, "11"));
    }

    function test_OnlyHotSmelterCanMintAndZeroClosesThePath() public {
        vm.expectRevert(SystemaIngotV2.SmelterOnly.selector);
        ingot.smelt(
            11,
            alice,
            EVENT_SEQ,
            EVENT_HASH,
            MANIFEST_HASH,
            RULESET_HASH,
            CONSUMED_BASE,
            YIELD_BASE,
            DROSS_BASE,
            PIN_SEQ
        );

        ingot.setSmelter(address(0));
        vm.prank(hot);
        vm.expectRevert(SystemaIngotV2.SmelterOnly.selector);
        ingot.smelt(
            11,
            alice,
            EVENT_SEQ,
            EVENT_HASH,
            MANIFEST_HASH,
            RULESET_HASH,
            CONSUMED_BASE,
            YIELD_BASE,
            DROSS_BASE,
            PIN_SEQ
        );
    }

    function test_SerialSequenceAndSourceEventAreEachSingleUseForever() public {
        _smelt(11, alice, EVENT_HASH);
        vm.prank(hot);
        vm.expectRevert(SystemaIngotV2.AlreadySmelted.selector);
        ingot.smelt(
            11,
            bob,
            EVENT_SEQ + 1,
            NEXT_EVENT_HASH,
            NEXT_MANIFEST_HASH,
            RULESET_HASH,
            CONSUMED_BASE,
            YIELD_BASE,
            DROSS_BASE,
            PIN_SEQ
        );

        vm.prank(hot);
        vm.expectRevert(SystemaIngotV2.SequenceAlreadyUsed.selector);
        ingot.smelt(
            12,
            bob,
            EVENT_SEQ,
            NEXT_EVENT_HASH,
            NEXT_MANIFEST_HASH,
            RULESET_HASH,
            CONSUMED_BASE,
            YIELD_BASE,
            DROSS_BASE,
            PIN_SEQ
        );

        vm.prank(hot);
        vm.expectRevert(SystemaIngotV2.EventAlreadyUsed.selector);
        ingot.smelt(
            12,
            bob,
            EVENT_SEQ + 1,
            EVENT_HASH,
            OTHER_MANIFEST_HASH,
            RULESET_HASH,
            CONSUMED_BASE,
            YIELD_BASE,
            DROSS_BASE,
            PIN_SEQ
        );
    }

    function test_MintWaitsForAPinCoveringTheEvent() public {
        vm.prank(hot);
        vm.expectRevert(SystemaIngotV2.PinDoesNotCoverEvent.selector);
        ingot.smelt(
            11,
            alice,
            EVENT_SEQ,
            EVENT_HASH,
            MANIFEST_HASH,
            RULESET_HASH,
            CONSUMED_BASE,
            YIELD_BASE,
            DROSS_BASE,
            EVENT_SEQ - 1
        );

        vm.prank(hot);
        vm.expectRevert(SystemaIngotV2.PinNotFound.selector);
        ingot.smelt(
            11,
            alice,
            EVENT_SEQ,
            EVENT_HASH,
            MANIFEST_HASH,
            RULESET_HASH,
            CONSUMED_BASE,
            YIELD_BASE,
            DROSS_BASE,
            PIN_SEQ + 1
        );
    }

    function test_AmountsMustBePositiveAndConserveExactly() public {
        vm.prank(hot);
        vm.expectRevert(SystemaIngotV2.AmountsDoNotConserve.selector);
        ingot.smelt(
            11,
            alice,
            EVENT_SEQ,
            EVENT_HASH,
            MANIFEST_HASH,
            RULESET_HASH,
            CONSUMED_BASE + 1,
            YIELD_BASE,
            DROSS_BASE,
            PIN_SEQ
        );

        vm.prank(hot);
        vm.expectRevert(SystemaIngotV2.ZeroAmount.selector);
        ingot.smelt(11, alice, EVENT_SEQ, EVENT_HASH, MANIFEST_HASH, RULESET_HASH, DROSS_BASE, 0, DROSS_BASE, PIN_SEQ);
    }

    function test_ZeroIdentifiersAndHashesAreRefused() public {
        vm.startPrank(hot);
        vm.expectRevert(SystemaIngotV2.ZeroSerial.selector);
        ingot.smelt(
            0, alice, EVENT_SEQ, EVENT_HASH, MANIFEST_HASH, RULESET_HASH, CONSUMED_BASE, YIELD_BASE, DROSS_BASE, PIN_SEQ
        );
        vm.expectRevert(SystemaIngotV2.ZeroEventSequence.selector);
        ingot.smelt(
            11, alice, 0, EVENT_HASH, MANIFEST_HASH, RULESET_HASH, CONSUMED_BASE, YIELD_BASE, DROSS_BASE, PIN_SEQ
        );
        vm.expectRevert(SystemaIngotV2.EmptyEventHash.selector);
        ingot.smelt(
            11,
            alice,
            EVENT_SEQ,
            bytes32(0),
            MANIFEST_HASH,
            RULESET_HASH,
            CONSUMED_BASE,
            YIELD_BASE,
            DROSS_BASE,
            PIN_SEQ
        );
        vm.expectRevert(SystemaIngotV2.EmptyManifestHash.selector);
        ingot.smelt(
            11, alice, EVENT_SEQ, EVENT_HASH, bytes32(0), RULESET_HASH, CONSUMED_BASE, YIELD_BASE, DROSS_BASE, PIN_SEQ
        );
        vm.expectRevert(SystemaIngotV2.EmptyRulesetHash.selector);
        ingot.smelt(
            11, alice, EVENT_SEQ, EVENT_HASH, MANIFEST_HASH, bytes32(0), CONSUMED_BASE, YIELD_BASE, DROSS_BASE, PIN_SEQ
        );
        vm.stopPrank();
    }

    function test_SafeMintHonorsReceiverChecks() public {
        V2Rejecter rejecter = new V2Rejecter();
        vm.prank(hot);
        vm.expectRevert();
        ingot.smelt(
            11,
            address(rejecter),
            EVENT_SEQ,
            EVENT_HASH,
            MANIFEST_HASH,
            RULESET_HASH,
            CONSUMED_BASE,
            YIELD_BASE,
            DROSS_BASE,
            PIN_SEQ
        );
        assertFalse(ingot.sourceEventUsed(EVENT_HASH));
        assertFalse(ingot.sourceSequenceUsed(EVENT_SEQ));

        V2Receiver receiver = new V2Receiver();
        _smelt(11, address(receiver), EVENT_HASH);
        assertEq(ingot.ownerOf(11), address(receiver));
    }

    function test_MeltIsOwnersActAndPoursExactBaseUnitValue() public {
        _smelt(11, alice, EVENT_HASH);
        vm.prank(alice);
        ingot.approve(bob, 11);
        vm.prank(bob);
        vm.expectRevert(SystemaIngotV2.NotTokenOwner.selector);
        ingot.melt(11);

        vm.prank(alice);
        ingot.melt(11);
        assertEq(molt.balanceOf(alice), uint256(YIELD_BASE) * 1e10);
        assertEq(molt.totalSupply(), 1e18);
        assertTrue(molt.poured(11));
        assertEq(molt.sourceIdOf(11), ingot.sourceIdFor(EVENT_SEQ, EVENT_HASH));
        vm.expectRevert();
        ingot.ownerOf(11);

        SystemaIngotV2.Provenance memory p = ingot.provenanceOf(11);
        assertEq(p.manifestHash, MANIFEST_HASH);
        assertEq(ingot.tokenURI(11), string.concat(BASE_URI, "11"));
    }

    function test_ProvenanceFollowsCustodyAtMelt() public {
        _smelt(11, alice, EVENT_HASH);
        vm.prank(alice);
        ingot.transferFrom(alice, bob, 11);
        vm.prank(bob);
        ingot.melt(11);
        assertEq(molt.balanceOf(bob), 1e18);
        assertEq(molt.balanceOf(alice), 0);
    }

    function test_RealmsCannotBeCrossWired() public {
        SystemaMoltenV2 foreignMolt = new SystemaMoltenV2(sha256("other-genesis"));
        vm.expectRevert(SystemaIngotV2.RealmMismatch.selector);
        new SystemaIngotV2(BASE_URI, BEDROCK, checkpoint, foreignMolt);
    }

    function test_KeepershipIsTwoStepAndCannotBeRenounced() public {
        ingot.transferOwnership(bob);
        assertEq(ingot.owner(), address(this));
        vm.prank(bob);
        ingot.acceptOwnership();
        assertEq(ingot.owner(), bob);

        vm.prank(bob);
        vm.expectRevert(SystemaIngotV2.KeepershipCannotBeRenounced.selector);
        ingot.renounceOwnership();
    }

    function test_NonKeeperCannotRotateSmelter() public {
        vm.prank(hot);
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, hot));
        ingot.setSmelter(hot);
    }

    function testFuzz_ExactBaseAmountsSurviveSmeltAndMelt(uint96 yieldSeed, uint96 drossSeed) public {
        uint128 yieldBase = uint128(bound(yieldSeed, 1, type(uint96).max));
        uint128 drossBase = uint128(bound(drossSeed, 1, type(uint96).max));
        uint128 consumedBase = yieldBase + drossBase;

        vm.prank(hot);
        ingot.smelt(
            11, alice, EVENT_SEQ, EVENT_HASH, MANIFEST_HASH, RULESET_HASH, consumedBase, yieldBase, drossBase, PIN_SEQ
        );
        vm.prank(alice);
        ingot.melt(11);

        SystemaIngotV2.Provenance memory p = ingot.provenanceOf(11);
        assertEq(p.consumedBase, consumedBase);
        assertEq(p.yieldBase, yieldBase);
        assertEq(p.drossBase, drossBase);
        assertEq(molt.totalSupply(), uint256(yieldBase) * 1e10);
    }
}
