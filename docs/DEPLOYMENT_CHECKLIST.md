# DAEMONS V3 Deployment Checklist

This is the auditable deployment checklist for the V3 contracts. It intentionally avoids secrets, local keystore paths, RPC URLs, and broadcast logs.

## Preflight

- Confirm target chain ID, PoolManager address, PoolManager bytecode/codehash, deployer address, and deployer funding.
- Run `forge fmt --check src/project/contracts test script`, `forge test -vv`, `forge build --sizes --skip script`, and `git diff --check`.
- Confirm product contract bytecode remains below EIP-170.
- Confirm the deploy script's `DaemonHookPermissions.REQUIRED_HOOK_FLAGS` matches `DaemonHook.getHookPermissions()` and does not include unused flags such as `AFTER_INITIALIZE_FLAG`.
- Confirm renderer library link references for `DaemonArtData` and `DaemonCorruption` are resolved by the Foundry dry run before any broadcast.
- Confirm the launch pool shape is exactly ETH/DAEMON with ETH as `currency0`, DAEMON as `currency1`, `fee = 0`, `tickSpacing = 60`, and `hooks = DaemonHook`.
- Confirm launch swaps are capped to at most `100` whole DAEMON output per swap.
- Confirm supported routers pass DAEMON swap `hookData` as exactly `abi.encode(address recipient)`.
- Confirm the exact initial ERC20 supply disposition before the first swap: amount added as liquidity and amount intentionally left immobile in the bootstrap account after the post-launch transfer lock.
- Run real Uniswap v4 PoolManager/router integration tests against the target PoolManager bytecode/codehash before mainnet.

## Deploy And Wire

- Deploy linked on-chain art libraries: `DaemonArtData` and `DaemonCorruption`.
- Deploy `DaemonRenderer` linked to both art libraries.
- Deploy `DaemonToken` with the deployer as initial owner/bootstrap supply holder.
- Deploy `DaemonHookFactory`.
- Deploy salt-mined `DaemonHook` with valid Uniswap v4 hook permission bits.
- Deploy `DaemonItemNFT` with `DaemonToken` and `DaemonRenderer`.
- Wire `DaemonToken`:
  - `setHook(DaemonHook)`
  - `setRandomSeedProvider(DaemonHook)`
  - `setRenderer(DaemonRenderer)`
  - `setUpgradeBurner(DaemonItemNFT, true)`
- Renounce `DaemonToken` ownership after wiring and before public trading.
- The deploy script must assert all wiring and renounce state before completing.

## Launch Pool

- Initialize only the canonical ETH/DAEMON pool.
- Add bootstrap DAEMON liquidity from the deployer. The deployer is the only objectless bootstrap account; PoolManager returns to the deployer are treated as bootstrap inventory return, not public art mints.
- After trading launches, the hook rejects new DAEMON liquidity additions so third-party LP positions cannot create unsupported objectless withdrawal paths.
- After trading launches, the bootstrap supply account cannot transfer remaining objectless ERC20 inventory.
- Public PoolManager-to-user DAEMON transfers must require a same-block hook mint context.
- PoolManager returns without a mint context may only assign already-live native objects from internal pool inventory.
- Public DAEMON swap paths must provide strict nonzero ABI-encoded recipient hookData.
- Bundle launch liquidity and intended early buys privately/atomically where possible; do not leave a public gap between pool activation and the intended first buys.

## Post-Deploy Assertions

- Every deployed address has bytecode.
- `DaemonToken.hook() == DaemonHook`.
- `DaemonToken.renderer() == DaemonRenderer`.
- `DaemonToken.randomSeedProvider() == DaemonHook`.
- `DaemonToken.owner() == address(0)` after renounce.
- `DaemonHook.daemonToken() == DaemonToken`.
- `DaemonHook.launchFeeRecipient()` is the intended treasury.
- `DaemonItemNFT.daemon() == DaemonToken`.
- `DaemonItemNFT.renderer() == DaemonRenderer`.
- `DaemonItemNFT.supportsInterface(0x49064906)` and `supportsInterface(0x2a55205a)`.
- Wrong fee, wrong tick spacing, wrong currency order, and non-canonical DAEMON pools revert.
- Malformed, omitted, zero, or overlong DAEMON swap hookData recipient payloads revert.
- Public ERC20 `transfer`/`transferFrom` to `address(0)` revert.
- Bootstrap account objectless transfers revert after `DaemonHook.launchBlock() != 0`.
- `DaemonToken.start()` reverts if `randomSeedProvider` is unset.
- Post-cap sell/buy flow reassigns sold pool-inventory objects instead of minting past `10,000`.
- Direct ETH sent to `DaemonHook` can be swept only to immutable `launchFeeRecipient` and only above `accruedLaunchFees`.

## Smoke Test

- Add liquidity.
- Execute a buy that outputs at least `1` DAEMON and verify:
  - buyer ERC20 balance increased;
  - buyer native object count increased 1:1 by whole-token entitlement;
  - `objectURI(objectId)` returns on-chain JSON/SVG;
  - `Mint Block` equals the original swap block;
  - hook corruption epoch/state changed.
- Execute a second swap and verify the live `objectURI` changes while base traits remain stable.
- Wrap one native object and verify:
  - ERC721 `tokenId == objectId`;
  - wrapper holds exactly one backing native object and one DAEMON;
  - ERC721 `tokenURI` is frozen across later swaps.
- Upgrade to `5x` and `10x`, verify burn counts, metadata tier attributes, ERC-4906 `MetadataUpdate`, and that redeem returns exactly the one backed object/token.
