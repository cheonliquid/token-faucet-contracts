// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.30;

/// @notice The base every governed contract shares: a timelock that may change it, a guardian that may stop it for a
/// while, and a shutdown the timelock may declare.
///
/// Every stop ends by itself. The guardian's ends after MAX_GUARDIAN_PAUSE, and the guardian may stop again only
/// GUARDIAN_COOLDOWN after the last stop by anyone ended. That keeps it from joining two of the timelock's stops into
/// one long stop, at the cost of leaving the guardian unable to act for a week after any stop. The timelock's stop
/// (which also waits out the timelock's own delay) ends at most MAX_TIMELOCK_PAUSE after it began, however often its
/// end is moved, and the timelock may start another only TIMELOCK_COOLDOWN after its last one ended. No key, the
/// timelock's included, can keep holders from leaving for good. The guardian has no vote in governance (it cannot
/// cancel timelock operations), and the timelock may replace it.
///
/// `pauseEnded` is when the latest stop ended or will end. A stop lifted early ends when it is lifted.
abstract contract Governed {
    uint64 public constant MAX_GUARDIAN_PAUSE = 3 days;
    uint64 public constant GUARDIAN_COOLDOWN = 7 days;
    uint64 public constant MAX_TIMELOCK_PAUSE = 30 days;
    uint64 public constant TIMELOCK_COOLDOWN = 7 days;

    address public immutable timelock;
    address public guardian;

    uint64 public pausedUntil;
    uint64 public pauseEnded;
    uint64 public timelockPauseStart;
    uint64 public timelockPauseEnd;
    bool public shutdown;

    error NotTimelock();
    error NotGuardian();
    error IsPaused();
    error IsShutDown();
    error GuardianCoolingDown();
    error PauseTooLong(uint64 until, uint64 latest);
    error TimelockCoolingDown();
    error ZeroAddress();

    event PausedUntil(uint64 until, address by);
    event ShutDown();
    event GuardianSet(address guardian);

    constructor(address timelock_, address guardian_) {
        if (timelock_ == address(0) || guardian_ == address(0)) revert ZeroAddress();
        timelock = timelock_;
        guardian = guardian_;
    }

    modifier onlyTimelock() {
        if (msg.sender != timelock) revert NotTimelock();
        _;
    }

    modifier whenNotPaused() {
        if (paused()) revert IsPaused();
        _;
    }

    modifier whenNotShutDown() {
        if (shutdown) revert IsShutDown();
        _;
    }

    function paused() public view returns (bool) {
        return block.timestamp < pausedUntil;
    }

    function guardianPause() external {
        if (msg.sender != guardian) revert NotGuardian();
        if (pauseEnded != 0 && block.timestamp < uint256(pauseEnded) + GUARDIAN_COOLDOWN) {
            revert GuardianCoolingDown();
        }
        uint64 until = uint64(block.timestamp) + MAX_GUARDIAN_PAUSE;
        if (until > pausedUntil) pausedUntil = until;
        if (pausedUntil > pauseEnded) pauseEnded = pausedUntil;
        emit PausedUntil(pausedUntil, msg.sender);
    }

    /// @notice The timelock starts a stop, moves its end (to at most MAX_TIMELOCK_PAUSE after it began), or lifts any
    /// stop by passing a time that is not after now. A new stop may start only TIMELOCK_COOLDOWN after the timelock's
    /// last one ended.
    function setPausedUntil(uint64 until) external onlyTimelock {
        uint64 nowTs = uint64(block.timestamp);
        if (until > nowTs) {
            if (timelockPauseEnd <= nowTs) {
                if (timelockPauseEnd != 0 && nowTs < uint256(timelockPauseEnd) + TIMELOCK_COOLDOWN) {
                    revert TimelockCoolingDown();
                }
                timelockPauseStart = nowTs;
            }
            uint64 latest = timelockPauseStart + MAX_TIMELOCK_PAUSE;
            if (until > latest) revert PauseTooLong(until, latest);
            timelockPauseEnd = until;
            pauseEnded = until;
        } else {
            if (paused()) pauseEnded = nowTs;
            if (timelockPauseEnd > nowTs) timelockPauseEnd = nowTs;
        }
        pausedUntil = until;
        emit PausedUntil(until, msg.sender);
    }

    function setGuardian(address guardian_) external onlyTimelock {
        if (guardian_ == address(0)) revert ZeroAddress();
        guardian = guardian_;
        emit GuardianSet(guardian_);
    }

    /// @notice Shuts the contract down for good. Each contract decides what it still allows afterwards; holders can
    /// always leave.
    function shutDown() external virtual onlyTimelock {
        shutdown = true;
        emit ShutDown();
    }
}
