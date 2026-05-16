# DAEMONS V3 Technical Spec

This document is the public V3 contract specification. It intentionally omits prior deployment history and older implementation notes so the repository presents only the current DAEMONS V3 system.

## Product Model

DAEMONS V3 is an on-chain generative art system where every whole `DAEMON` token can correspond to a unique native ERC20 art object. Live native objects mutate through Uniswap v4 swap activity. A collector can wrap one native object into an ERC721 NFT to freeze its current corruption state, then burn additional live objects to unlock permanent upgrade states.

## Native ERC20 Objects

`DaemonToken` extends an ERC20 with native object accounting through the DMN registry. Whole-token balances and native object ownership are reconciled so a user cannot receive whole-token art entitlement without the corresponding object state.

Important behavior:

- pool buys mint native objects only through exact hook-authorized contexts;
- PoolManager returns without a mint context can only assign already-live objects from internal pool inventory;
- repeated fractional buys reconcile cumulatively once the wallet crosses a whole token boundary;
- fractional wallet transfers/sells that would change native object entitlement revert instead of silently burning or reminting art;
- sells into the DAEMON pool park live objects in internal pool inventory so later buys can reuse them without exceeding the `10,000` object cap;
- upgrade burns sacrifice live native objects, not wrapped backing objects;
- compact range ownership supports large buys without one storage write per object;
- each object has a stable ID, seed, mint block, trait word, and trait fingerprint.

## Hook Mutation

`DaemonHook` is the Uniswap v4 mutation surface. For DAEMON pools, swaps update pool-level corruption state using:

- swap direction;
- amount deltas;
- tick movement;
- block height;
- previous corruption state;
- pool ID.

The hook tracks state per pool, not per object. This keeps swaps cheap while allowing every live object to render against the latest mutation epoch.

## Mint Authorization

Native object minting requires a hook mint context that is:

- exact to the authorized DAEMON output amount;
- recipient-bound;
- same-block;
- single-use;
- tied to the active pool.

Contexts can accumulate for same-block router batching and can be partially consumed as the router settles pool-to-user transfers. Generic pool-manager transfers cannot mint objects without an authorized context. This closes the repeated-settlement class of failures where art could be minted from transfers that were not real DAEMON-output swaps.

## Trait Derivation

Traits are deterministic and stable for each object. Hook corruption mutates render-time body pixels, not the stored base trait data. V3 seals collection trait entropy on the first real swap, using the pool corruption state rather than the earlier liquidity-add transaction. The initial `10,000`-object schedule is deterministic and no-duplicate while staying range-mint friendly for launch gas.

Base traits:

- `Background`
- `Type`
- `Eyes`
- `Mouth`
- `Corruption`
- `Face Color`
- optional `Signal`
- optional mono mode
- optional `Corruption Intensity`

Rare rules:

- signal presence is rare in aggregate and distributed across every current PSD signal layer;
- laser eyes are rare;
- ghosty mouth is rare;
- overdrive corruption appears at roughly one percent;
- buys can mint at most `100` whole-object outputs per swap; larger outputs revert before object assignment so the system does not silently miss 1:1 art backing.
- historical native object IDs are capped at `10,000`; sold pool-inventory objects are reassigned before any new IDs are minted, and the trait schedule does not roll past the collection cap.

## Renderer

The renderer emits fully on-chain JSON and SVG. The SVG is a true `24x24` pixel grid with no padding.

Rendering rules:

- PSD-derived background colors are preserved;
- body corruption affects only the Type/body layer;
- light-background rare outputs invert the body/corruption color to `#f0f0f0` for a ghostly light-on-light render;
- corruption never introduces unrelated colors;
- added corruption pixels use the current body color;
- eyes and mouth preserve PSD-derived multi-tone pixel detail;
- mono eyes preserve grayscale beam shading with the brightest monoeye tone normalized to pure white;
- the `squiggle`, `flame`, and `water` signal layers preserve exact PSD-authored colors and are never palette-shifted, including in mono mode;
- mono mouths render pure white;
- mono `10x` Aura renders white.

Supported corruption algorithms:

- `Displacement`
- `Dropout`
- `Smear`
- `Scanline`
- `Static`
- `Echo`
- `Polymorph`

The renderer includes a minimum visible body-corruption fallback so base `1x` art does not appear accidentally clean. Standard `Dropout` should stay comparatively restrained; highly destructive dropout belongs in rare overdrive. `Echo`, `Smear`, and `Polymorph` should produce clearly perceptible body changes in ordinary mode. Each corruption family has deterministic sub-variants so the same named mode does not always use the same row cadence or shape logic. `Polymorph` uses strong edge-attached silhouette protrusions/notches and neighbor-row bleed instead of source-row replacement. Rare overdrive turns the assigned corruption mode up heavily for visual range, but `5x` sanitization removes it.

## Metadata

Live ERC20 object metadata comes from `DaemonToken.objectURI(objectId)`. Wrapped NFT metadata comes from `DaemonItemNFT.tokenURI(tokenId)`.

