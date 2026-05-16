# DAEMONS V2 Sepolia On-Chain Reference

Last checked: 2026-05-13.

This is a historical Sepolia reference for the DAEMONS V2 test deployment. V3 is the active contract candidate in this repository; this document preserves the public on-chain evidence from V2 for inspection and comparison.

## Network

- Chain: Ethereum Sepolia
- Chain ID: `11155111`
- Uniswap v4 PoolManager: `0xE03A1074c86CFeDd5C142C4F04F1a1536e203543`
- PoolSwapTest: `0x9B6b46e2c869aa39918Db7f52f5557FE577B6eEe`

## Contracts

- `DaemonArtData`: `0x5426bD8211ca36c4Ec03e9B23f7551204fBC9139`
- `DaemonRenderer`: `0x81FFe8842a17B8f40Fa4ceE2E3c5DedBA4CF6233`
- `DaemonToken`: `0x714f6E54Fe1419971AD938a1a56b3E2AF2634aCa`
- `DaemonHookFactory`: `0x455c9c853565B661210277c9B9c6Ff126a1867Ed`
- `DaemonHook`: `0xd90eeCAbb471279971Cf15fbAf6b7C1A9EDF44cC`
- `DaemonItemNFT`: `0xC5D15D8DE5bc40b121e4469b1E5dB11555DC7e65`
- Deployer/owner: `0x33DF7EBc0263CB65482FE928E0A395871310b87c`
- Buyer/test wallet: `0xF39221B3382879B35cE360344406937C21d1ee90`

## Verified Deployment State

- Every deployed V2 address had non-empty bytecode on Sepolia.
- Every deployment and wiring transaction below returned receipt status `0x1`.
- `DaemonToken.name()`: `DAEMON`
- `DaemonToken.symbol()`: `DAEMON`
- `DaemonToken.totalSupply()`: `10000e18`
- `DaemonToken.hook()`: `0xd90eeCAbb471279971Cf15fbAf6b7C1A9EDF44cC`
- `DaemonToken.renderer()`: `0x81FFe8842a17B8f40Fa4ceE2E3c5DedBA4CF6233`
- `DaemonToken.isStarted()`: `true`
- `DaemonToken.upgradeBurner(wrapper)`: `true`
- `DaemonItemNFT.name()`: `DAEMONS`
- `DaemonItemNFT.symbol()`: `DAEMON`
- `DaemonItemNFT.daemon()`: `0x714f6E54Fe1419971AD938a1a56b3E2AF2634aCa`
- `DaemonItemNFT.renderer()`: `0x81FFe8842a17B8f40Fa4ceE2E3c5DedBA4CF6233`
- `DaemonItemNFT.enabled()`: `true`
- `DaemonHook.poolManager()`: `0xE03A1074c86CFeDd5C142C4F04F1a1536e203543`
- `DaemonHook.daemonToken()`: `0x714f6E54Fe1419971AD938a1a56b3E2AF2634aCa`
- `DaemonHook.startableToken()`: `0x714f6E54Fe1419971AD938a1a56b3E2AF2634aCa`
- `DaemonHook.launchFeeRecipient()`: `0x33DF7EBc0263CB65482FE928E0A395871310b87c`
- `DaemonHook.launchFeesEnabled()`: `true`
- `DaemonHook.baseBuyTaxBps()`: `100`
- `DaemonHook.baseSellTaxBps()`: `100`
- `DaemonHook.sniperStartTaxBps()`: `9900`
- `DaemonHook.sniperDecayBpsPerBlock()`: `100`
- `DaemonHook.launchBlock()`: `10842697`
- `DaemonHook.launchFeeExempt(deployer)`: `true`
- `DaemonHook.launchFeeExempt(buyer)`: `false`
- `DaemonHook.mutationMode()`: `0` (`EverySwap`)
- `DaemonHook.mutationCadence()`: `1`
- `DaemonHook.magnitudeGate()`: `0`
- `DaemonHook.latestPoolId()`: `0xda574ef0317e2fcbc9205f5a77b4eebfcbab4c73f5aa45327be630fe36c4d6c8`

## Deployment Transactions

