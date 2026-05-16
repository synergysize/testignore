# DAEMONS V3 Architecture

DAEMONS V3 is a native ERC20 object system with a Uniswap v4 hook and an ERC721 wrapper. A whole `DAEMON` token can correspond to one native art object. Live native objects mutate when the hook records new pool-level corruption state. Wrapped ERC721s freeze one object's current state so the art can be listed as an NFT.

## Contract Map

- `src/project/contracts/daemons/DaemonToken.sol`: ERC20 plus native object reconciliation, compact range minting, object provenance, live `objectURI`, token-level `tokenURI`, and upgrade-sacrifice entrypoints.
- `src/project/contracts/dmn/Dmn.sol`: native object registry. It tracks ownership by object ID and supports compact owned ID ranges for large buys.
- `src/project/contracts/token/DmnToken.sol`: ERC20/object synchronization base used by `DaemonToken`.
- `src/project/contracts/daemons/DaemonHook.sol`: Uniswap v4 hook. It locks the canonical DAEMON/ETH pool, starts the token/pool relationship, records corruption state, authorizes mint contexts, and collects fixed ETH-side taxes through hook return deltas.
- `src/project/contracts/daemons/DaemonRenderer.sol`: on-chain metadata and SVG renderer for live ERC20 objects and frozen ERC721 claims.
- `src/project/contracts/daemons/DaemonArtData.sol`: linked on-chain art-data library generated from the canonical DAEMONS PSD.
- `src/project/contracts/daemons/DaemonCorruption.sol`: linked body-corruption library for `Displacement`, `Dropout`, `Smear`, `Scanline`, `Static`, `Echo`, `Polymorph`, minimum visible corruption, and rare overdrive.
- `src/project/contracts/daemons/DaemonTraits.sol`: deterministic trait derivation and trait fingerprinting.
- `src/project/contracts/daemons/DaemonItemNFT.sol`: ERC721 wrapper, atomic `wrap(objectId)`, frozen claim snapshots, ERC4906 metadata updates, ERC2981 royalty signal, `contractURI`, upgrade ladder, and redeem.
- `src/project/contracts/daemons/DaemonHookFactory.sol`: CREATE2 helper for deploying a hook at an address with the required Uniswap v4 permission bits.

## Core Invariants

- Every whole `DAEMON` owed to a wallet can be reconciled to one native object.
- A wrapped ERC721 is backed by exactly one native object and exactly one whole `DAEMON`.
- `DaemonItemNFT.tokenId` equals the native object ID.
- Wrapping freezes seed, stable traits, mint block, pool ID, corruption state, and corruption epoch.
- Later swaps mutate live ERC20 `objectURI` output but do not mutate frozen ERC721 `tokenURI`.
- Upgrade burns sacrifice live ERC20-native objects; escrowed wrapper backing is not selectable for upgrade burns.
- Redeem burns the ERC721 and returns exactly one backed native object plus one whole token, regardless of upgrade tier.
- Upgrade-burned or otherwise sacrificed object trait fingerprints stay retired.
- AMM-sold native objects are parked in internal pool inventory and can be reassigned to later PoolManager returns/buys before minting new IDs.
- Native object IDs are capped at `10,000`; the ERC721 wrapper enforces the same cap.
- ERC20 allowance does not authorize selection or transfer of a specific native object.
- Fractional transfers/sells that would change whole-object entitlement revert instead of dust-burning or dust-reminting art.

## Security Shape

The V3 mainnet candidate removes the obsolete request/finalize/cancel wrapper path and deploys no per-object escrow helper. Wrapping is one transaction: the wrapper transfers the selected native object into itself, stores the frozen claim, and mints `tokenId == objectId`.

The hook has no owner and no post-deploy fee-policy setter. The DAEMON token address and launch fee recipient are constructor-bound, while launch tax constants are fixed in bytecode. The deploy script performs the required token wiring, then renounces token ownership so `setHook`, `setRenderer`, `setRandomSeedProvider`, and `setUpgradeBurner` cannot be changed after deployment.

The hook rejects non-ETH DAEMON pools and rejects DAEMON/ETH pools that do not match the launch key shape: ETH as `currency0`, DAEMON as `currency1`, `0` LP fee, and `60` tick spacing. ETH fees accrue inside the hook and are claimed later by `claimLaunchFees()`, so swap execution does not depend on the fee recipient accepting ETH during a hook callback.

## Object Minting

`DaemonHook` registers same-block mint contexts before the pool transfers output tokens to a buyer. `DaemonToken` can accumulate same-block contexts for router batching and partially consume them as pool-to-user transfers settle. Generic pool-manager transfers cannot mint new art without an authorized context; they can only assign already-live objects from pool inventory when such inventory exists. The hook rejects DAEMON-output swaps that would mint more than `100` whole objects, making oversize buys fail explicitly while keeping launch-bundle buys predictable.

