# DAEMONS

DAEMONS is an Ethereum smart-contract art experiment built around a native ERC20 object model, Uniswap v4 hooks, and an ERC721 wrapper.

The V3 contract surface is the only public source surface in this repo. It implements:

- one whole `DAEMON` token to one native on-chain art object;
- live ERC20 `objectURI(objectId)` metadata that mutates from Uniswap v4 hook state;
- ERC721 wrapping that freezes the current corruption state;
- burn upgrades for `5x` and `10x` metadata/art tiers;
- on-chain `24x24` SVG rendering from packed DAEMONS trait data;
- ETH-side Uniswap v4 hook taxes;
- marketplace metadata refresh and royalty signaling.

This repository intentionally tracks only the smart contracts, deterministic dependency snapshots, tests, tracked Solidity deploy/smoke scripts, V3 public documentation, and the historical V2 Sepolia on-chain reference. Local agent context, generated art batches, deployment logs, local helper scripts, archives, and website source are not part of this contracts repo.

## Repository Surface

- `src/project/contracts/daemons/`: DAEMONS V3 product contracts.
- `src/project/contracts/dmn/`: native object registry used by the token.
- `src/project/contracts/token/DmnToken.sol`: ERC20/object synchronization base.
- `src/project/contracts/library/`: small generic interfaces/helpers still required by V3.
- `src/npm/`: pinned dependency snapshots for deterministic Foundry builds.
- `script/`: tracked V3 Sepolia deploy and smoke scripts for auditable launch testing.
- `test/DaemonV3.t.sol`: V3 behavior and invariant tests.
- `docs/`: V3 architecture/spec/readiness docs plus the historical V2 Sepolia on-chain reference.

## Build And Test

Run from the repo root:

```bash
forge build
forge test -vv
forge build --sizes --skip script
```

Latest V3 verification on 2026-05-16: `forge build` passes, `forge test -vv` passes `52/52`, and every product contract is below the EIP-170 runtime size limit.

## Deployment Status

V3 is local and ready for Sepolia deployment preparation. No V3 broadcast should be run without explicit confirmation of target chain, signer, funding, and exact action.

For the previous V2 Sepolia deployment addresses, transaction hashes, and live `objectURI`/wrap proof, see [docs/V2_ONCHAIN_REFERENCE.md](docs/V2_ONCHAIN_REFERENCE.md).
