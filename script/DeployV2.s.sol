// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Script, console} from "forge-std/Script.sol";
import {SystemaCheckpointV2} from "../src/CheckpointV2.sol";
import {SystemaIngotV2} from "../src/IngotV2.sol";
import {SystemaMoltenV2} from "../src/MoltenV2.sol";

/// Deploy the event-record-native trio in a deliberately dormant state.
///
/// Required environment:
///   BASE_URI                 permanent manifest route ending in "/"
///   RECORD_GENESIS_HASH      SHA-256 identity of this staging or production record
///   BEDROCK_MANIFEST_HASH    SHA-256 of the canonical old-lot migration manifest
///
/// Optional environment:
///   POSTER                   hot checkpoint address; zero leaves checkpointing closed
///
/// The broadcaster remains cold keeper of Ingot and Checkpoint. Molten is bound once and its
/// otherwise powerless ownership is renounced. No smelter is installed by this script.
contract DeployV2 is Script {
    function run() external returns (SystemaCheckpointV2 checkpoint, SystemaMoltenV2 molt, SystemaIngotV2 ingot) {
        string memory baseURI = vm.envString("BASE_URI");
        bytes32 recordGenesisHash = vm.envBytes32("RECORD_GENESIS_HASH");
        bytes32 bedrockManifestHash = vm.envBytes32("BEDROCK_MANIFEST_HASH");
        address poster = vm.envOr("POSTER", address(0));

        vm.startBroadcast();
        checkpoint = new SystemaCheckpointV2(recordGenesisHash);
        molt = new SystemaMoltenV2(recordGenesisHash);
        ingot = new SystemaIngotV2(baseURI, bedrockManifestHash, checkpoint, molt);
        molt.bindIngot(address(ingot));
        molt.renounceOwnership();
        if (poster != address(0)) checkpoint.setPoster(poster);
        vm.stopBroadcast();

        require(molt.ingot() == address(ingot), "MOLT binding incomplete");
        require(molt.owner() == address(0), "MOLT ownership remains");
        require(ingot.smelter() == address(0), "smelter unexpectedly open");
        require(checkpoint.recordGenesisHash() == ingot.recordGenesisHash(), "checkpoint realm mismatch");
        require(molt.recordGenesisHash() == ingot.recordGenesisHash(), "MOLT realm mismatch");

        console.log("SystemaCheckpointV2:", address(checkpoint));
        console.log("SystemaMoltenV2:", address(molt));
        console.log("SystemaIngotV2:", address(ingot));
        console.log("keeper:", ingot.keeper());
        console.log("poster:", checkpoint.poster());
        console.log("smelter (dormant):", ingot.smelter());
        console.log("MOLT owner (renounced):", molt.owner());
        console.log("record genesis:");
        console.logBytes32(recordGenesisHash);
        console.log("bedrock manifest:");
        console.logBytes32(bedrockManifestHash);
    }
}
