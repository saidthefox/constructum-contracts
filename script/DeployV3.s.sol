// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Script, console} from "forge-std/Script.sol";
import {SystemaCheckpointV3} from "../src/CheckpointV3.sol";
import {SystemaIngotV3} from "../src/IngotV3.sol";
import {SystemaMoltenV3} from "../src/MoltenV3.sol";

/// Deploy the proof-gated suite. The Ingot has no owner and no mint key; it remains dormant until
/// a threshold-approved claim root is posted to CheckpointV3.
///
/// Required environment:
///   BASE_URI                 permanent source-sequence manifest route ending in "/"
///   RECORD_GENESIS_HASH      SHA-256 identity of this staging or production record
///   BEDROCK_MANIFEST_HASH    SHA-256 of the canonical old-lot migration manifest
///   VERIFIERS                comma-separated independent EVM verifier addresses, sorted ascending
///   CHECKPOINT_THRESHOLD     signatures required for a checkpoint
contract DeployV3 is Script {
    function run() external returns (SystemaCheckpointV3 checkpoint, SystemaMoltenV3 molt, SystemaIngotV3 ingot) {
        string memory baseURI = vm.envString("BASE_URI");
        bytes32 recordGenesisHash = vm.envBytes32("RECORD_GENESIS_HASH");
        bytes32 bedrockManifestHash = vm.envBytes32("BEDROCK_MANIFEST_HASH");
        address[] memory verifiers = vm.envAddress("VERIFIERS", ",");
        uint256 thresholdRaw = vm.envUint("CHECKPOINT_THRESHOLD");
        require(thresholdRaw <= 16, "checkpoint threshold exceeds verifier bound");
        // Safe because the explicit protocol bound above is far below uint8's maximum.
        // forge-lint: disable-next-line(unsafe-typecast)
        uint8 checkpointThreshold = uint8(thresholdRaw);

        vm.startBroadcast();
        checkpoint = new SystemaCheckpointV3(recordGenesisHash, verifiers, checkpointThreshold);
        molt = new SystemaMoltenV3(recordGenesisHash);
        ingot = new SystemaIngotV3(baseURI, bedrockManifestHash, checkpoint, molt);
        molt.bindIngot(address(ingot));
        molt.renounceOwnership();
        vm.stopBroadcast();

        require(molt.ingot() == address(ingot), "MOLT binding incomplete");
        require(molt.owner() == address(0), "MOLT ownership remains");
        require(checkpoint.recordGenesisHash() == ingot.recordGenesisHash(), "checkpoint realm mismatch");
        require(molt.recordGenesisHash() == ingot.recordGenesisHash(), "MOLT realm mismatch");
        require(checkpoint.threshold() == checkpointThreshold, "checkpoint threshold mismatch");
        require(checkpoint.verifierCount() == verifiers.length, "checkpoint verifier count mismatch");

        console.log("SystemaCheckpointV3:", address(checkpoint));
        console.log("SystemaMoltenV3:", address(molt));
        console.log("SystemaIngotV3:", address(ingot));
        console.log("verifiers:", checkpoint.verifierCount());
        console.log("threshold:", checkpoint.threshold());
        console.log("record genesis:");
        console.logBytes32(recordGenesisHash);
        console.log("bedrock manifest:");
        console.logBytes32(bedrockManifestHash);
    }
}
