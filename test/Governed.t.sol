// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.30;

import {Test} from "forge-std/Test.sol";
import {Governed} from "../src/Governed.sol";

/// The smallest governed contract: one action that a stop or a shutdown refuses.
contract Stoppable is Governed {
    uint256 public acts;

    constructor(address timelock_, address guardian_) Governed(timelock_, guardian_) {}

    function act() external whenNotPaused whenNotShutDown {
        acts++;
    }
}

contract GovernedTest is Test {
    Stoppable internal g;
    address internal timelock = makeAddr("timelock");
    address internal guardian = makeAddr("guardian");
    address internal alice = makeAddr("alice");

    function setUp() public {
        vm.warp(1_800_000_000);
        g = new Stoppable(timelock, guardian);
    }

    function actAs(address who) internal {
        vm.prank(who);
        g.act();
    }

    function test_guardianPauseEndsByItselfAndCannotBeRenewedUntilAWeekAfterItEnded() public {
        uint256 t0 = vm.getBlockTimestamp();
        vm.prank(guardian);
        g.guardianPause();
        vm.prank(alice);
        vm.expectRevert(Governed.IsPaused.selector);
        g.act();
        vm.warp(t0 + 3 days);
        actAs(alice);
        vm.warp(t0 + 10 days - 1);
        vm.prank(guardian);
        vm.expectRevert(Governed.GuardianCoolingDown.selector);
        g.guardianPause();
        vm.warp(t0 + 10 days);
        vm.prank(guardian);
        g.guardianPause();
        vm.prank(alice);
        vm.expectRevert(Governed.NotGuardian.selector);
        g.guardianPause();
    }

    function test_theGuardianCannotStopWithinAWeekOfAnyStopEnding() public {
        uint64 t0 = uint64(vm.getBlockTimestamp());
        vm.prank(timelock);
        g.setPausedUntil(t0 + 30 days);
        vm.warp(t0 + 32 days);
        vm.prank(guardian);
        vm.expectRevert(Governed.GuardianCoolingDown.selector);
        g.guardianPause();
        vm.warp(t0 + 37 days);
        vm.prank(guardian);
        g.guardianPause();
        // A stop the timelock lifts early ends when it is lifted, so the guardian waits a week from then.
        vm.prank(timelock);
        g.setPausedUntil(0);
        vm.warp(t0 + 44 days - 1);
        vm.prank(guardian);
        vm.expectRevert(Governed.GuardianCoolingDown.selector);
        g.guardianPause();
    }

    function test_theTimelocksStopIsBoundedAndCannotBeChained() public {
        uint64 t0 = uint64(vm.getBlockTimestamp());
        vm.startPrank(timelock);
        vm.expectRevert(abi.encodeWithSelector(Governed.PauseTooLong.selector, t0 + 31 days, t0 + 30 days));
        g.setPausedUntil(t0 + 31 days);
        g.setPausedUntil(t0 + 10 days);
        vm.warp(t0 + 9 days);
        // Moving the end still counts from when the stop began.
        vm.expectRevert(abi.encodeWithSelector(Governed.PauseTooLong.selector, t0 + 31 days, t0 + 30 days));
        g.setPausedUntil(t0 + 31 days);
        g.setPausedUntil(t0 + 30 days);
        vm.warp(t0 + 30 days);
        vm.expectRevert(Governed.TimelockCoolingDown.selector);
        g.setPausedUntil(t0 + 32 days);
        vm.warp(t0 + 37 days);
        g.setPausedUntil(t0 + 38 days);
        // Lifted early: the stop ends now.
        vm.warp(t0 + 37 days + 1 hours);
        g.setPausedUntil(0);
        vm.stopPrank();
        assertFalse(g.paused());
        assertEq(g.pauseEnded(), t0 + 37 days + 1 hours);
        actAs(alice);
    }
}
