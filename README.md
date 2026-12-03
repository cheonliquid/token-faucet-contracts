# token-faucet-contracts

Solidity contracts that create test tokens on an EVM test network and mint them for a faucet service, within a daily
cap per token. They were written for the CHEON:LIQUID test network, where the `evm-testnet-faucet` service holds the
key that asks for drips.

## Contracts

`src/coins/TokenFaucet.sol` creates its tokens in the constructor and is their only minter.

- Only the dripper address may call `drip(token, to, amount)`.
- Each token has a daily cap. The faucet counts it as a bucket of half the cap that refills by half the cap a day, so
  no 24 hours ever see more than the cap. A drip past the bucket reverts with `OverCap(wanted, bucket)`.
- A token can be dripped only after its pool holds liquidity. Until then `drip` reverts with `NotSeeded()`. The first
  liquidity of a pool therefore comes from the seed holder, and faucet tokens never set a pool's first price.
- `left(token)` returns how much may be minted now: 0 while the token is not seeded, while the contract is stopped or
  after a shutdown.
- `count()` and `tokenAt(i)` list the tokens, and `capOf(token)` gives a token's cap.
- The timelock can replace the dripper with `setDripper`.

`src/coins/TestToken.sol` is an ERC-20 with 18 decimals. It mints a seed to the seed holder when it is created, and
after that only the faucet that created it can mint. It has no owner, burn or pause.

`src/Governed.sol` is the base TokenFaucet inherits:

- a timelock, fixed at construction, that changes settings;
- a guardian, replaceable by the timelock, that can stop the contract for 3 days;
- a permanent shutdown that the timelock can declare.

Every stop ends by itself. After any stop ends, the guardian has to wait 7 days before it can stop the contract again.
A stop started by the timelock lasts at most 30 days from when it began, however often its end is moved, and the
timelock has to wait 7 days after one ends before it starts another. `pauseEnded` records when the latest stop ended or
will end.

## What TokenFaucet needs from outside

The pool registry and the pools are not in this repository. TokenFaucet expects:

- a registry with `poolOf(address token) returns (address)`, passed to the constructor (it reverts if that address has
  no code);
- pools that answer `totalShares() returns (uint256)` and lock their first shares, so the count never returns to zero.
  A token with no pool, a pool with no shares or a pool that does not answer all count as not seeded.

The constructor takes `Roles {timelock, guardian, pools, dripper, seedHolder}` and a list of
`Coin {name, symbol, seed, cap}`. Each cap must be at least 2.

## Building and testing

```sh
./deps.sh      # fetches OpenZeppelin Contracts v5.7.0 and forge-std v1.17.0 at pinned commits into lib/
forge build
forge test
```

The settings are Solidity 0.8.30, EVM version shanghai, optimizer on with 200 runs. The tests use small stand-ins for
the registry and the pools.
