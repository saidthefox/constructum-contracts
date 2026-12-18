// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {DeployV2} from "../script/DeployV2.s.sol";
import {SystemaCheckpointV2} from "../src/CheckpointV2.sol";
import {SystemaIngotV2} from "../src/IngotV2.sol";
import {SystemaMoltenV2} from "../src/MoltenV2.sol";

contract DeployV2Test is Test {
    bytes32 constant GENESIS = 0xa93e15cb9d4b63169c86b3a1cd58b7acc5e987306e3cb2921b9aea2b75938da7;
    bytes32 constant BEDROCK = 0x49e05ab6869ee2da61a10b4070be59254ce85f2cb87d2df124244b6dc72c1a18;
    address poster = makeAddr("poster");

    function test_DeploymentIsRealmBoundAndDormant() public {
        vm.setEnv("BASE_URI", "https://staging.example/api/ingot/manifest/");
        vm.setEnv("RECORD_GENESIS_HASH", vm.toString(GENESIS));
        vm.setEnv("BEDROCK_MANIFEST_HASH", vm.toString(BEDROCK));
        vm.setEnv("POSTER", vm.toString(poster));

        DeployV2 deployer = new DeployV2();
        (SystemaCheckpointV2 checkpoint, SystemaMoltenV2 molt, SystemaIngotV2 ingot) = deployer.run();

        assertEq(checkpoint.recordGenesisHash(), GENESIS);
        assertEq(ingot.recordGenesisHash(), GENESIS);
        assertEq(molt.recordGenesisHash(), GENESIS);
        assertEq(checkpoint.poster(), poster);
        assertEq(address(ingot.checkpointContract()), address(checkpoint));
        assertEq(address(ingot.molt()), address(molt));
        assertEq(molt.ingot(), address(ingot));
        assertEq(molt.owner(), address(0));
        assertEq(ingot.smelter(), address(0));
        assertEq(ingot.bedrockManifestHash(), BEDROCK);
        assertTrue(ingot.owner() != address(0));
        assertEq(checkpoint.owner(), ingot.owner());
    }
}
