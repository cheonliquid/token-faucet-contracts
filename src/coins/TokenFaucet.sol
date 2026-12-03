// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.30;

import {Governed} from "../Governed.sol";
import {TestToken} from "./TestToken.sol";

interface IPoolOfToken {
    function poolOf(address token) external view returns (address);
}

interface IPoolSharesOf {
    function totalShares() external view returns (uint256);
}

/// @notice The only minter of a test network's tokens. It creates the tokens in its constructor, so their addresses
/// are not predicted and a failed creation cannot shift a fixed list. It mints them only when the faucet service's key
/// asks, within a daily cap set per token, and only after the token's pool holds liquidity. A pool's first liquidity
/// therefore comes from the seed holder, the token's only other holder, and faucet tokens never set a pool's first
/// price.
///
/// The cap works as a bucket of half the cap that refills by half the cap a day, so no 24 hours ever see more than the
/// cap (a simple daily counter would allow two caps around midnight). Free tokens sold into a pool, or a stolen service
/// key, can take at most one cap a day. The timelock replaces the key, and the guardian can stop minting for a while.
contract TokenFaucet is Governed {
    struct Coin {
        string name;
        string symbol;
        uint256 seed;
        uint256 cap;
    }

    IPoolOfToken public immutable pools;
    address public dripper;
    address[] internal _tokens;
    mapping(address => uint256) public capOf;
    mapping(address => uint256) public recent;
    mapping(address => uint64) public recentAt;

    error NotDripper();
    error UnknownToken();
    error NotSeeded();
    error OverCap(uint256 wanted, uint256 bucket);
    error BadCoin();

    event TokenMade(address indexed token, string symbol, uint256 seed, uint256 cap);
    event Dripped(address indexed token, address indexed to, uint256 amount);
    event DripperSet(address dripper);

    /// Who the faucet answers to and mints for. They come as one struct because separate arguments would not fit on
    /// the stack when decoded.
    struct Roles {
        address timelock;
        address guardian;
        IPoolOfToken pools;
        address dripper;
        address seedHolder;
    }

    constructor(Roles memory roles, Coin[] memory coins) Governed(roles.timelock, roles.guardian) {
        if (address(roles.pools).code.length == 0 || roles.dripper == address(0) || roles.seedHolder == address(0)) {
            revert ZeroAddress();
        }
        pools = roles.pools;
        dripper = roles.dripper;
        address seedHolder = roles.seedHolder;
        address dripper_ = roles.dripper;
        for (uint256 i = 0; i < coins.length; i++) {
            if (coins[i].cap < 2) revert BadCoin();
            address token = address(new TestToken(coins[i].name, coins[i].symbol, seedHolder, coins[i].seed));
            _tokens.push(token);
            capOf[token] = coins[i].cap;
            emit TokenMade(token, coins[i].symbol, coins[i].seed, coins[i].cap);
        }
        emit DripperSet(dripper_);
    }

    /// @notice Called by the faucet service's key: mints `amount` of `token` to `to`, within the token's cap and only
    /// once its pool is seeded.
    function drip(address token, address to, uint256 amount) external whenNotPaused whenNotShutDown {
        if (msg.sender != dripper) revert NotDripper();
        uint256 cap = capOf[token];
        if (cap == 0) revert UnknownToken();
        if (!_seeded(token)) revert NotSeeded();
        uint256 bucket = cap / 2;
        uint256 used = _recentNow(token, bucket) + amount;
        if (used > bucket) revert OverCap(used, bucket);
        recent[token] = used;
        recentAt[token] = uint64(block.timestamp);
        TestToken(token).mint(to, amount);
        emit Dripped(token, to, amount);
    }

    /// @notice How much of `token` may be minted now (0 before its pool is seeded).
    function left(address token) external view returns (uint256) {
        uint256 cap = capOf[token];
        if (cap == 0 || paused() || shutdown || !_seeded(token)) return 0;
        uint256 bucket = cap / 2;
        uint256 used = _recentNow(token, bucket);
        return used >= bucket ? 0 : bucket - used;
    }

    function setDripper(address dripper_) external onlyTimelock {
        if (dripper_ == address(0)) revert ZeroAddress();
        dripper = dripper_;
        emit DripperSet(dripper_);
    }

    function count() external view returns (uint256) {
        return _tokens.length;
    }

    function tokenAt(uint256 index) external view returns (address) {
        return _tokens[index];
    }

    // Recent mints, draining evenly by `bucket` (half the cap) per day since the last mint.
    function _recentNow(address token, uint256 bucket) private view returns (uint256) {
        uint256 drained = bucket * (block.timestamp - recentAt[token]) / 1 days;
        uint256 r = recent[token];
        return r > drained ? r - drained : 0;
    }

    // Whether the token's pool exists and holds liquidity. The pool is expected to lock its first shares, so the count
    // never returns to zero.
    function _seeded(address token) private view returns (bool) {
        address pool = pools.poolOf(token);
        if (pool == address(0) || pool.code.length == 0) return false;
        try IPoolSharesOf(pool).totalShares() returns (uint256 shares) {
            return shares > 0;
        } catch {
            return false;
        }
    }
}
