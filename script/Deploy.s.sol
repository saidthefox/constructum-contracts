// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Script, console} from "forge-std/Script.sol";
import {SystemaIngot} from "../src/Ingot.sol";
import {SystemaMolten} from "../src/Molten.sol";
import {SystemaCheckpoint} from "../src/Checkpoint.sol";

/// Deploy the trio (Sepolia dry runs or mainnet). The broadcaster becomes keeper
/// of all three contracts. Molten deploys first, Ingot binds to it at
/// construction, then Molten's one-shot bind wires the pair — after which
/// nobody, keeper included, can mint MOLT except by melting an ingot.
///
/// DORMANT BY DEFAULT: the smelter is never set here — the mint path stays
/// closed until the keeper deliberately calls setSmelter. POSTER (optional env)
/// wires the checkpoint cron's hot key in the same keeper session, so the cold
/// keystore is touched exactly once.
/// BASE_URI comes from the environment so nothing here hardcodes a hostname.
contract Deploy is Script {
    function run() external {
        string memory baseURI = vm.envString("BASE_URI");
        address poster = vm.envOr("POSTER", address(0));
        vm.startBroadcast();
        SystemaMolten molt = new SystemaMolten();
        SystemaIngot ingot = new SystemaIngot(baseURI, molt);
        molt.bindIngot(address(ingot));
        SystemaCheckpoint ckpt = new SystemaCheckpoint();
        if (poster != address(0)) ckpt.setPoster(poster);
        vm.stopBroadcast();
        console.log("SystemaMolten:", address(molt));
        console.log("SystemaIngot:", address(ingot));
        console.log("SystemaCheckpoint:", address(ckpt));
        console.log("keeper:", ingot.keeper());
        console.log("poster:", ckpt.poster());
        console.log("smelter (dormant):", ingot.smelter());
    }
}