Bounded large buys assign compact native object ID ranges instead of writing every object record one-by-one. Individual IDs are materialized when a user wraps, transfers, or sacrifices a specific object. This keeps launch buys gas-bounded while preserving the one whole token to one native object invariant.

Pool-origin fractional buys can accumulate toward a whole token and mint once the wallet crosses a whole-token boundary. Wallet-origin fractional transfers or sells that would change object entitlement revert; this prevents one-wei sell/buy churn from burning and reminting art at dust cost. Whole-object sells into the DAEMON pool store the sold native objects in token-owned inventory so later buyers can receive existing object IDs after the historical object cap is reached.

## Trait Schedule

Traits are stable for each object ID. Hook corruption changes render-time body output, not the stored base trait data. V3 seals trait entropy on the first real swap using the first corruption state, not the liquidity-add transaction. The `10,000`-object trait schedule is no-duplicate and remains compatible with compact range mints; native object IDs cannot exceed `10,000`, pool inventory reuses sold live objects, and upgrade burns record retired fingerprints in `deadTraitFingerprint`.

Stable traits include:

- `Background`
- `Type`
- `Eyes`
- `Mouth`
- `Corruption`
- `Face Color`
- optional `Signal`
- optional mono mode
- optional rare `Corruption Intensity: Overdrive`

Rare overrides in V3:

- signals are optional and rare in aggregate, distributed across all PSD signal layers;
- laser eyes are rare;
- ghosty mouth is rare;
- overdrive corruption is rare at roughly one percent.

## Rendering

The renderer emits true `24x24` SVG with no padding and `shape-rendering='crispEdges'`. Background colors preserve the PSD-derived two-tone rows. Body corruption mutates only the `Type` layer and uses the body color when adding pixels. Normal body/corruption color is `#0f0f0f`; light-background rare outputs invert it to `#f0f0f0` for a ghostly light-on-light render. Standard `Dropout` is restrained while rare overdrive carries the destructive cases; `Echo`, `Smear`, and `Polymorph` are tuned to be visibly perceptible in ordinary mode. Each corruption family has deterministic sub-variants; `Polymorph` specifically uses strong edge-attached silhouette protrusions/notches and neighbor-row bleed instead of source-row replacement. Eyes and mouth preserve PSD-derived multi-tone detail. Monochrome eyes preserve grayscale tone masks, including shaded laser beams, with the brightest monoeye tone normalized to pure white. The `squiggle`, `flame`, and `water` signal layers use exact PSD-authored colors and are never palette-shifted, including in mono mode.

Live ERC20 metadata uses `objectURI(objectId)` and reads the current hook corruption state. Wrapped ERC721 metadata uses `tokenURI(tokenId)` and reads the frozen wrapper claim.

## Upgrade Tiers

- `1x`: wrapped still, backed 1:1, frozen at wrap time.
- `5x`: burns four extra live `DAEMON` objects, exposes `Corruption: Sanitized`, and renders the body pixel-perfect.
- `10x`: burns nine extra live `DAEMON` objects total, keeps the sanitized body, exposes `Aura: On`, adds Aura, and exposes animated media through `animation_url`.

## Hook Taxes

V3 uses Uniswap v4 hook return deltas to collect taxes in ETH. It does not use a generic ERC20 transfer tax and does not use a dynamic LP fee override.

The intended launch config is:

- base buy tax: `1%`
- base sell tax: `1%`
- buy-side launch tax: starts at `30%`
- decay: `1%` every two blocks down to `1%`
- sell tax stays `1%`
- exact-output swaps are blocked
- price-limited partial-fill swaps are blocked on the taxed path
- DAEMON-output swaps are capped at `100` whole objects
- the hook only accepts the launch pool shape: ETH as `currency0`, DAEMON as `currency1`, `0` LP fee, and `60` tick spacing
- no launch whitelist path
- collected ETH accrues in the hook and is claimable by `launchFeeRecipient`

There is no refund reservoir, negative effective tax, admin sweep, or inscribed-wallet bypass path in the DAEMONS hook.

The DAEMON/ETH pool should use `0` LP fee so the hook tax is the explicit fee surface.

## Deployment Readiness

V3 is locally verified and ready for Sepolia deployment preparation. Actual broadcast still requires explicit confirmation of:

- chain ID `11155111`;
- signer address;
- signer funding;
- exact deploy script/action.

Current local verification commands:

```bash
forge build
forge test -vv
forge build --sizes --skip script
```
