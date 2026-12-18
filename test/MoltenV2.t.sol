// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {SystemaCheckpointV2} from "../src/CheckpointV2.sol";
import {SystemaIngotV2} from "../src/IngotV2.sol";
import {SystemaMoltenV2} from "../src/MoltenV2.sol";

contract FakeRealmIngot {
    bytes32 public immutable recordGenesisHash;

    constructor(bytes32 genesis) {
        recordGenesisHash = genesis;
    }
}

contract MoltenV2Test is Test {
    bytes32 constant GENESIS = 0xa93e15cb9d4b63169c86b3a1cd58b7acc5e987306e3cb2921b9aea2b75938da7;
    bytes32 constant BEDROCK = 0xae6b320c1f2c065cd086fc5b9f5ecc5fc2f7a7e6a48e1c65af608493b320517f;
    bytes32 constant SOURCE = 0x41cf6794ba4200b839c53531555f0f3998df4cbb01a4d5cb0b94e3ca5e23947d;
    bytes32 constant MANIFEST = 0x05b3abf2579a5eb66403cd78be557fd860633a1fe2103c7642030defe32c657f;
    SystemaMoltenV2 molt;

    function setUp() public {
        molt = new SystemaMoltenV2(GENESIS);
    }

    function test_ConstructorRefusesEmptyRealm() public {
        vm.expectRevert(SystemaMoltenV2.EmptyGenesisHash.selector);
        new SystemaMoltenV2(bytes32(0));
    }

    function test_BindingIsOneShotContractOnlyAndRealmChecked() public {
        vm.expectRevert(SystemaMoltenV2.ZeroAddress.selector);
        molt.bindIngot(address(0));
        vm.expectRevert(SystemaMoltenV2.InvalidIngot.selector);
        molt.bindIngot(makeAddr("eoa"));

        FakeRealmIngot foreign = new FakeRealmIngot(sha256("foreign"));
        vm.expectRevert(SystemaMoltenV2.RealmMismatch.selector);
        molt.bindIngot(address(foreign));

        FakeRealmIngot local = new FakeRealmIngot(GENESIS);
        molt.bindIngot(address(local));
        vm.expectRevert(SystemaMoltenV2.AlreadyBound.selector);
        molt.bindIngot(address(foreign));
    }

    function test_NonOwnerCannotBind() public {
        address stranger = makeAddr("stranger");
        FakeRealmIngot local = new FakeRealmIngot(GENESIS);
        vm.prank(stranger);
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, stranger));
        molt.bindIngot(address(local));
    }

    function test_NoOneCanPourBeforeBindingOrOutsideTheBoundIngot() public {
        vm.expectRevert(SystemaMoltenV2.IngotOnly.selector);
        molt.pourOnMelt(1, SOURCE, address(this), 100_000_000, MANIFEST);

        FakeRealmIngot local = new FakeRealmIngot(GENESIS);
        molt.bindIngot(address(local));
        vm.expectRevert(SystemaMoltenV2.IngotOnly.selector);
        molt.pourOnMelt(1, SOURCE, address(this), 100_000_000, MANIFEST);
    }

    function test_DeploymentShapeLeavesNoMoltenAdmin() public {
        SystemaCheckpointV2 checkpoint = new SystemaCheckpointV2(GENESIS);
        SystemaIngotV2 ingot = new SystemaIngotV2("https://example/", BEDROCK, checkpoint, molt);
        molt.bindIngot(address(ingot));
        molt.renounceOwnership();
        assertEq(molt.owner(), address(0));
        assertEq(molt.ingot(), address(ingot));
        assertEq(molt.totalSupply(), 0);
    }
}
