// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {DeployV3} from "../script/DeployV3.s.sol";
import {SystemaCheckpointV3} from "../src/CheckpointV3.sol";
import {SystemaIngotV3} from "../src/IngotV3.sol";
import {SystemaMoltenV3} from "../src/MoltenV3.sol";

contract DeployV3Test is Test {
    bytes32 constant GENESIS = 0xa93e15cb9d4b63169c86b3a1cd58b7acc5e987306e3cb2921b9aea2b75938da7;
    bytes32 constant BEDROCK = 0x49e05ab6869ee2da61a10b4070be59254ce85f2cb87d2df124244b6dc72c1a18;

    function test_DeploymentHasNoMintKeyAndNoMoltenAdmin() public {
        address first = makeAddr("verifier-one");
        address second = makeAddr("verifier-two");
        address third = makeAddr("verifier-three");
        if (second < first) (first, second) = (second, first);
        if (third < second) (second, third) = (third, second);
        if (second < first) (first, second) = (second, first);
        vm.setEnv("BASE_URI", "https://systema.example/api/ingot/manifest/source/");
        vm.setEnv("RECORD_GENESIS_HASH", vm.toString(GENESIS));
        vm.setEnv("BEDROCK_MANIFEST_HASH", vm.toString(BEDROCK));
        vm.setEnv("VERIFIERS", string.concat(vm.toString(first), ",", vm.toString(second), ",", vm.toString(third)));
        vm.setEnv("CHECKPOINT_THRESHOLD", "2");

        DeployV3 deployer = new DeployV3();
        (SystemaCheckpointV3 checkpoint, SystemaMoltenV3 molt, SystemaIngotV3 ingot) = deployer.run();

        assertEq(checkpoint.recordGenesisHash(), GENESIS);
        assertEq(ingot.recordGenesisHash(), GENESIS);
        assertEq(molt.recordGenesisHash(), GENESIS);
        assertEq(checkpoint.threshold(), 2);
        assertEq(checkpoint.verifierCount(), 3);
        assertTrue(checkpoint.isVerifier(first));
        assertEq(address(ingot.checkpointContract()), address(checkpoint));
        assertEq(address(ingot.molt()), address(molt));
        assertEq(molt.ingot(), address(ingot));
        assertEq(molt.owner(), address(0));
        assertEq(ingot.bedrockManifestHash(), BEDROCK);
    }
}
