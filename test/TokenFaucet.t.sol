// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.30;

import {Test} from "forge-std/Test.sol";
import {TokenFaucet, IPoolOfToken} from "../src/coins/TokenFaucet.sol";
import {TestToken} from "../src/coins/TestToken.sol";
import {Governed} from "../src/Governed.sol";

/// Stands in for a pool: it only counts shares.
contract Pool {
    uint256 public totalShares;

    function add(uint256 shares) external {
        totalShares += shares;
    }
}

/// Stands in for the pool registry the faucet asks: at most one pool per token.
contract Pools {
    mapping(address => address) public poolOf;

    function create(address token) external returns (address pool) {
        pool = address(new Pool());
        poolOf[token] = pool;
    }
}

contract TokenFaucetTest is Test {
    Pools internal pools;
    TokenFaucet internal faucet;
    TestToken internal tbtc;
    address internal timelock = makeAddr("timelock");
    address internal guardian = makeAddr("guardian");
    address internal seeder = makeAddr("seeder");
    address internal dripper = makeAddr("dripper");
    address internal member = makeAddr("member");

    uint256 internal constant BTC_SEED = 400 ether; // tokens of 18 decimals
    uint256 internal constant BTC_CAP = 2 ether;
    uint256 internal constant ETH_SEED = 10_000 ether;
    uint256 internal constant ETH_CAP = 60 ether;

    function setUp() public {
        vm.warp(1_800_000_000);
        pools = new Pools();
        TokenFaucet.Coin[] memory coins = new TokenFaucet.Coin[](2);
        coins[0] = TokenFaucet.Coin({name: "Test BTC", symbol: "tBTC", seed: BTC_SEED, cap: BTC_CAP});
        coins[1] = TokenFaucet.Coin({name: "Test ETH", symbol: "tETH", seed: ETH_SEED, cap: ETH_CAP});
        faucet = new TokenFaucet(roles(), coins);
        tbtc = TestToken(faucet.tokenAt(0));
    }

    function roles() internal view returns (TokenFaucet.Roles memory r) {
        r.timelock = timelock;
        r.guardian = guardian;
        r.pools = IPoolOfToken(address(pools));
        r.dripper = dripper;
        r.seedHolder = seeder;
    }

    /// Gives the token a pool if it has none, then puts shares in the pool.
    function seed(TestToken token) internal {
        address made = pools.poolOf(address(token));
        Pool pool = Pool(made == address(0) ? pools.create(address(token)) : made);
        pool.add(1);
    }

    function test_the_faucet_made_the_tokens_with_their_seed_and_only_it_mints() public {
        assertEq(faucet.count(), 2);
        assertEq(tbtc.symbol(), "tBTC");
        assertEq(tbtc.decimals(), 18);
        assertEq(tbtc.balanceOf(seeder), BTC_SEED);
        assertEq(tbtc.faucet(), address(faucet));
        assertEq(faucet.capOf(address(tbtc)), BTC_CAP);
        vm.expectRevert(TestToken.NotFaucet.selector);
        tbtc.mint(member, 1);
    }

    function test_no_drip_before_the_tokens_pool_holds_its_first_liquidity() public {
        vm.prank(dripper);
        vm.expectRevert(TokenFaucet.NotSeeded.selector); // no pool
        faucet.drip(address(tbtc), member, 0.1 ether);
        assertEq(faucet.left(address(tbtc)), 0);
        pools.create(address(tbtc)); // a pool, empty
        vm.prank(dripper);
        vm.expectRevert(TokenFaucet.NotSeeded.selector);
        faucet.drip(address(tbtc), member, 0.1 ether);
        seed(tbtc);
        assertEq(faucet.left(address(tbtc)), BTC_CAP / 2);
        vm.prank(dripper);
        faucet.drip(address(tbtc), member, 0.1 ether);
        assertEq(tbtc.balanceOf(member), 0.1 ether);
    }

    function test_the_faucet_counts_half_its_cap_refilled_by_half_a_day_so_no_day_sees_more_than_the_cap() public {
        seed(tbtc);
        vm.startPrank(dripper);
        faucet.drip(address(tbtc), member, BTC_CAP / 2);
        vm.expectRevert(abi.encodeWithSelector(TokenFaucet.OverCap.selector, BTC_CAP / 2 + 1, BTC_CAP / 2));
        faucet.drip(address(tbtc), member, 1);
        vm.warp(block.timestamp + 12 hours);
        faucet.drip(address(tbtc), member, BTC_CAP / 4); // a quarter refilled
        vm.expectRevert();
        faucet.drip(address(tbtc), member, 1);
        vm.stopPrank();
        // In the 24 hours since the first drip: half the cap, then a quarter, so under the cap.
        assertLe(tbtc.balanceOf(member), BTC_CAP);
        assertEq(faucet.left(address(tbtc)), 0);
    }

    function test_only_the_dripper_drips_the_timelock_replaces_it_and_the_guardian_stops_it() public {
        seed(tbtc);
        vm.expectRevert(TokenFaucet.NotDripper.selector);
        faucet.drip(address(tbtc), member, 1);
        vm.prank(dripper);
        vm.expectRevert(TokenFaucet.UnknownToken.selector);
        faucet.drip(address(pools), member, 1);
        vm.prank(guardian);
        faucet.guardianPause();
        vm.prank(dripper);
        vm.expectRevert(Governed.IsPaused.selector);
        faucet.drip(address(tbtc), member, 1);
        address next = makeAddr("next");
        vm.prank(timelock);
        faucet.setDripper(next);
        vm.warp(block.timestamp + 3 days);
        vm.prank(next);
        faucet.drip(address(tbtc), member, 1);
    }

    function test_making_ten_tokens_fits_a_block() public {
        TokenFaucet.Coin[] memory coins = new TokenFaucet.Coin[](10);
        for (uint256 i = 0; i < 10; i++) {
            coins[i] = TokenFaucet.Coin({name: "Test X", symbol: "tX", seed: 1_000 ether, cap: 10 ether});
        }
        uint256 g = gasleft();
        new TokenFaucet(roles(), coins);
        uint256 tokensGas = g - gasleft();
        assertLt(tokensGas, 25_000_000, "ten tokens in one block");
    }
}
