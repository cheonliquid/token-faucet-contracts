// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.30;

import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";

/// @notice A test network's stand-in for an outside coin. It has 18 decimals and mints a seed once to the seed holder
/// at creation, enough for the first liquidity of its pool with some to spare. After that only the faucet that created
/// it can mint, and that address never changes. It has no owner, burn or pause, because nothing that uses it needs
/// them.
contract TestToken is ERC20 {
    address public immutable faucet;

    error NotFaucet();

    constructor(string memory name_, string memory symbol_, address seedHolder, uint256 seed) ERC20(name_, symbol_) {
        faucet = msg.sender;
        if (seed > 0) _mint(seedHolder, seed);
    }

    function mint(address to, uint256 amount) external {
        if (msg.sender != faucet) revert NotFaucet();
        _mint(to, amount);
    }
}
