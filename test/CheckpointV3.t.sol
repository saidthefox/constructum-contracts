// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {SystemaCheckpointV3} from "../src/CheckpointV3.sol";

contract CheckpointV3Test is Test {
    bytes32 constant GENESIS = 0xa93e15cb9d4b63169c86b3a1cd58b7acc5e987306e3cb2921b9aea2b75938da7;
    bytes32 constant ROOT_100 = 0x678bb6d3739c21d0d647261068939f3ae95e1a98f2771a380c03ae6a83d3abfe;
    bytes32 constant ROOT_120 = 0xd4c85d8c181b02739acf9e1e248252fdbd7580fc470fa5bdc008384dfba44114;
    bytes32 constant STATE = 0x9d6f965ac832e40a5df6c06afe983e3b449c07b843ff51ce76204de05c690d11;
    bytes32 constant RULESET = 0xda925a30e31f7dbaa7044e3e5ba4ae17670de82d677b0e7adf5700428a137a36;

    uint256 constant ALICE_PK = 0xA11CE;
    uint256 constant BOB_PK = 0xB0B;
    uint256 constant CAROL_PK = 0xCA11;
    uint256 constant MALLORY_PK = 0xBAD;

    SystemaCheckpointV3 checkpoint;

    function setUp() public {
        checkpoint = new SystemaCheckpointV3(GENESIS, _sortedAddresses(ALICE_PK, BOB_PK, CAROL_PK), 2);
    }

    function _sortedAddresses(uint256 firstKey, uint256 secondKey, uint256 thirdKey)
        internal
        pure
        returns (address[] memory values)
    {
        values = new address[](3);
        values[0] = vm.addr(firstKey);
        values[1] = vm.addr(secondKey);
        values[2] = vm.addr(thirdKey);
        for (uint256 i = 0; i < values.length; ++i) {
            for (uint256 j = i + 1; j < values.length; ++j) {
                if (values[j] < values[i]) (values[i], values[j]) = (values[j], values[i]);
            }
        }
    }

    function _signature(bytes32 digest, uint256 privateKey) internal pure returns (bytes memory) {
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(privateKey, digest);
        return abi.encodePacked(r, s, v);
    }

    function _head(uint64 seq) internal pure returns (bytes32) {
        return keccak256(abi.encode("record-head", seq));
    }

    function _signatures(bytes32 digest, uint256 firstKey, uint256 secondKey)
        internal
        pure
        returns (bytes[] memory signatures)
    {
        address first = vm.addr(firstKey);
        address second = vm.addr(secondKey);
        signatures = new bytes[](2);
        if (first < second) {
            signatures[0] = _signature(digest, firstKey);
            signatures[1] = _signature(digest, secondKey);
        } else {
            signatures[0] = _signature(digest, secondKey);
            signatures[1] = _signature(digest, firstKey);
        }
    }

    function _post(uint64 seq, bytes32 root) internal {
        bytes32 digest = checkpoint.checkpointDigest(seq, _head(seq), root, STATE, RULESET);
        checkpoint.checkpoint(seq, _head(seq), root, STATE, RULESET, _signatures(digest, ALICE_PK, BOB_PK));
    }

    function test_AnyRelayerCanPublishAThresholdApprovedCheckpoint() public {
        bytes32 digest = checkpoint.checkpointDigest(100, _head(100), ROOT_100, STATE, RULESET);
        bytes[] memory signatures = _signatures(digest, ALICE_PK, CAROL_PK);

        vm.prank(makeAddr("untrusted-relayer"));
        checkpoint.checkpoint(100, _head(100), ROOT_100, STATE, RULESET, signatures);

        SystemaCheckpointV3.Pin memory pin = checkpoint.pinAt(100);
        assertEq(pin.recordHeadHash, _head(100));
        assertEq(pin.claimRoot, ROOT_100);
        assertEq(pin.stateDigest, STATE);
        assertEq(pin.rulesetHash, RULESET);
        assertEq(checkpoint.latestSeq(), 100);
    }

    function test_ThresholdAndCompleteVerifierSetArePublic() public view {
        address[] memory expected = _sortedAddresses(ALICE_PK, BOB_PK, CAROL_PK);
        assertEq(checkpoint.recordGenesisHash(), GENESIS);
        assertEq(checkpoint.threshold(), 2);
        assertEq(checkpoint.verifierCount(), 3);
        assertEq(checkpoint.verifiers(), expected);
        assertTrue(checkpoint.isVerifier(vm.addr(ALICE_PK)));
        assertFalse(checkpoint.isVerifier(vm.addr(MALLORY_PK)));
        assertEq(checkpoint.currentVerifierSetHash(), checkpoint.verifierSetHashOf(expected, 2));
    }

    function test_ConstructorRefusesBadRealmAndVerifierConfiguration() public {
        address[] memory one = new address[](1);
        one[0] = vm.addr(ALICE_PK);
        vm.expectRevert(SystemaCheckpointV3.EmptyGenesisHash.selector);
        new SystemaCheckpointV3(bytes32(0), one, 1);

        address[] memory none = new address[](0);
        vm.expectRevert(SystemaCheckpointV3.TooManyVerifiers.selector);
        new SystemaCheckpointV3(GENESIS, none, 1);

        one[0] = address(0);
        vm.expectRevert(SystemaCheckpointV3.InvalidVerifier.selector);
        new SystemaCheckpointV3(GENESIS, one, 1);

        address[] memory duplicate = new address[](2);
        duplicate[0] = vm.addr(ALICE_PK);
        duplicate[1] = vm.addr(ALICE_PK);
        vm.expectRevert(SystemaCheckpointV3.DuplicateVerifier.selector);
        new SystemaCheckpointV3(GENESIS, duplicate, 1);

        address[] memory unsorted = _sortedAddresses(ALICE_PK, BOB_PK, CAROL_PK);
        (unsorted[0], unsorted[1]) = (unsorted[1], unsorted[0]);
        vm.expectRevert(SystemaCheckpointV3.VerifiersNotSorted.selector);
        new SystemaCheckpointV3(GENESIS, unsorted, 2);

        one[0] = vm.addr(ALICE_PK);
        vm.expectRevert(SystemaCheckpointV3.InvalidThreshold.selector);
        new SystemaCheckpointV3(GENESIS, one, 0);
        vm.expectRevert(SystemaCheckpointV3.InvalidThreshold.selector);
        new SystemaCheckpointV3(GENESIS, one, 2);
    }

    function test_InsufficientDuplicateAndUnknownSignaturesAreRefused() public {
        bytes32 digest = checkpoint.checkpointDigest(100, _head(100), ROOT_100, STATE, RULESET);
        bytes[] memory one = new bytes[](1);
        one[0] = _signature(digest, ALICE_PK);
        vm.expectRevert(SystemaCheckpointV3.InsufficientSignatures.selector);
        checkpoint.checkpoint(100, _head(100), ROOT_100, STATE, RULESET, one);

        bytes[] memory duplicate = new bytes[](2);
        duplicate[0] = one[0];
        duplicate[1] = one[0];
        vm.expectRevert(SystemaCheckpointV3.SignaturesNotSorted.selector);
        checkpoint.checkpoint(100, _head(100), ROOT_100, STATE, RULESET, duplicate);

        bytes[] memory unknown = _signatures(digest, ALICE_PK, MALLORY_PK);
        vm.expectRevert(SystemaCheckpointV3.UnrecognizedVerifier.selector);
        checkpoint.checkpoint(100, _head(100), ROOT_100, STATE, RULESET, unknown);
    }

    function test_SignaturesMustBeStrictlySorted() public {
        bytes32 digest = checkpoint.checkpointDigest(100, _head(100), ROOT_100, STATE, RULESET);
        bytes[] memory signatures = _signatures(digest, ALICE_PK, BOB_PK);
        (signatures[0], signatures[1]) = (signatures[1], signatures[0]);
        vm.expectRevert(SystemaCheckpointV3.SignaturesNotSorted.selector);
        checkpoint.checkpoint(100, _head(100), ROOT_100, STATE, RULESET, signatures);
    }

    function test_SignatureCannotAuthorizeDifferentFieldsOrAppendPosition() public {
        bytes32 digest = checkpoint.checkpointDigest(100, _head(100), ROOT_100, STATE, RULESET);
        bytes[] memory signatures = _signatures(digest, ALICE_PK, BOB_PK);
        vm.expectRevert();
        checkpoint.checkpoint(100, _head(100), ROOT_120, STATE, RULESET, signatures);

        checkpoint.checkpoint(100, _head(100), ROOT_100, STATE, RULESET, signatures);
        bytes32 oldPositionDigest = checkpoint.checkpointDigest(120, _head(120), ROOT_120, STATE, RULESET);
        bytes[] memory next = _signatures(oldPositionDigest, ALICE_PK, BOB_PK);
        _post(110, keccak256("intervening"));
        vm.expectRevert();
        checkpoint.checkpoint(120, _head(120), ROOT_120, STATE, RULESET, next);
    }

    function test_SequenceAdvancesAndHistoryCannotChange() public {
        _post(100, ROOT_100);
        vm.expectRevert(SystemaCheckpointV3.SequenceMustAdvance.selector);
        checkpoint.checkpoint(100, _head(100), ROOT_120, STATE, RULESET, new bytes[](0));
        _post(120, ROOT_120);
        assertEq(checkpoint.claimRootAt(100), ROOT_100);
        assertEq(checkpoint.claimRootAt(120), ROOT_120);
        assertEq(checkpoint.recordHeadHashAt(100), _head(100));
        assertEq(checkpoint.recordHeadHashAt(120), _head(120));
    }

    function test_EmptyCommitmentsAreRefused() public {
        bytes[] memory none = new bytes[](0);
        vm.expectRevert(SystemaCheckpointV3.EmptyClaimRoot.selector);
        checkpoint.checkpoint(1, _head(1), bytes32(0), STATE, RULESET, none);
        vm.expectRevert(SystemaCheckpointV3.EmptyRecordHeadHash.selector);
        checkpoint.checkpoint(1, bytes32(0), ROOT_100, STATE, RULESET, none);
        vm.expectRevert(SystemaCheckpointV3.EmptyStateDigest.selector);
        checkpoint.checkpoint(1, _head(1), ROOT_100, bytes32(0), RULESET, none);
        vm.expectRevert(SystemaCheckpointV3.EmptyRulesetHash.selector);
        checkpoint.checkpoint(1, _head(1), ROOT_100, STATE, bytes32(0), none);
    }

    function test_VerifierPolicyCanChangeOnlyWithItsCurrentThreshold() public {
        address[] memory replacement = _sortedAddresses(0xD0, 0xE0, 0xF0);
        bytes32 digest = checkpoint.verifierSetDigest(replacement, 2);
        bytes[] memory one = new bytes[](1);
        one[0] = _signature(digest, ALICE_PK);
        vm.expectRevert(SystemaCheckpointV3.InsufficientSignatures.selector);
        checkpoint.replaceVerifierSet(replacement, 2, one);

        vm.prank(makeAddr("policy-relayer"));
        checkpoint.replaceVerifierSet(replacement, 2, _signatures(digest, ALICE_PK, BOB_PK));
        assertEq(checkpoint.configurationNonce(), 1);
        assertEq(checkpoint.verifiers(), replacement);
        assertEq(checkpoint.threshold(), 2);
        assertFalse(checkpoint.isVerifier(vm.addr(ALICE_PK)));
        assertTrue(checkpoint.isVerifier(vm.addr(0xD0)));
    }

    function test_OldCheckpointSignaturesDieWhenVerifierPolicyChanges() public {
        bytes32 oldDigest = checkpoint.checkpointDigest(100, _head(100), ROOT_100, STATE, RULESET);
        bytes[] memory oldSignatures = _signatures(oldDigest, ALICE_PK, BOB_PK);
        address[] memory replacement = _sortedAddresses(0xD0, 0xE0, 0xF0);
        bytes32 updateDigest = checkpoint.verifierSetDigest(replacement, 2);
        checkpoint.replaceVerifierSet(replacement, 2, _signatures(updateDigest, ALICE_PK, BOB_PK));

        vm.expectRevert();
        checkpoint.checkpoint(100, _head(100), ROOT_100, STATE, RULESET, oldSignatures);
    }

    function test_VerifierPolicySignatureDiesWhenCheckpointAdvances() public {
        address[] memory replacement = _sortedAddresses(0xD0, 0xE0, 0xF0);
        bytes32 digest = checkpoint.verifierSetDigest(replacement, 2);
        bytes[] memory signatures = _signatures(digest, ALICE_PK, BOB_PK);

        _post(100, ROOT_100);

        vm.expectRevert();
        checkpoint.replaceVerifierSet(replacement, 2, signatures);
    }

    function test_NodeToolAndContractShareTheExactEip712Vector() public {
        vm.chainId(480);
        address vectorAddress = 0x3333333333333333333333333333333333333333;
        vm.etch(vectorAddress, address(checkpoint).code);
        SystemaCheckpointV3 vectorCheckpoint = SystemaCheckpointV3(vectorAddress);
        bytes32 claimRoot = 0xa73345f22396db0666a3b861e10d23178e6a988a1606821a1997da44de4ed126;
        assertEq(
            vectorCheckpoint.checkpointDigest(
                50,
                0x5555555555555555555555555555555555555555555555555555555555555555,
                claimRoot,
                0x4444444444444444444444444444444444444444444444444444444444444444,
                0x98689b63f529abe650bfbb91be631526e327f00133e0595a1141a0b1dc6daee5
            ),
            0x985f97d55e3b0554f61eba13854f04a8c40a558a095bf4f6b6b3599ea8e68c58
        );
    }

    function test_NodeToolAndContractShareTheExactVerifierSetHash() public view {
        address[] memory vector = new address[](3);
        vector[0] = 0x1111111111111111111111111111111111111111;
        vector[1] = 0x2222222222222222222222222222222222222222;
        vector[2] = 0x3333333333333333333333333333333333333333;
        assertEq(
            checkpoint.verifierSetHashOf(vector, 2), 0xc4b2ff18deda5b3ec350ed2e583ac77fd3ce0483372e74bf69b4040e87c900f7
        );
    }
}
