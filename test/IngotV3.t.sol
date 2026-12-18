// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {IERC721Receiver} from "@openzeppelin/contracts/token/ERC721/IERC721Receiver.sol";
import {SystemaCheckpointV3} from "../src/CheckpointV3.sol";
import {SystemaIngotV3} from "../src/IngotV3.sol";
import {SystemaMoltenV3} from "../src/MoltenV3.sol";

contract V3Receiver is IERC721Receiver {
    function onERC721Received(address, address, uint256, bytes calldata) external pure returns (bytes4) {
        return IERC721Receiver.onERC721Received.selector;
    }
}

contract V3Rejecter {}

contract V3ReentrantReceiver is IERC721Receiver {
    SystemaIngotV3 private immutable _ingot;

    constructor(SystemaIngotV3 ingot) {
        _ingot = ingot;
    }

    function onERC721Received(address, address, uint256 tokenId, bytes calldata) external returns (bytes4) {
        _ingot.melt(tokenId);
        return IERC721Receiver.onERC721Received.selector;
    }
}

contract IngotV3Test is Test {
    string constant BASE_URI = "https://systema.example/api/ingot/manifest/source/";
    bytes32 constant GENESIS = 0xa93e15cb9d4b63169c86b3a1cd58b7acc5e987306e3cb2921b9aea2b75938da7;
    bytes32 constant BEDROCK = 0x49e05ab6869ee2da61a10b4070be59254ce85f2cb87d2df124244b6dc72c1a18;
    bytes32 constant EVENT_HASH = 0x4e48c9b9c8ce2164c1a578b1121a8e432538662b2490a4fd06da518ee32baa92;
    bytes32 constant MANIFEST_HASH = 0x8b8a0d89e18c1b48d073f3e718fa60c5d28ef1dd0ff94cd9473a67f4ee875e53;
    bytes32 constant RULESET_HASH = 0x98689b63f529abe650bfbb91be631526e327f00133e0595a1141a0b1dc6daee5;
    bytes32 constant STATE = 0x678bb6d3739c21d0d647261068939f3ae95e1a98f2771a380c03ae6a83d3abfe;
    uint64 constant EVENT_SEQ = 42;
    uint64 constant PIN_SEQ = 50;
    uint256 constant VERIFIER_PK = 0xA11CE;

    address alice = makeAddr("alice");
    SystemaCheckpointV3 checkpoint;
    SystemaMoltenV3 molt;
    SystemaIngotV3 ingot;

    function setUp() public {
        address[] memory verifiers = new address[](1);
        verifiers[0] = vm.addr(VERIFIER_PK);
        checkpoint = new SystemaCheckpointV3(GENESIS, verifiers, 1);
        molt = new SystemaMoltenV3(GENESIS);
        ingot = new SystemaIngotV3(BASE_URI, BEDROCK, checkpoint, molt);
        molt.bindIngot(address(ingot));
        molt.renounceOwnership();
    }

    function _claim(uint64 seq, bytes32 eventHash, address to)
        internal
        pure
        returns (SystemaIngotV3.SmeltClaim memory)
    {
        return SystemaIngotV3.SmeltClaim({
            eventSeq: seq,
            eventHash: eventHash,
            to: to,
            manifestHash: MANIFEST_HASH,
            rulesetHash: RULESET_HASH,
            consumedBase: 10 * 100_000_000,
            yieldBase: 9 * 100_000_000,
            drossBase: 100_000_000
        });
    }

    function _signature(bytes32 digest) internal pure returns (bytes memory) {
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(VERIFIER_PK, digest);
        return abi.encodePacked(r, s, v);
    }

    function _pin(uint64 seq, bytes32 root) internal {
        bytes32 recordHeadHash = keccak256(abi.encode("record-head", seq));
        bytes32 digest = checkpoint.checkpointDigest(seq, recordHeadHash, root, STATE, RULESET_HASH);
        bytes[] memory signatures = new bytes[](1);
        signatures[0] = _signature(digest);
        checkpoint.checkpoint(seq, recordHeadHash, root, STATE, RULESET_HASH, signatures);
    }

    function _pair(bytes32 a, bytes32 b) internal pure returns (bytes32) {
        return uint256(a) < uint256(b) ? keccak256(bytes.concat(a, b)) : keccak256(bytes.concat(b, a));
    }

    function test_AnyAccountCanForgeAProvenSystemaBurn() public {
        SystemaIngotV3.SmeltClaim memory claim = _claim(EVENT_SEQ, EVENT_HASH, alice);
        bytes32 leaf = ingot.claimLeaf(claim);
        _pin(PIN_SEQ, leaf);

        vm.prank(makeAddr("relayer-with-no-role"));
        ingot.forge(claim, PIN_SEQ, new bytes32[](0));

        assertEq(ingot.ownerOf(EVENT_SEQ), alice);
        assertEq(ingot.tokenURI(EVENT_SEQ), string.concat(BASE_URI, "42"));
        SystemaIngotV3.Provenance memory provenance = ingot.provenanceOf(EVENT_SEQ);
        assertEq(provenance.eventSeq, EVENT_SEQ);
        assertEq(provenance.pinSeq, PIN_SEQ);
        assertEq(provenance.claimRoot, leaf);
        assertEq(provenance.eventHash, EVENT_HASH);
        assertEq(provenance.consumedBase, claim.consumedBase);
        assertEq(provenance.yieldBase, claim.yieldBase);
        assertEq(provenance.drossBase, claim.drossBase);
    }

    function test_MultiLeafProofAndTypedClaimBinding() public {
        SystemaIngotV3.SmeltClaim memory first = _claim(EVENT_SEQ, EVENT_HASH, alice);
        SystemaIngotV3.SmeltClaim memory second = _claim(43, keccak256("second-event"), makeAddr("bob"));
        bytes32 firstLeaf = ingot.claimLeaf(first);
        bytes32 secondLeaf = ingot.claimLeaf(second);
        _pin(PIN_SEQ, _pair(firstLeaf, secondLeaf));

        bytes32[] memory proof = new bytes32[](1);
        proof[0] = secondLeaf;
        ingot.forge(first, PIN_SEQ, proof);
        assertEq(ingot.ownerOf(EVENT_SEQ), alice);

        SystemaIngotV3.SmeltClaim memory altered = second;
        altered.to = alice;
        proof[0] = firstLeaf;
        vm.expectRevert(SystemaIngotV3.InvalidClaimProof.selector);
        ingot.forge(altered, PIN_SEQ, proof);
    }

    function test_EventSequenceIsTheTokenIdentity() public {
        SystemaIngotV3.SmeltClaim memory claim = _claim(EVENT_SEQ, EVENT_HASH, alice);
        _pin(PIN_SEQ, ingot.claimLeaf(claim));
        ingot.forge(claim, PIN_SEQ, new bytes32[](0));
        assertEq(ingot.tokenIdFor(EVENT_SEQ), EVENT_SEQ);
        assertEq(ingot.ownerOf(EVENT_SEQ), alice);
    }

    function test_NodeToolAndContractShareTheExactLeafVector() public {
        vm.chainId(480);
        address vectorAddress = 0x1111111111111111111111111111111111111111;
        vm.etch(vectorAddress, address(ingot).code);
        SystemaIngotV3 vectorIngot = SystemaIngotV3(vectorAddress);
        SystemaIngotV3.SmeltClaim memory claim =
            _claim(EVENT_SEQ, EVENT_HASH, 0x2222222222222222222222222222222222222222);
        assertEq(vectorIngot.claimLeaf(claim), 0xa73345f22396db0666a3b861e10d23178e6a988a1606821a1997da44de4ed126);
    }

    function test_ACheckpointMustExistAndCoverTheEvent() public {
        SystemaIngotV3.SmeltClaim memory claim = _claim(EVENT_SEQ, EVENT_HASH, alice);
        vm.expectRevert(SystemaIngotV3.PinDoesNotCoverEvent.selector);
        ingot.forge(claim, EVENT_SEQ - 1, new bytes32[](0));
        vm.expectRevert(SystemaIngotV3.PinNotFound.selector);
        ingot.forge(claim, PIN_SEQ, new bytes32[](0));
    }

    function test_ProofCannotBeReusedForAnotherDeploymentOrRealm() public {
        SystemaIngotV3.SmeltClaim memory claim = _claim(EVENT_SEQ, EVENT_HASH, alice);
        bytes32 firstLeaf = ingot.claimLeaf(claim);
        _pin(PIN_SEQ, firstLeaf);

        SystemaMoltenV3 otherMolt = new SystemaMoltenV3(GENESIS);
        SystemaIngotV3 other = new SystemaIngotV3(BASE_URI, BEDROCK, checkpoint, otherMolt);
        otherMolt.bindIngot(address(other));
        otherMolt.renounceOwnership();
        assertTrue(other.claimLeaf(claim) != firstLeaf);
        vm.expectRevert(SystemaIngotV3.InvalidClaimProof.selector);
        other.forge(claim, PIN_SEQ, new bytes32[](0));
    }

    function test_OneSourceEventCanNeverForgeTwice() public {
        SystemaIngotV3.SmeltClaim memory first = _claim(EVENT_SEQ, EVENT_HASH, alice);
        _pin(PIN_SEQ, ingot.claimLeaf(first));
        ingot.forge(first, PIN_SEQ, new bytes32[](0));
        vm.expectRevert(SystemaIngotV3.AlreadyForged.selector);
        ingot.forge(first, PIN_SEQ, new bytes32[](0));

        SystemaIngotV3.SmeltClaim memory second = _claim(55, EVENT_HASH, alice);
        _pin(60, ingot.claimLeaf(second));
        vm.expectRevert(SystemaIngotV3.EventAlreadyUsed.selector);
        ingot.forge(second, 60, new bytes32[](0));
    }

    function test_InvalidClaimShapeIsRefusedBeforeProof() public {
        SystemaIngotV3.SmeltClaim memory claim = _claim(EVENT_SEQ, EVENT_HASH, alice);
        claim.eventSeq = 0;
        vm.expectRevert(SystemaIngotV3.ZeroEventSequence.selector);
        ingot.forge(claim, PIN_SEQ, new bytes32[](0));
        claim = _claim(EVENT_SEQ, bytes32(0), alice);
        vm.expectRevert(SystemaIngotV3.EmptyEventHash.selector);
        ingot.forge(claim, PIN_SEQ, new bytes32[](0));
        claim = _claim(EVENT_SEQ, EVENT_HASH, address(0));
        vm.expectRevert(SystemaIngotV3.ZeroAddress.selector);
        ingot.forge(claim, PIN_SEQ, new bytes32[](0));
        claim = _claim(EVENT_SEQ, EVENT_HASH, alice);
        claim.yieldBase += 1;
        vm.expectRevert(SystemaIngotV3.AmountsDoNotConserve.selector);
        ingot.forge(claim, PIN_SEQ, new bytes32[](0));
    }

    function test_ReceiverFailureRollsBackTheNullifier() public {
        V3Rejecter rejecter = new V3Rejecter();
        SystemaIngotV3.SmeltClaim memory claim = _claim(EVENT_SEQ, EVENT_HASH, address(rejecter));
        _pin(PIN_SEQ, ingot.claimLeaf(claim));
        vm.expectRevert();
        ingot.forge(claim, PIN_SEQ, new bytes32[](0));
        assertFalse(ingot.sourceEventUsed(EVENT_HASH));
        vm.expectRevert(SystemaIngotV3.NoSuchIngot.selector);
        ingot.provenanceOf(EVENT_SEQ);
    }

    function test_ContractReceiverCanAcceptAProvenClaim() public {
        V3Receiver receiver = new V3Receiver();
        SystemaIngotV3.SmeltClaim memory claim = _claim(EVENT_SEQ, EVENT_HASH, address(receiver));
        _pin(PIN_SEQ, ingot.claimLeaf(claim));
        ingot.forge(claim, PIN_SEQ, new bytes32[](0));
        assertEq(ingot.ownerOf(EVENT_SEQ), address(receiver));
    }

    function test_ReceiverCannotCollapseForgeAndMeltIntoOneAmbiguousTransaction() public {
        V3ReentrantReceiver receiver = new V3ReentrantReceiver(ingot);
        SystemaIngotV3.SmeltClaim memory claim = _claim(EVENT_SEQ, EVENT_HASH, address(receiver));
        _pin(PIN_SEQ, ingot.claimLeaf(claim));

        vm.expectRevert();
        ingot.forge(claim, PIN_SEQ, new bytes32[](0));
        assertFalse(ingot.sourceEventUsed(EVENT_HASH));
        assertEq(molt.totalSupply(), 0);
        vm.expectRevert(SystemaIngotV3.NoSuchIngot.selector);
        ingot.provenanceOf(EVENT_SEQ);
    }

    function test_OnlyOwnerCanAtomicallyMeltIntoMolt() public {
        SystemaIngotV3.SmeltClaim memory claim = _claim(EVENT_SEQ, EVENT_HASH, alice);
        _pin(PIN_SEQ, ingot.claimLeaf(claim));
        ingot.forge(claim, PIN_SEQ, new bytes32[](0));

        vm.expectRevert(SystemaIngotV3.NotTokenOwner.selector);
        ingot.melt(EVENT_SEQ);
        vm.prank(alice);
        ingot.melt(EVENT_SEQ);

        assertEq(molt.balanceOf(alice), uint256(claim.yieldBase) * 1e10);
        assertTrue(molt.poured(EVENT_SEQ));
        vm.expectRevert();
        ingot.ownerOf(EVENT_SEQ);
        assertEq(ingot.tokenURI(EVENT_SEQ), string.concat(BASE_URI, "42"));
    }

    function test_ConstructorRefusesForeignMoltRealm() public {
        SystemaMoltenV3 foreign = new SystemaMoltenV3(keccak256("foreign"));
        vm.expectRevert(SystemaIngotV3.RealmMismatch.selector);
        new SystemaIngotV3(BASE_URI, BEDROCK, checkpoint, foreign);
    }

    function testFuzz_ExactBaseAmountsSurviveForgeAndMelt(uint96 yieldSeed, uint96 drossSeed) public {
        uint128 yieldBase = uint128(bound(yieldSeed, 1, type(uint96).max));
        uint128 drossBase = uint128(bound(drossSeed, 1, type(uint96).max));
        SystemaIngotV3.SmeltClaim memory claim = _claim(EVENT_SEQ, EVENT_HASH, alice);
        claim.yieldBase = yieldBase;
        claim.drossBase = drossBase;
        claim.consumedBase = yieldBase + drossBase;
        _pin(PIN_SEQ, ingot.claimLeaf(claim));
        ingot.forge(claim, PIN_SEQ, new bytes32[](0));
        vm.prank(alice);
        ingot.melt(EVENT_SEQ);
        assertEq(molt.totalSupply(), uint256(yieldBase) * 1e10);
    }
}