- `DaemonArtData` deploy: `0xf2f8326f17f53215c2091b7f0fc29896570c2a4e9fbea710f23686ed55ad9af4`
- `DaemonRenderer` deploy: `0xea6b247a9a8a76ccdc0d2adcada742b10a48a75f83f03e7f57448cfe7be3797f`
- `DaemonToken` deploy: `0xc7e63a12b251615a957a698de9bdaf359d999c4c4223884a0200227d32ee358c`
- `DaemonHookFactory` deploy: `0x0a73a209eff531433ca1cd21e89abccc11f67ac62e60a0dc2092c2676f26196a`
- `DaemonHook` CREATE2 deploy: `0xb8d476281b515554c5773a44ac0cfb89d010a7bbcaffff4376ee6a37a446bbe2`
- `DaemonItemNFT` deploy: `0x4e18d65c35fe6e2cf0541628137e3f23dff3669781bf07cd0e6cc242096211a8`
- `DaemonToken.setHook`: `0xf24b2280b922b6981d39d8c7e09fb02030d54fbb0f37cf453aa343d436dec389`
- `DaemonToken.setRandomSeedProvider`: `0xdc3018fdb60b33ff0e210a9b1fe27f78034b9f3901ac433e3e5690dc96f36860`
- `DaemonToken.setRenderer`: `0x2c70e718f9e4c492267c8078393cc9b615c51a1ace10943fefe1faad323b305f`
- `DaemonToken.setUpgradeBurner(wrapper,true)`: `0xc415bc8aadb70e6e247af141b958712345519d4cadea1e18cdfcd2099d3013fe`
- `DaemonHook.setToken`: `0x666aa9b1f85970ef894b1d6e879d8136b27cc9b0ca0257d1cc8d9045e23ea72a`
- `DaemonHook.setLaunchFeeConfig`: `0x064a16f62251c563dbd1a8c62c1b645e4ee5a86c10ef90e91ed8dc8db660b239`
- `DaemonHook.setLaunchFeeExempt(deployer,true)`: `0xbf6c7fbf8c46aa3e834d276a8493af000bf861cb6bf893728ba276a2d9b734a1`
- `DaemonItemNFT.setEnabled(true)`: `0x76ef8a7863c27efdc92aa35f6ec56c65496a5da7a0b7f3c7f8d8fd99c73dac66`

## Pool And First Buy Smoke

- Pool ID: `0xda574ef0317e2fcbc9205f5a77b4eebfcbab4c73f5aa45327be630fe36c4d6c8`
- LP token approval: `0xb976179a51b4dabbf299e6c2736e36af1a1a8680e658f450da219cfe6fe2f78e`
- Pool initialize: `0x942b3e142ed740c17cdd3e9de75d4ec3ee1ef56ea0e44656ed727f3f666aa961`
- Add liquidity: `0x7c1c55b2598184fe29cc9780aeee5cf62b37ffdc5c417cd2415d699b7e4f5c60`
- First V2 buy / object mint: `0x60adec67c22749a795af0116ae28671c5c6569efa9be97421ef62ae9164edc93`
- Receipt statuses: all four transactions returned status `0x1`.
- First buy block: `10842697`
- First buy amount in: `0.0011 ETH`
- First buy launch tax: `taxBps = 9900`, `ethFee = 0.001089 ETH`
- Buyer post-buy DAEMON balance: `1.099235260836105496`
- Buyer post-buy native object count: `1`
- Minted native object ID: `1`
- Object `#1` origin swap block: `10842697`
- Hook corruption epoch after first buy: `1`
- Hook corruption state after first buy: `0x0d28c69dea810215ff6938c963e433845543f383468da96c6d7b667bf0125805`
- `objectURI(1)` length: `25655`
- `objectURI(1)` metadata is a `data:application/json;base64` URI with an embedded `data:image/svg+xml;base64` image.
- Decoded SVG starts with a `viewBox='0 0 24 24'` and uses `shape-rendering='crispEdges'`.

Decoded object `#1` traits:

