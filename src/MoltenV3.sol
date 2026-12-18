// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {SystemaMoltenV2} from "./MoltenV2.sol";

/// V3 keeps V2's already-minimal fungible boundary unchanged: one immutable realm, one binding,
/// and no administrator after deployment. A distinct contract name makes deployment provenance
/// explicit without introducing a second implementation of the same supply law.
contract SystemaMoltenV3 is SystemaMoltenV2 {
    constructor(bytes32 recordGenesisHash) SystemaMoltenV2(recordGenesisHash) {}
}