Live metadata exposes:

- render mode;
- object ID;
- mint block;
- stable base traits;
- current corruption;
- corruption epoch;
- upgrade tier;
- backing/redeemable token accounting.

Wrapped metadata preserves the original mint block and frozen corruption snapshot. Upgraded wrapped metadata exposes:

- `Corruption: Sanitized` for `5x` and `10x`;
- `Aura: On` for `10x`;
- `Aura Color` when applicable; Aura Color derives from Face Color and is not an independent hidden trait;
- `animation_url` for `10x`.

`DaemonToken.tokenURI()` returns ERC20-level token metadata with an on-chain token icon. This is canonical project metadata, but wallets and scanners may still rely on their own logo/indexing systems.

## Wrapper

`DaemonItemNFT` wraps one native object into one ERC721 where `tokenId == objectId`.

V3 supports a single atomic `wrap(objectId)` flow. The wrapper transfers the native object directly into itself, stores the frozen claim, and mints the ERC721 in the same transaction. The older per-object escrow request path was removed before mainnet to reduce deployed surfaces and wrapper state transitions.

Ordinary ERC20 allowance does not authorize a spender to choose and transfer a specific native object, and Solady's default Permit2 infinite allowance is disabled. Object-specific wrapper movement is limited to the trusted wrapper/upgrade-burner path, and user wallets call the wrapper directly for wrap and upgrade actions. Protected project contracts such as the wrapper, hook, renderer, and token cannot receive accidental direct ERC20/native-object transfers outside the trusted wrapper path. The ERC721 wrapper enforces the same `10,000` collection cap as the native object registry.

The wrapper implements ERC4906 metadata update events and ERC2981 royalty signaling. It emits `MetadataUpdate(tokenId)` after upgrade transactions that change metadata. Redeem is owner-only; ERC721 transfer approvals do not authorize destructive unwraps.

## Upgrade Ladder

- `1x`: freeze one live object as an ERC721.
- `5x`: burn four extra live objects to sanitize body corruption.
- `10x`: burn nine extra live objects total to add Aura and animated media.

Upgrade burns never increase redeemable backing. Redeem always returns only the one escrowed backing object and one whole token. Sacrificed upgrade objects remain permanently retired.

## Royalties

V3 signals one percent NFT royalties through ERC2981. It does not use royalty-enforcing transfer validators by default, because transfer restrictions reduce marketplace and wallet composability.

## Launch Taxes

V3 taxes use ETH-side Uniswap v4 hook return deltas.

Launch config:

- base buy tax: `100 bps`;
- base sell tax: `100 bps`;
- buy launch tax: `3000 bps`;
- buy decay: `100 bps` every `2` blocks;
- sell tax remains `100 bps`;
- effective buy tax reaches `100 bps` at `launchBlock + 58`;
- max whole-object buy output per swap: `100`;
- required pool shape: ETH as `currency0`, DAEMON as `currency1`, `0` LP fee, and `60` tick spacing;
- post-launch DAEMON liquidity additions are rejected;
- exact-output swaps are blocked;
- price-limited partial-fill swaps are blocked on the taxed hook path;
- DAEMON swap `hookData` must be exactly `abi.encode(address recipient)` and decode to a nonzero recipient;
- no whitelist/exemption path is present.

The hook locks to the first canonical DAEMON/ETH pool and rejects non-ETH DAEMON pools. Launch fees accrue inside the hook and are claimed later through `claimLaunchFees()`, so swaps do not depend on the fee recipient accepting ETH during the callback. The hook has no owner, no mutable launch-fee configuration, no mutable mutation-policy setter, no refund reservoir, no negative effective tax, and no admin sweep. DAEMON token wiring is completed during deployment and the deploy script renounces token ownership after setting the hook, random seed provider, renderer, and upgrade burner.

## Acceptance Criteria

V3 is considered locally ready when:

- `forge build` passes;
- `forge test -vv` passes;
- `forge build --sizes --skip script` shows product contracts under EIP-170;
- tests prove hook-authorized object minting and generic-transfer rejection;
- tests prove canonical ETH pool enforcement, strict hookData recipient decoding, no partial-fill tax path, and pull-based fee accrual;
- tests prove pool-inventory reassignment preserves object backing after post-cap sells/buys;
- tests prove fractional pool-buy reconciliation and rejection of dust transfers/sells that would churn objects;
- tests prove ERC20 allowance cannot transfer a specific native object;
- tests prove same-block batched mint contexts;
- tests prove bounded large-buy range minting and rejection above the `100`-object cap;
- tests prove the `10,000` native object cap;
- tests prove stable no-duplicate trait fingerprints and retired burned fingerprints;
- tests prove `objectURI` mutates after hook epoch changes while stable traits remain stable;
- tests prove ERC721 wrapping freezes metadata across later swaps;
- tests prove `5x` and `10x` upgrade metadata traits;
- tests prove ERC4906 and ERC2981 support;
- a local 5,000-object preview confirms every corruption mode has visible body delta and overdrive appears at roughly one percent.