- `Render Mode`: `Live ERC20 Object`
- `Object ID`: `1`
- `Origin Swap Block`: `10842697`
- `Background`: `black`
- `Type`: `hitodama`
- `Eyes`: `tri`
- `Mouth`: `smirk`
- `Glitch Type`: `Dropout`
- `Face Color`: `Monochrome`
- `Corruption Epoch`: `1`
- `Accessory`: `halo`
- `Mono Mode`: `Yes`
- `Upgrade Tier`: `1x`
- `Backing Tokens`: `1`
- `Redeemable Tokens`: `1`
- `Tokens Burned For Upgrade`: `0`

## 100-Object Buy Smoke

- Buyer exact-input swap: `0xf4844b59c9f482bc10c043aba76ead54293434e7c57e8d3add210dfd0609d946`
- Receipt status: `0x1`
- Block: `10842823`
- Input: `0.00108 ETH`
- Base buy tax event: `taxBps = 100`, `ethFee = 0.0000108 ETH`
- Swap output: `100.012994911847870488 DAEMON`
- Buyer post-buy DAEMON balance: `101.112230172683975984`
- Buyer post-buy native object count: `101`
- Total native objects: `101`
- Minted native object range: `2` through `101`
- Object `#101` origin swap block: `10842823`
- Hook corruption epoch after buy: `2`
- Hook corruption state after buy: `0x3f9d4225b9b1ac34bf7d9d9c3cf408d830c4d4b129e88fb8e29b81f21c58eccc`
- `objectURI(101)` length: `23063`

## Tiny Mutation Swap

- Buyer exact-input swap: `0x92aca8c9f10e91253514dbe55f3b1eabbc541e10c126ccff85ee524496210a64`
- Receipt status: `0x1`
- Block: `10842869`
- Input: `0.00002 ETH`
- Base buy tax event: `taxBps = 100`, `ethFee = 0.0000002 ETH`
- Swap output: `1.732827971124579439 DAEMON`
- Buyer post-swap DAEMON balance: `102.845058143808555423`
- Buyer post-swap native object count: `102`
- Minted native object ID: `102`
- Object `#102` origin swap block: `10842869`
- Hook corruption epoch after swap: `3`
- Hook corruption state after swap: `0x12dd95bfb875e7a8f79fe94668af43cbcfad2dd41a02a4a19a1099a0a683fa14`
- Hook swap count after swap: `3`
- Hook last tick: `113789`
- Hook last tick delta: `-24`
- `objectURI(1)` hash at block `10842868`: `0x8526d6a39e76b2b766392e2c2612fcad7764821308fac8ec6ab567fe5bd1ef40`
- `objectURI(1)` hash at block `10842869`: `0x66a67415a1300a9c82c60b433fd35baf89be6d75a7a20b3772d0a29b74319c64`
- This proves live ERC20-native art changed after the hook epoch changed while object `#1` remained the same native object.

## Observed Wrap

- Transfer object `#35` from buyer to one-use escrow: `0xa6d10fcb3b95f3a9a62763e3540b4f9d552d4e5372988f5028f0dcec5ae0ede0`
- Mint wrapped ERC721 `#35` from escrow: `0x18424613b0472c6a62d2160857ca18d9bf5afbc56e56c5c4fdb6a960c4f78407`
- Buyer ERC721 wrapper balance after wrap: `1`
- Wrapper DAEMON balance after wrap: `1`
- Wrapper native object count after wrap: `1`
- Buyer liquid DAEMON balance after wrap: `101.845058143808555423`
- Buyer live native object count after wrap: `101`

## Behaviors Proved By V2

- V2 deployed all DAEMONS-specific core contracts on Sepolia with live bytecode.
- The token, hook, renderer, and wrapper were wired together on chain.
- The Uniswap v4 pool initialized and accepted liquidity.
- Swaps through the pool minted native ERC20-backed art objects.
- The launch sniper tax path and base `1%` buy tax path both emitted observed ETH-side tax data.
- `objectURI(objectId)` returned fully on-chain JSON and embedded SVG data.
- A later swap advanced hook corruption state and changed live art output.
- ERC721 wrapping moved a specific native object into escrow and minted the wrapper NFT for the same object ID.
