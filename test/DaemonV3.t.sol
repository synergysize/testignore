// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {IHooks} from "../src/npm/@uniswap/v4-core@1.0.2/src/interfaces/IHooks.sol";
import {IPoolManager} from "../src/npm/@uniswap/v4-core@1.0.2/src/interfaces/IPoolManager.sol";
import {Hooks} from "../src/npm/@uniswap/v4-core@1.0.2/src/libraries/Hooks.sol";
import {BalanceDelta, toBalanceDelta} from "../src/npm/@uniswap/v4-core@1.0.2/src/types/BalanceDelta.sol";
import {BeforeSwapDelta, BeforeSwapDeltaLibrary} from "../src/npm/@uniswap/v4-core@1.0.2/src/types/BeforeSwapDelta.sol";
import {Currency} from "../src/npm/@uniswap/v4-core@1.0.2/src/types/Currency.sol";
import {PoolId, PoolIdLibrary} from "../src/npm/@uniswap/v4-core@1.0.2/src/types/PoolId.sol";
import {PoolKey} from "../src/npm/@uniswap/v4-core@1.0.2/src/types/PoolKey.sol";
import {ModifyLiquidityParams, SwapParams} from "../src/npm/@uniswap/v4-core@1.0.2/src/types/PoolOperation.sol";
import {DaemonHookFactory} from "../src/project/contracts/daemons/DaemonHookFactory.sol";
import {DaemonHook} from "../src/project/contracts/daemons/DaemonHook.sol";
import {DaemonHookPermissions} from "../src/project/contracts/daemons/DaemonHookPermissions.sol";
import {DaemonItemNFT} from "../src/project/contracts/daemons/DaemonItemNFT.sol";
import {DaemonRenderer, DaemonRenderRequest} from "../src/project/contracts/daemons/DaemonRenderer.sol";
import {DaemonToken} from "../src/project/contracts/daemons/DaemonToken.sol";
import {DaemonArtData} from "../src/project/contracts/daemons/DaemonArtData.sol";
import {DaemonTraitSet, DaemonTraits} from "../src/project/contracts/daemons/DaemonTraits.sol";
import {DmnSeedData} from "../src/project/contracts/dmn/IDmn.sol";

interface VmDaemon {
    function prank(address sender) external;
    function expectRevert() external;
    function expectRevert(bytes4 selector) external;
    function expectRevert(bytes calldata revertData) external;
    function expectEmit(bool checkTopic1, bool checkTopic2, bool checkTopic3, bool checkData, address emitter) external;
    function roll(uint256 blockNumber) external;
    function deal(address who, uint256 newBalance) external;
}

contract DaemonPoolManagerMock {
    using PoolIdLibrary for PoolKey;

    bytes32 private constant POOLS_SLOT = bytes32(uint256(6));

    mapping(bytes32 slot => bytes32 value) private _slots;
    uint256 public nativeTakeTotal;

    receive() external payable {}

    function callAfterAddLiquidity(DaemonHook hook, PoolKey memory key)
        external
        returns (bytes4 selector, BalanceDelta hookDelta)
    {
        ModifyLiquidityParams memory params =
            ModifyLiquidityParams({tickLower: -60, tickUpper: 60, liquidityDelta: 1, salt: bytes32(0)});

        return hook.afterAddLiquidity(address(this), key, params, BalanceDelta.wrap(0), BalanceDelta.wrap(0), "");
    }

    function callBeforeSwap(DaemonHook hook, PoolKey memory key, bool zeroForOne, bytes memory hookData)
        external
        returns (bytes4 selector, BeforeSwapDelta beforeDelta, uint24 feeOverride)
    {
        SwapParams memory params = SwapParams({zeroForOne: zeroForOne, amountSpecified: -1 ether, sqrtPriceLimitX96: 0});
        return hook.beforeSwap(address(this), key, params, hookData);
    }

    function callBeforeSwapExactOutput(DaemonHook hook, PoolKey memory key, bool zeroForOne, bytes memory hookData)
        external
        returns (bytes4 selector, BeforeSwapDelta beforeDelta, uint24 feeOverride)
    {
        SwapParams memory params = SwapParams({zeroForOne: zeroForOne, amountSpecified: 1 ether, sqrtPriceLimitX96: 0});
        return hook.beforeSwap(address(this), key, params, hookData);
    }

    function callBeforeSwapWithLimit(
        DaemonHook hook,
        PoolKey memory key,
        bool zeroForOne,
        uint160 sqrtPriceLimitX96,
        bytes memory hookData
    ) external returns (bytes4 selector, BeforeSwapDelta beforeDelta, uint24 feeOverride) {
        SwapParams memory params = SwapParams({
            zeroForOne: zeroForOne, amountSpecified: -1 ether, sqrtPriceLimitX96: sqrtPriceLimitX96
        });
        return hook.beforeSwap(address(this), key, params, hookData);
    }

    function callAfterSwap(
        DaemonHook hook,
        PoolKey memory key,
        bool zeroForOne,
        BalanceDelta delta,
        bytes memory hookData
    ) external returns (bytes4 selector, int128 hookDelta) {
        SwapParams memory params = SwapParams({zeroForOne: zeroForOne, amountSpecified: -1 ether, sqrtPriceLimitX96: 0});
        return hook.afterSwap(address(this), key, params, delta, hookData);
    }

    function transferTokenAsPool(DaemonToken token, address to, uint256 amount) external {
        token.transfer(to, amount);
    }

    function take(Currency currency, address to, uint256 amount) external {
        require(Currency.unwrap(currency) == address(0), "only native mock take");
        nativeTakeTotal += amount;
        payable(to).transfer(amount);
    }

    function setTick(bytes32 poolId, int24 tick) external {
        bytes32 slot = keccak256(abi.encodePacked(poolId, POOLS_SLOT));
        bytes32 data;
        assembly ("memory-safe") {
            data := shl(160, and(tick, 0xFFFFFF))
        }
        _slots[slot] = data;
    }

    function extsload(bytes32 slot) external view returns (bytes32 value) {
        return _slots[slot];
    }

    function extsload(bytes32 startSlot, uint256 nSlots) external view returns (bytes32[] memory values) {
        values = new bytes32[](nSlots);
        for (uint256 i = 0; i < nSlots; ++i) {
            values[i] = _slots[bytes32(uint256(startSlot) + i)];
        }
    }

    function extsload(bytes32[] calldata slots) external view returns (bytes32[] memory values) {
        values = new bytes32[](slots.length);
        for (uint256 i = 0; i < slots.length; ++i) {
            values[i] = _slots[slots[i]];
        }
    }
}

contract DaemonV3Test {
    using PoolIdLibrary for PoolKey;
    using BeforeSwapDeltaLibrary for BeforeSwapDelta;

    VmDaemon private constant vm = VmDaemon(address(uint160(uint256(keccak256("hevm cheat code")))));

    uint160 private constant ALL_HOOK_MASK = uint160((1 << 14) - 1);
    uint160 private constant REQUIRED_HOOK_FLAGS = Hooks.AFTER_ADD_LIQUIDITY_FLAG | Hooks.BEFORE_SWAP_FLAG
        | Hooks.AFTER_SWAP_FLAG | Hooks.BEFORE_SWAP_RETURNS_DELTA_FLAG | Hooks.AFTER_SWAP_RETURNS_DELTA_FLAG;
    bytes4 private constant ADDRESS_CAN_NOT_RECEIVE_DMN = bytes4(keccak256("AddressCanNotReceiveDmn()"));
    bytes4 private constant RANDOM_SEED_PROVIDER_NOT_SET = bytes4(keccak256("RandomSeedProviderNotSet()"));
    bytes4 private constant ZERO_ADDRESS_TRANSFER = bytes4(keccak256("ZeroAddressTransfer()"));
    bytes4 private constant BOOTSTRAP_TRANSFERS_LOCKED = bytes4(keccak256("BootstrapTransfersLocked()"));
    bytes4 private constant INVALID_HOOK_DATA_RECIPIENT = bytes4(keccak256("InvalidHookDataRecipient()"));
    bytes4 private constant INVALID_OWNER = bytes4(keccak256("InvalidOwner()"));
    bytes4 private constant NO_EXCESS_ETH = bytes4(keccak256("NoExcessETH()"));
    address private constant PERMIT2 = 0x000000000022D473030F116dDEE9F6B43aC78BA3;

    address private constant ALICE = address(0xA11CE);
    address private constant BOB = address(0xB0B);

    event MetadataUpdate(uint256 _tokenId);

    DaemonPoolManagerMock private poolManager;
    DaemonHook private hook;
    DaemonRenderer private renderer;
    DaemonToken private token;
    DaemonItemNFT private wrapper;
    PoolKey private poolKey;
    bytes32 private poolId;

    receive() external payable {}

    function setUp() public {
        poolManager = new DaemonPoolManagerMock();
        vm.deal(address(poolManager), 100 ether);
        renderer = new DaemonRenderer();
        token = new DaemonToken(address(this));
        hook = _deploySaltMinedHook(poolManager);
        wrapper = new DaemonItemNFT(address(token), address(renderer));

        token.setHook(address(hook));
        token.setRandomSeedProvider(address(hook));
        token.setRenderer(address(renderer));
        token.setUpgradeBurner(address(wrapper), true);

        poolKey = _poolKeyWithToken(hook, address(token));
        poolId = PoolId.unwrap(poolKey.toId());
        poolManager.setTick(poolId, 0);
        poolManager.callAfterAddLiquidity(hook, poolKey);
        token.transfer(address(poolManager), 20 ether);
    }

    function testCanonicalPoolRejectsInvalidShapeAndSecondaryDaemonPools() public {
        PoolKey memory nonEthKey = PoolKey({
            currency0: Currency.wrap(address(token)),
            currency1: Currency.wrap(address(0xCAFE)),
            fee: 0,
            tickSpacing: 60,
            hooks: IHooks(address(hook))
        });
        vm.expectRevert(DaemonHook.TaxCurrencyNotEth.selector);
        poolManager.callAfterAddLiquidity(hook, nonEthKey);

        PoolKey memory feeKey = PoolKey({
            currency0: Currency.wrap(address(0)),
            currency1: Currency.wrap(address(token)),
            fee: 500,
            tickSpacing: 60,
            hooks: IHooks(address(hook))
        });
        vm.expectRevert(abi.encodeWithSelector(DaemonHook.UnsupportedPoolFee.selector, 500));
        poolManager.callAfterAddLiquidity(hook, feeKey);

        PoolKey memory tickSpacingKey = PoolKey({
            currency0: Currency.wrap(address(0)),
            currency1: Currency.wrap(address(token)),
            fee: 0,
            tickSpacing: 10,
            hooks: IHooks(address(hook))
        });
        vm.expectRevert(abi.encodeWithSelector(DaemonHook.UnsupportedTickSpacing.selector, 10));
        poolManager.callAfterAddLiquidity(hook, tickSpacingKey);

        PoolKey memory secondEthKey = PoolKey({
            currency0: Currency.wrap(address(token)),
            currency1: Currency.wrap(address(0)),
            fee: 0,
            tickSpacing: 60,
            hooks: IHooks(address(hook))
        });
        vm.expectRevert(DaemonHook.UnsupportedCurrencyOrder.selector);
        poolManager.callAfterAddLiquidity(hook, secondEthKey);
    }

    function testHookIgnoresMismatchedHookPoolKeys() public {
        PoolKey memory mismatchedHookKey = PoolKey({
            currency0: Currency.wrap(address(0)),
            currency1: Currency.wrap(address(token)),
            fee: 0,
            tickSpacing: 60,
            hooks: IHooks(address(0x1234))
        });

        (, BeforeSwapDelta beforeDelta,) = poolManager.callBeforeSwap(hook, mismatchedHookKey, true, abi.encode(ALICE));
        assert(beforeDelta.getSpecifiedDelta() == 0);
        assert(hook.canonicalPoolId() == poolId);
    }

    function testTraitEntropyIsNotSealedByLiquidityAdd() public view {
        assert(token.traitEntropy() == 0);
    }

    function testStartRequiresRandomSeedProvider() public {
        DaemonToken freshToken = new DaemonToken(address(this));
        DaemonHook freshHook = _deploySaltMinedHookForToken(poolManager, freshToken);
        freshToken.setHook(address(freshHook));

        PoolKey memory freshKey = _poolKeyWithToken(freshHook, address(freshToken));

        vm.expectRevert(RANDOM_SEED_PROVIDER_NOT_SET);
        poolManager.callAfterAddLiquidity(freshHook, freshKey);

        freshToken.setRandomSeedProvider(address(freshHook));
        poolManager.callAfterAddLiquidity(freshHook, freshKey);
        assert(freshToken.isStarted());
    }

    function testDeploymentFinalWiringAndRenounceInvariant() public {
        assert(token.hook() == address(hook));
        assert(token.renderer() == address(renderer));
        assert(address(token.randomSeedProvider()) == address(hook));
        assert(token.upgradeBurner(address(wrapper)));
        assert(!token.upgradeBurner(ALICE));
        assert(wrapper.daemon() == address(token));
        assert(wrapper.renderer() == address(renderer));

        token.renounceOwnership();
        assert(token.owner() == address(0));

        vm.expectRevert();
        token.setRenderer(address(0x1234));

        vm.expectRevert();
        token.setUpgradeBurner(ALICE, true);
    }

    function testDeployScriptHookFlagsMatchHookPermissions() public pure {
        assert(DaemonHookPermissions.ALL_HOOK_MASK == ALL_HOOK_MASK);
        assert(DaemonHookPermissions.REQUIRED_HOOK_FLAGS == REQUIRED_HOOK_FLAGS);
    }

    function testGenericPoolTransferCannotMintWithoutHookContext() public {
        vm.expectRevert(DaemonToken.MintContextMissing.selector);
        poolManager.transferTokenAsPool(token, ALICE, 1 ether);
    }

    function testBootstrapPoolReturnToInitialOwnerDoesNotNeedMintContext() public {
        uint256 ownerBalanceBefore = token.balanceOf(address(this));

        poolManager.transferTokenAsPool(token, address(this), 1 ether);

        assert(token.balanceOf(address(this)) == ownerBalanceBefore + 1 ether);
        assert(token.OwnerDmnsCount(address(this)) == 0);
    }

    function testInitialOwnerCannotDistributeObjectlessWholeSupplyAfterLaunch() public {
        vm.expectRevert(DaemonToken.ObjectSyncRequiresSourceObjects.selector);
        token.transfer(ALICE, 1 ether);

        assert(token.balanceOf(ALICE) == 0);
        assert(token.OwnerDmnsCount(ALICE) == 0);
    }

    function testBootstrapOwnerObjectlessInventoryLocksAfterTradingLaunch() public {
        assert(hook.launchBlock() == 0);

        token.transfer(address(poolManager), 1 ether);

        _advanceHook(ALICE, true, 0, 7);
        assert(hook.launchBlock() != 0);

        vm.expectRevert(BOOTSTRAP_TRANSFERS_LOCKED);
        token.transfer(address(poolManager), 1);

        vm.expectRevert(BOOTSTRAP_TRANSFERS_LOCKED);
        token.transfer(BOB, 1);

        uint256 ownerBalanceBefore = token.balanceOf(address(this));
        poolManager.transferTokenAsPool(token, address(this), 1 ether);

        assert(token.balanceOf(address(this)) == ownerBalanceBefore + 1 ether);
        assert(token.OwnerDmnsCount(address(this)) == 0);
    }

    function testPoolTransferConsumesMintContext() public {
        _advanceHook(ALICE, true, 0, 7);
        poolManager.transferTokenAsPool(token, ALICE, 1 ether);

        vm.expectRevert(DaemonToken.MintContextMissing.selector);
        poolManager.transferTokenAsPool(token, ALICE, 1 ether);
    }

    function testPoolInventoryCanBackNonSwapPoolReturns() public {
        uint256 objectId = _swapAndMint(ALICE, true, 0, 7);

        vm.prank(ALICE);
        token.transfer(address(poolManager), 1 ether);
        assert(token.poolObjectInventoryCount() == 1);

        poolManager.transferTokenAsPool(token, BOB, 1 ether);

        assert(token.OwnerOwns(BOB, objectId));
        assert(token.balanceOf(BOB) == 1 ether);
        assert(token.OwnerDmnsCount(BOB) == 1);
        assert(token.poolObjectInventoryCount() == 0);
    }

    function testMintContextRejectsTransfersAboveAuthorizedAmount() public {
        vm.prank(address(hook));
        token.registerMintContext(ALICE, 0.5 ether, 1, poolId, keccak256("undersized-context"));

        vm.expectRevert(DaemonToken.MintContextAmountMismatch.selector);
        poolManager.transferTokenAsPool(token, ALICE, 1 ether);
    }

    function testMintContextAccumulatesSameBlockRouterBatches() public {
        vm.prank(address(hook));
        token.registerMintContext(ALICE, 0.6 ether, 1, poolId, keccak256("batched-one"));
        vm.prank(address(hook));
        token.registerMintContext(ALICE, 0.4 ether, 1, poolId, keccak256("batched-two"));

        poolManager.transferTokenAsPool(token, ALICE, 0.6 ether);
        assert(token.balanceOf(ALICE) == 0.6 ether);
        assert(token.OwnerDmnsCount(ALICE) == 0);

        poolManager.transferTokenAsPool(token, ALICE, 0.4 ether);
        assert(token.balanceOf(ALICE) == 1 ether);
        assert(token.OwnerDmnsCount(ALICE) == 1);
    }

    function testFractionalBuysMintWhenCumulativeBalanceCrossesWholeToken() public {
        bytes32 firstState = keccak256("fractional-one");
        vm.prank(address(hook));
        token.registerMintContext(ALICE, 0.6 ether, 1, poolId, firstState);
        poolManager.transferTokenAsPool(token, ALICE, 0.6 ether);

        assert(token.balanceOf(ALICE) == 0.6 ether);
        assert(token.OwnerDmnsCount(ALICE) == 0);

        bytes32 secondState = keccak256("fractional-two");
        vm.prank(address(hook));
        token.registerMintContext(ALICE, 0.4 ether, 1, poolId, secondState);
        poolManager.transferTokenAsPool(token, ALICE, 0.4 ether);

        assert(token.balanceOf(ALICE) == 1 ether);
        assert(token.OwnerDmnsCount(ALICE) == 1);
        assert(token.objectOriginSwapBlock(token.OwnerDmn(ALICE, 0).id) == block.number);
    }

    function testRepeatedEntropyDoesNotRepeatSeedsOrTraitFingerprints() public {
        bytes32 repeatedState = keccak256("same-hook-entropy");

        vm.prank(address(hook));
        token.registerMintContext(ALICE, 1 ether, 1, poolId, repeatedState);
        poolManager.transferTokenAsPool(token, ALICE, 1 ether);
        uint256 firstId = token.OwnerDmn(ALICE, 0).id;
        uint256 firstSeed = token.objectSeed(firstId);
        bytes32 firstFingerprint = token.objectTraitFingerprint(firstId);

        vm.prank(address(hook));
        token.registerMintContext(ALICE, 1 ether, 1, poolId, repeatedState);
        poolManager.transferTokenAsPool(token, ALICE, 1 ether);
        uint256 secondId = token.OwnerDmn(ALICE, 1).id;
        uint256 secondSeed = token.objectSeed(secondId);
        bytes32 secondFingerprint = token.objectTraitFingerprint(secondId);

        assert(firstSeed != secondSeed);
        assert(firstFingerprint != secondFingerprint);
    }

    function testLargeSwapMintsCompactRangeAndKeepsOneToOneObjects() public {
        uint256 amount = 100 ether;
        token.transfer(address(poolManager), amount);
        vm.prank(address(hook));
        token.registerMintContext(ALICE, amount, 100, poolId, keccak256("large-range"));
        poolManager.transferTokenAsPool(token, ALICE, amount);

        assert(token.balanceOf(ALICE) == amount);
        assert(token.OwnerDmnsCount(ALICE) == 100);
        assert(token.DmnsTotalCount() == 100);
        assert(token.OwnerDmn(ALICE, 0).id == 1);
        assert(token.OwnerDmn(ALICE, 99).id == 100);

        DmnSeedData[] memory page = token.OwnerDmnsPage(ALICE, 2, 12);
        assert(page.length == 12);
        assert(page[0].id == 25);
        assert(page[11].id == 36);
        assert(token.objectOriginSwapBlock(1) == block.number);
        assert(token.objectOriginSwapBlock(100) == block.number);
    }

    function testTraitScheduleDoesNotDuplicateFingerprintsAcrossRangeSample() public {
        uint256 amount = 128 ether;
        token.transfer(address(poolManager), amount);
        vm.prank(address(hook));
        token.registerMintContext(ALICE, amount, 128, poolId, keccak256("unique-range"));
        poolManager.transferTokenAsPool(token, ALICE, amount);

        for (uint256 i = 1; i <= 128; ++i) {
            bytes32 left = token.objectTraitFingerprint(i);
            for (uint256 j = i + 1; j <= 128; ++j) {
                assert(left != token.objectTraitFingerprint(j));
            }
        }
    }

    function testTraitScheduleDoesNotDuplicateVisibleTraitsAcrossCollection() public pure {
        bytes32[32_768] memory seenVisible;
        uint256 mask = seenVisible.length - 1;

        for (uint256 objectId = 1; objectId <= 10_000; ++objectId) {
            uint256 traitWord = DaemonTraits.derive(1, objectId);
            DaemonTraitSet memory traits = DaemonTraits.unpack(traitWord);
            bool mono = DaemonTraits.isMono(traitWord);
            if (mono) {
                assert(traits.eyes < DaemonArtData.MONOEYES_COUNT);
                assert(traits.facePalette == 0);
                assert(traits.shadowPalette == 0);
            } else {
                assert(traits.eyes < DaemonArtData.EYES_COUNT);
                assert(traits.shadowPalette == traits.facePalette);
            }

            bytes32 visible = _visibleTraitFingerprint(traitWord);
            uint256 slot = uint256(visible) & mask;
            while (seenVisible[slot] != bytes32(0)) {
                assert(seenVisible[slot] != visible);
                slot = (slot + 1) & mask;
            }
            seenVisible[slot] = visible;
        }
    }

    function testTransferListWorksForRangeOwnedObjects() public {
        uint256 amount = 10 ether;
        token.transfer(address(poolManager), amount);
        vm.prank(address(hook));
        token.registerMintContext(ALICE, amount, 10, poolId, keccak256("range-list-transfer"));
        poolManager.transferTokenAsPool(token, ALICE, amount);

        uint256[] memory objectIds = new uint256[](3);
        objectIds[0] = 3;
        objectIds[1] = 7;
        objectIds[2] = 10;

        vm.prank(ALICE);
        token.transferDmnsList(BOB, objectIds);

        assert(token.balanceOf(ALICE) == 7 ether);
        assert(token.balanceOf(BOB) == 3 ether);
        assert(token.OwnerDmnsCount(ALICE) == 7);
        assert(token.OwnerDmnsCount(BOB) == 3);
        assert(token.OwnerOwns(BOB, 3));
        assert(token.OwnerOwns(BOB, 7));
        assert(token.OwnerOwns(BOB, 10));
    }

    function testHolderEnumerationCompactsAfterHolderRemoval() public {
        uint256 aliceObjectId = _swapAndMint(ALICE, true, 0, 7);
        _swapAndMint(BOB, true, 7, 8);

        assert(token.HoldersCount() == 2);
        assert(token.Holder(0) == ALICE);
        assert(token.Holder(1) == BOB);

        vm.prank(ALICE);
        token.transfer(address(poolManager), 1 ether);

        assert(!token.OwnerOwns(ALICE, aliceObjectId));
        assert(!token.IsHolder(ALICE));
        assert(token.IsHolder(BOB));
        assert(token.HoldersCount() == 1);
        assert(token.Holder(0) == BOB);
        assert(token.HolderNumber(BOB) == 1);
    }

    function testNativeObjectTransfersCannotTargetPoolManager() public {
        uint256 objectId = _swapAndMint(ALICE, true, 0, 7);

        vm.prank(ALICE);
        vm.expectRevert(ADDRESS_CAN_NOT_RECEIVE_DMN);
        token.transferDmn(address(poolManager), objectId);

        vm.prank(ALICE);
        token.approve(BOB, 1 ether);
        vm.prank(BOB);
        vm.expectRevert(DaemonToken.NotDmnTransferAgent.selector);
        token.transferDmnFrom(ALICE, address(poolManager), objectId);
    }

    function testDirectTransfersCannotStrandObjectsOrTokensInWrapper() public {
        uint256 objectId = _swapAndMint(ALICE, true, 0, 7);

        vm.prank(ALICE);
        vm.expectRevert(ADDRESS_CAN_NOT_RECEIVE_DMN);
        token.transferDmn(address(wrapper), objectId);

        vm.prank(ALICE);
        vm.expectRevert(ADDRESS_CAN_NOT_RECEIVE_DMN);
        token.transfer(address(wrapper), 1 ether);

        vm.expectRevert(BOOTSTRAP_TRANSFERS_LOCKED);
        token.transfer(address(wrapper), 1 ether);

        assert(token.OwnerOwns(ALICE, objectId));
        assert(token.balanceOf(address(wrapper)) == 0);
        assert(token.OwnerDmnsCount(address(wrapper)) == 0);
    }

    function testERC20AllowanceDoesNotAuthorizeObjectTheft() public {
        uint256 objectId = _swapAndMint(ALICE, true, 0, 7);

        vm.prank(ALICE);
        token.approve(BOB, 1 ether);

        vm.prank(BOB);
        vm.expectRevert(DaemonToken.NotDmnTransferAgent.selector);
        token.transferDmnFrom(ALICE, BOB, objectId);

        assert(token.OwnerOwns(ALICE, objectId));
        assert(!token.OwnerOwns(BOB, objectId));
        assert(token.balanceOf(ALICE) == 1 ether);
        assert(token.balanceOf(BOB) == 0);
    }

    function testDustTransferCannotBurnAndRerollObject() public {
        uint256 objectId = _swapAndMint(ALICE, true, 0, 7);

        vm.prank(ALICE);
        vm.expectRevert(DaemonToken.FractionalObjectBoundaryTransfer.selector);
        token.transfer(address(poolManager), 1);

        assert(token.OwnerOwns(ALICE, objectId));
        assert(token.OwnerDmnsCount(ALICE) == 1);
        assert(token.balanceOf(ALICE) == 1 ether);
    }

    function testPublicTransfersToZeroCannotDestroyObjects() public {
        uint256 objectId = _swapAndMint(ALICE, true, 0, 7);

        vm.prank(ALICE);
        vm.expectRevert(ZERO_ADDRESS_TRANSFER);
        token.transfer(address(0), 1 ether);

        assert(token.OwnerOwns(ALICE, objectId));
        assert(token.OwnerDmnsCount(ALICE) == 1);
        assert(token.balanceOf(ALICE) == 1 ether);
    }

    function testDustTopUpCannotCreateObjectlessWholeBalance() public {
        vm.prank(address(hook));
        token.registerMintContext(ALICE, 1 ether - 1, 1, poolId, keccak256("fractional-almost-whole"));
        poolManager.transferTokenAsPool(token, ALICE, 1 ether - 1);
        assert(token.OwnerDmnsCount(ALICE) == 0);

        token.transfer(BOB, 1);
        vm.prank(BOB);
        vm.expectRevert(DaemonToken.ObjectSyncRequiresSourceObjects.selector);
        token.transfer(ALICE, 1);

        assert(token.balanceOf(ALICE) == 1 ether - 1);
        assert(token.OwnerDmnsCount(ALICE) == 0);
    }

    function testNativeObjectIdsAreCappedAtTenThousand() public {
        vm.prank(ALICE);
        vm.expectRevert(DaemonItemNFT.MaxSupplyExceeded.selector);
        wrapper.wrap(10_001);

        token.transfer(address(poolManager), 9_980 ether);
        vm.prank(address(hook));
        token.registerMintContext(ALICE, 10_000 ether, 10_000, poolId, keccak256("full-supply-range"));
        poolManager.transferTokenAsPool(token, ALICE, 10_000 ether);

        assert(token.DmnsTotalCount() == 10_000);
        assert(token.OwnerDmnsCount(ALICE) == 10_000);

        vm.prank(ALICE);
        token.transfer(address(poolManager), 1 ether);
        assert(token.poolObjectInventoryCount() == 1);

        vm.prank(address(hook));
        token.registerMintContext(BOB, 1 ether, 1, poolId, keccak256("post-cap-inventory"));
        poolManager.transferTokenAsPool(token, BOB, 1 ether);

        assert(token.DmnsTotalCount() == 10_000);
        assert(token.OwnerDmnsCount(BOB) == 1);
        assert(token.OwnerOwns(BOB, 10_000));
        assert(token.poolObjectInventoryCount() == 0);
    }

    function testSellStoresObjectForPoolInventoryWithoutRetiringFingerprint() public {
        uint256 objectId = _swapAndMint(ALICE, true, 0, 7);
        bytes32 fingerprint = token.objectTraitFingerprint(objectId);

        vm.prank(ALICE);
        token.transfer(address(poolManager), 1 ether);

        assert(!token.OwnerOwns(ALICE, objectId));
        assert(!token.deadTraitFingerprint(fingerprint));
        assert(token.objectSeed(objectId) != 0);
        assert(token.poolObjectInventoryCount() == 1);
    }

    function testUpgradeBurnRetiresTraitFingerprintPermanently() public {
        uint256[] memory objectIds = _swapAndMintMany(ALICE, 5);
        uint256 tokenId = _wrap(ALICE, objectIds[0]);
        bytes32 fingerprint = token.objectTraitFingerprint(objectIds[1]);

        uint256[] memory tier5Sacrifices = new uint256[](4);
        tier5Sacrifices[0] = objectIds[1];
        tier5Sacrifices[1] = objectIds[2];
        tier5Sacrifices[2] = objectIds[3];
        tier5Sacrifices[3] = objectIds[4];

        vm.prank(ALICE);
        wrapper.upgrade(tokenId, 5, tier5Sacrifices);

        assert(token.deadTraitFingerprint(fingerprint));

        vm.expectRevert(DaemonToken.ObjectNotFound.selector);
        token.objectSeed(objectIds[1]);
    }

    function testLiveObjectUriChangesAfterHookEpochAndTraitsStayStable() public {
        uint256 objectId = _swapAndMint(ALICE, true, 0, 7);
        uint256 traitWord = token.objectTraitWord(objectId);
        string memory firstUri = token.objectURI(objectId);

        _advanceHook(ALICE, false, 7, -3);

        string memory secondUri = token.objectURI(objectId);
        (bytes32 state, uint64 epoch) = hook.corruptionSnapshot(poolId);

        assert(state != bytes32(0));
        assert(epoch == 2);
        assert(token.objectTraitWord(objectId) == traitWord);
        assert(keccak256(bytes(firstUri)) != keccak256(bytes(secondUri)));
    }

    function testWrapperFreezesTokenUriAcrossLaterSwaps() public {
        uint256 objectId = _swapAndMint(ALICE, true, 0, 6);
        uint256 tokenId = _wrap(ALICE, objectId);
        string memory frozenBefore = wrapper.tokenURI(tokenId);

        _advanceHook(ALICE, false, 6, -9);

        assert(keccak256(bytes(wrapper.tokenURI(tokenId))) == keccak256(bytes(frozenBefore)));
        assert(keccak256(bytes(token.objectURI(objectId))) != keccak256(bytes(frozenBefore)));
    }

    function testNormalHolderBackingInvariantAcrossPoolWrapAndRedeemLifecycle() public {
        uint256[] memory objectIds = _swapAndMintMany(ALICE, 6);
        _assertNormalHolderBacking(ALICE);

        vm.prank(ALICE);
        token.transfer(BOB, 2 ether);
        _assertNormalHolderBacking(ALICE);
        _assertNormalHolderBacking(BOB);

        uint256 bobObjectId = token.OwnerDmn(BOB, 0).id;
        _wrap(BOB, bobObjectId);
        _assertNormalHolderBacking(ALICE);
        _assertNormalHolderBacking(BOB);

        vm.prank(ALICE);
        token.transfer(address(poolManager), 1 ether);
        _assertNormalHolderBacking(ALICE);

        _advanceHook(BOB, true, 7, 8);
        poolManager.transferTokenAsPool(token, BOB, 1 ether);
        _assertNormalHolderBacking(BOB);

        vm.prank(BOB);
        wrapper.redeem(bobObjectId);
        _assertNormalHolderBacking(BOB);
        assert(token.OwnerOwns(BOB, bobObjectId));
        assert(!token.OwnerOwns(ALICE, objectIds[0]) || token.balanceOf(ALICE) / 1 ether == token.OwnerDmnsCount(ALICE));
    }

    function testAtomicWrapDoesNotUseERC20AllowanceAndFreezesClaim() public {
        uint256 objectId = _swapAndMint(ALICE, true, 0, 6);

        vm.expectEmit(false, false, false, true, address(wrapper));
        emit MetadataUpdate(objectId);
        vm.prank(ALICE);
        uint256 tokenId = wrapper.wrap(objectId);

        assert(tokenId == objectId);
        assert(wrapper.ownerOf(tokenId) == ALICE);
        assert(token.OwnerOwns(address(wrapper), objectId));
        assert(token.balanceOf(address(wrapper)) == 1 ether);
        assert(token.balanceOf(ALICE) == 0);
    }

    function testApprovedOperatorCannotRedeemWrappedToken() public {
        uint256 objectId = _swapAndMint(ALICE, true, 0, 6);
        uint256 tokenId = _wrap(ALICE, objectId);

        vm.prank(ALICE);
        wrapper.approve(BOB, tokenId);

        vm.prank(BOB);
        vm.expectRevert(DaemonItemNFT.NotTokenOwnerOrApproved.selector);
        wrapper.redeem(tokenId);

        assert(wrapper.ownerOf(tokenId) == ALICE);
        assert(token.OwnerOwns(address(wrapper), objectId));
        assert(token.balanceOf(address(wrapper)) == 1 ether);
    }

    function testWrapperMetadataRefreshRoyaltyAndInterfaces() public {
        uint256[] memory objectIds = _swapAndMintMany(ALICE, 10);
        uint256 tokenId = _wrap(ALICE, objectIds[0]);

        assert(wrapper.supportsInterface(0x49064906));
        assert(wrapper.supportsInterface(0x2a55205a));

        (address royaltyReceiver, uint256 royaltyAmount) = wrapper.royaltyInfo(tokenId, 1 ether);
        assert(royaltyReceiver == address(this));
        assert(royaltyAmount == 0.01 ether);
        assert(_contains(wrapper.contractURI(), "seller_fee_basis_points"));

        uint256[] memory tier5Sacrifices = new uint256[](4);
        tier5Sacrifices[0] = objectIds[1];
        tier5Sacrifices[1] = objectIds[2];
        tier5Sacrifices[2] = objectIds[3];
        tier5Sacrifices[3] = objectIds[4];

        vm.expectEmit(false, false, false, true, address(wrapper));
        emit MetadataUpdate(tokenId);
        vm.prank(ALICE);
        wrapper.upgrade(tokenId, 5, tier5Sacrifices);
    }

    function testUpgradeSacrificesLiveObjectsAndRedeemReturnsOneBackingToken() public {
        uint256[] memory objectIds = _swapAndMintMany(ALICE, 10);
        uint256 objectId = objectIds[0];
        uint256 tokenId = _wrap(ALICE, objectId);

        uint256[] memory tier5Sacrifices = new uint256[](4);
        tier5Sacrifices[0] = objectIds[1];
        tier5Sacrifices[1] = objectIds[2];
        tier5Sacrifices[2] = objectIds[3];
        tier5Sacrifices[3] = objectIds[4];

        uint256[] memory tier10Sacrifices = new uint256[](5);
        tier10Sacrifices[0] = objectIds[5];
        tier10Sacrifices[1] = objectIds[6];
        tier10Sacrifices[2] = objectIds[7];
        tier10Sacrifices[3] = objectIds[8];
        tier10Sacrifices[4] = objectIds[9];

        vm.prank(ALICE);
        wrapper.upgrade(tokenId, 5, tier5Sacrifices);
        assert(token.balanceOf(ALICE) == 5 ether);
        assert(token.OwnerDmnsCount(ALICE) == 5);
        assert(token.balanceOf(address(wrapper)) == 1 ether);

        vm.prank(ALICE);
        wrapper.upgrade(tokenId, 10, tier10Sacrifices);
        assert(token.balanceOf(ALICE) == 0);
        assert(token.OwnerDmnsCount(ALICE) == 0);
        assert(token.balanceOf(address(wrapper)) == 1 ether);

        (,,,,,,, uint8 tier, uint256 burnedForUpgrade) = wrapper.claims(tokenId);
        assert(tier == 10);
        assert(burnedForUpgrade == 9);

        vm.prank(ALICE);
        wrapper.redeem(tokenId);

        assert(token.OwnerOwns(ALICE, objectId));
        assert(token.OwnerDmnsCount(ALICE) == 1);
        assert(token.balanceOf(ALICE) == 1 ether);
        assert(token.OwnerDmnsCount(address(wrapper)) == 0);
        assert(wrapper.totalSupply() == 0);
    }

    function testEveryGlitchTypeProducesValid24x24Svg() public view {
        for (uint8 glitchType = 0; glitchType < DaemonArtData.GLITCH_TYPE_COUNT; ++glitchType) {
            uint256 traitWord = DaemonTraits.pack(
                DaemonTraitSet({
                    background: 0,
                    daemonType: glitchType % DaemonArtData.TYPE_COUNT,
                    eyes: glitchType % DaemonArtData.EYES_COUNT,
                    mouth: glitchType % DaemonArtData.MOUTH_COUNT,
                    glitchType: glitchType,
                    facePalette: glitchType % DaemonArtData.PALETTE_COUNT,
                    shadowPalette: (glitchType + 1) % DaemonArtData.PALETTE_COUNT,
                    accessory: 0,
                    flags: 0
                })
            );

            string memory svg = renderer.renderSvg(
                DaemonRenderRequest({
                    objectId: glitchType + 1,
                    originSwapBlock: 123,
                    seed: uint256(keccak256(abi.encode(glitchType))),
                    traitWord: traitWord,
                    corruptionState: keccak256(abi.encode("corruption", glitchType)),
                    poolId: poolId,
                    corruptionEpoch: glitchType + 1,
                    tier: 1,
                    frozen: false
                })
            );

            assert(_contains(svg, "<svg"));
            assert(_contains(svg, "viewBox='0 0 24 24'"));
            assert(_contains(svg, "</svg>"));
            assert(!_contains(svg, "x='24'"));
            assert(!_contains(svg, "y='24'"));
        }
    }

    function testRendererV3TierRules() public view {
        uint256 traitWord = DaemonTraits.pack(
            DaemonTraitSet({
                background: 1,
                daemonType: 0,
                eyes: 0,
                mouth: 0,
                glitchType: 4,
                facePalette: 3,
                shadowPalette: 0,
                accessory: 0,
                flags: 0
            })
        );
        DaemonRenderRequest memory tier5 = DaemonRenderRequest({
            objectId: 1,
            originSwapBlock: 456,
            seed: uint256(keccak256("tier5")),
            traitWord: traitWord,
            corruptionState: keccak256("state"),
            poolId: poolId,
            corruptionEpoch: 9,
            tier: 5,
            frozen: true
        });
        DaemonRenderRequest memory tier10 = DaemonRenderRequest({
            objectId: 1,
            originSwapBlock: 456,
            seed: uint256(keccak256("tier10")),
            traitWord: traitWord,
            corruptionState: keccak256("state"),
            poolId: poolId,
            corruptionEpoch: 9,
            tier: 10,
            frozen: true
        });

        string memory tier5Attrs = renderer.attributesJson(tier5);
        assert(!_contains(tier5Attrs, "Glitch Type"));
        assert(_contains(tier5Attrs, "Corruption"));
        assert(_contains(tier5Attrs, "Sanitized"));
        assert(!_contains(tier5Attrs, "Aura Color"));
        assert(_contains(tier5Attrs, "Mint Block"));
        assert(_contains(tier5Attrs, "5x"));

        string memory tier10Attrs = renderer.attributesJson(tier10);
        assert(!_contains(tier10Attrs, "Glitch Type"));
        assert(_contains(tier10Attrs, "Corruption"));
        assert(_contains(tier10Attrs, "Sanitized"));
        assert(_contains(tier10Attrs, "Aura"));
        assert(_contains(tier10Attrs, "On"));
        assert(_contains(tier10Attrs, "Aura Color"));
        assert(_contains(tier10Attrs, "10x"));
        assert(!_contains(renderer.renderSvg(tier10), "<animate"));
        assert(_contains(renderer.renderAnimatedSvg(tier10), "<animate attributeName='fill'"));
    }

    function testRendererPreservesPsdFaceToneGradation() public view {
        uint256 cyanTraitWord = DaemonTraits.pack(
            DaemonTraitSet({
                background: 1,
                daemonType: 0,
                eyes: 0,
                mouth: 0,
                glitchType: 0,
                facePalette: 3,
                shadowPalette: 0,
                accessory: 0,
                flags: 0
            })
        );

        string memory cyanSvg = renderer.renderSvg(
            DaemonRenderRequest({
                objectId: 1,
                originSwapBlock: 123,
                seed: uint256(keccak256("face-tones")),
                traitWord: cyanTraitWord,
                corruptionState: bytes32(0),
                poolId: poolId,
                corruptionEpoch: 0,
                tier: 1,
                frozen: false
            })
        );

        assert(_contains(cyanSvg, "#00e0e0"));
        assert(_contains(cyanSvg, "#01ffff"));
        assert(_contains(cyanSvg, "#67ffff"));
        assert(_contains(cyanSvg, "#000000"));

        string memory liveAttrs = renderer.attributesJson(
            DaemonRenderRequest({
                objectId: 1,
                originSwapBlock: 123,
                seed: uint256(keccak256("face-tones")),
                traitWord: cyanTraitWord,
                corruptionState: bytes32(0),
                poolId: poolId,
                corruptionEpoch: 0,
                tier: 1,
                frozen: false
            })
        );
        assert(_contains(liveAttrs, "Mint Block"));
        assert(_contains(liveAttrs, "Corruption"));
        assert(!_contains(liveAttrs, "Glitch Type"));

        uint256 monoTraitWord = DaemonTraits.pack(
            DaemonTraitSet({
                background: 1,
                daemonType: 0,
                eyes: 12,
                mouth: 0,
                glitchType: 0,
                facePalette: 3,
                shadowPalette: 0,
                accessory: 0,
                flags: 1
            })
        );

        string memory monoSvg = renderer.renderSvg(
            DaemonRenderRequest({
                objectId: 2,
                originSwapBlock: 123,
                seed: uint256(keccak256("mono-face-tones")),
                traitWord: monoTraitWord,
                corruptionState: bytes32(0),
                poolId: poolId,
                corruptionEpoch: 0,
                tier: 1,
                frozen: false
            })
        );

        assert(_contains(monoSvg, "#ffffff"));
        assert(_contains(monoSvg, "#b2b2b2"));
        assert(_contains(monoSvg, "#cbcbcb"));
        assert(_contains(monoSvg, "#eeeeee"));
        assert(!_contains(monoSvg, "#e1e1e1"));
        assert(!_contains(monoSvg, "#00e0e0"));
        assert(!_contains(monoSvg, "#01ffff"));
    }

    function testLightBackgroundInvertsBodyColor() public view {
        uint256 darkTraitWord = DaemonTraits.pack(
            DaemonTraitSet({
                background: 1,
                daemonType: 0,
                eyes: 0,
                mouth: 0,
                glitchType: 0,
                facePalette: 3,
                shadowPalette: 0,
                accessory: 0,
                flags: 0
            })
        );
        uint256 lightTraitWord = DaemonTraits.pack(
            DaemonTraitSet({
                background: 3,
                daemonType: 0,
                eyes: 0,
                mouth: 0,
                glitchType: 0,
                facePalette: 3,
                shadowPalette: 0,
                accessory: 0,
                flags: 0
            })
        );

        string memory darkSvg = renderer.renderSvg(
            DaemonRenderRequest({
                objectId: 1,
                originSwapBlock: 123,
                seed: uint256(keccak256("dark-body")),
                traitWord: darkTraitWord,
                corruptionState: bytes32(0),
                poolId: poolId,
                corruptionEpoch: 0,
                tier: 5,
                frozen: true
            })
        );
        string memory lightSvg = renderer.renderSvg(
            DaemonRenderRequest({
                objectId: 2,
                originSwapBlock: 123,
                seed: uint256(keccak256("light-body")),
                traitWord: lightTraitWord,
                corruptionState: bytes32(0),
                poolId: poolId,
                corruptionEpoch: 0,
                tier: 5,
                frozen: true
            })
        );

        assert(_contains(darkSvg, "#0f0f0f"));
        assert(!_contains(darkSvg, "#f0f0f0"));
        assert(_contains(lightSvg, "#f0f0f0"));
        assert(!_contains(lightSvg, "#0f0f0f"));
    }

    function testRendererPreservesFixedPsdAccessoryColors() public view {
        string[3] memory fixedNames = ["squiggle", "flame", "water"];
        for (uint256 i = 0; i < fixedNames.length; ++i) {
            uint8 accessoryId = _accessoryId(fixedNames[i]);
            assert(DaemonArtData.accessoryUsesFixedColors(accessoryId));
            assert(DaemonArtData.accessoryFixedColorCount(accessoryId) > 0);

            string memory colorSvg = _renderAccessorySvg(accessoryId, false);
            string memory monoSvg = _renderAccessorySvg(accessoryId, true);
            for (uint8 color = 0; color < DaemonArtData.accessoryFixedColorCount(accessoryId); ++color) {
                string memory fixedColor = DaemonArtData.accessoryFixedColor(accessoryId, color);
                assert(_contains(colorSvg, fixedColor));
                assert(_contains(monoSvg, fixedColor));
            }
        }

        uint8 haloId = _accessoryId("halo");
        assert(!DaemonArtData.accessoryUsesFixedColors(haloId));
        assert(_contains(_renderAccessorySvg(haloId, false), "#00ffff"));
    }

    function testEthHookTaxUsesBuyInputSellOutputAndTwoBlockDecay() public {
        uint256 recipientBalanceBefore = address(this).balance;
        (, BeforeSwapDelta launchBuyDelta, uint24 launchFeeOverride) =
            poolManager.callBeforeSwap(hook, poolKey, true, abi.encode(ALICE));

        assert(launchFeeOverride == 0);
        assert(hook.launchBlock() == block.number);
        assert(launchBuyDelta.getSpecifiedDelta() == int128(0.3 ether));

        poolManager.callAfterSwap(
            hook, poolKey, true, toBalanceDelta(int128(-1 ether), int128(1 ether)), abi.encode(ALICE)
        );
        assert(address(this).balance == recipientBalanceBefore);
        assert(poolManager.nativeTakeTotal() == 0.3 ether);
        assert(hook.accruedLaunchFees() == 0.3 ether);

        hook.claimLaunchFees();
        assert(address(this).balance == recipientBalanceBefore + 0.3 ether);
        assert(hook.accruedLaunchFees() == 0);

        vm.roll(block.number + 1);
        (, BeforeSwapDelta sameWindowBuyDelta,) = poolManager.callBeforeSwap(hook, poolKey, true, abi.encode(ALICE));
        assert(sameWindowBuyDelta.getSpecifiedDelta() == int128(0.3 ether));
        poolManager.callAfterSwap(
            hook, poolKey, true, toBalanceDelta(int128(-1 ether), int128(1 ether)), abi.encode(ALICE)
        );

        vm.roll(hook.launchBlock() + 2);
        (, BeforeSwapDelta decayedBuyDelta,) = poolManager.callBeforeSwap(hook, poolKey, true, abi.encode(ALICE));
        assert(decayedBuyDelta.getSpecifiedDelta() == int128(0.29 ether));
        poolManager.callAfterSwap(
            hook, poolKey, true, toBalanceDelta(int128(-1 ether), int128(1 ether)), abi.encode(ALICE)
        );

        vm.roll(hook.launchBlock() + 58);
        (, BeforeSwapDelta baseBuyDelta,) = poolManager.callBeforeSwap(hook, poolKey, true, abi.encode(ALICE));
        assert(baseBuyDelta.getSpecifiedDelta() == int128(0.01 ether));
        poolManager.callAfterSwap(
            hook, poolKey, true, toBalanceDelta(int128(-1 ether), int128(1 ether)), abi.encode(ALICE)
        );

        (, BeforeSwapDelta sellBeforeDelta,) = poolManager.callBeforeSwap(hook, poolKey, false, abi.encode(ALICE));
        assert(sellBeforeDelta.getSpecifiedDelta() == 0);
        (, int128 sellHookDelta) = poolManager.callAfterSwap(
            hook, poolKey, false, toBalanceDelta(int128(-1 ether), int128(1 ether)), abi.encode(ALICE)
        );
        assert(sellHookDelta == int128(0.01 ether));
    }

    function testHookRejectsNewLiquidityAfterLaunch() public {
        poolManager.callBeforeSwap(hook, poolKey, true, abi.encode(ALICE));
        poolManager.callAfterSwap(
            hook, poolKey, true, toBalanceDelta(int128(-1 ether), int128(1 ether)), abi.encode(ALICE)
        );

        vm.expectRevert(DaemonHook.LiquidityAddAfterLaunchUnsupported.selector);
        poolManager.callAfterAddLiquidity(hook, poolKey);
    }

    function testHookRejectsPartialFillPriceLimitsForTaxedSwaps() public {
        vm.expectRevert(DaemonHook.PartialFillPriceLimitUnsupported.selector);
        poolManager.callBeforeSwapWithLimit(hook, poolKey, true, 123_456, abi.encode(ALICE));
    }

    function testHookRejectsBuyOutputsAboveMaxObjectsPerSwap() public {
        poolManager.callBeforeSwap(hook, poolKey, true, abi.encode(ALICE));
        vm.expectRevert(abi.encodeWithSelector(DaemonHook.MaxObjectsPerSwapExceeded.selector, 101, 100));
        poolManager.callAfterSwap(
            hook, poolKey, true, toBalanceDelta(int128(-1 ether), int128(101 ether)), abi.encode(ALICE)
        );
    }

    function testHookMagnitudeSaturatesInsteadOfOverflowing() public {
        vm.deal(address(poolManager), uint256(type(uint128).max));

        poolManager.callAfterSwap(
            hook, poolKey, false, toBalanceDelta(type(int128).min, type(int128).min), abi.encode(ALICE)
        );

        DaemonHook.CorruptionState memory state = hook.corruptionState(poolId);
        assert(state.lastMagnitude == type(uint128).max);
    }

    function testHookSweepsOnlyExcessEth() public {
        vm.deal(address(this), 1 ether);
        uint256 recipientBalanceBefore = address(this).balance;
        (bool success,) = address(hook).call{value: 1 ether}("");
        assert(success);
        assert(address(hook).balance == 1 ether);

        uint256 swept = hook.sweepExcessETH();
        assert(swept == 1 ether);
        assert(address(hook).balance == 0);
        assert(address(this).balance == recipientBalanceBefore);

        vm.expectRevert(NO_EXCESS_ETH);
        hook.sweepExcessETH();
    }

    function testHookRequiresStrictAbiEncodedRecipientHookData() public {
        vm.expectRevert(INVALID_HOOK_DATA_RECIPIENT);
        poolManager.callBeforeSwap(hook, poolKey, true, abi.encodePacked(ALICE));

        vm.expectRevert(INVALID_HOOK_DATA_RECIPIENT);
        poolManager.callBeforeSwap(hook, poolKey, true, abi.encode(ALICE, uint256(1)));

        vm.expectRevert(INVALID_HOOK_DATA_RECIPIENT);
        poolManager.callBeforeSwap(hook, poolKey, true, abi.encode(address(0)));

        bytes memory hookData = abi.encode(ALICE);
        poolManager.callBeforeSwap(hook, poolKey, true, hookData);
        poolManager.callAfterSwap(hook, poolKey, true, toBalanceDelta(int128(-1 ether), int128(1 ether)), hookData);
        poolManager.transferTokenAsPool(token, ALICE, 1 ether);

        assert(token.OwnerDmnsCount(ALICE) == 1);
    }

    function testTraitEntropyIsSealedAndAffectsObjectTraitSchedule() public {
        assert(token.traitEntropy() == 0);
        uint256 objectId = _swapAndMint(ALICE, true, 0, 7);
        uint256 liveTraitWord = token.objectTraitWord(objectId);

        assert(token.traitEntropy() != 0);
        assert(liveTraitWord == DaemonTraits.derive(token.traitEntropy(), objectId));
    }

    function testTokenLevelUriAndRareOverrides() public view {
        string memory uri = token.tokenURI();
        assert(_contains(uri, "data:application/json;base64"));
        assert(token.allowance(ALICE, PERMIT2) == 0);
        assert(keccak256(bytes(DaemonArtData.eyesName(6))) == keccak256(bytes("cyclops")));
        assert(keccak256(bytes(DaemonArtData.monoEyesName(6))) == keccak256(bytes("cyclops")));
        assert(keccak256(bytes(DaemonArtData.accessoryName(42))) == keccak256(bytes("viii")));

        uint256 accessoryCount;
        uint256 laserCount;
        uint256 ghostyCount;
        uint256 overdriveCount;
        uint256[64] memory accessoryById;
        for (uint256 objectId = 1; objectId <= 10_000; ++objectId) {
            DaemonTraitSet memory traits = DaemonTraits.unpack(DaemonTraits.derive(1, objectId));
            uint256 traitWord = DaemonTraits.pack(traits);
            if (DaemonTraits.hasAccessory(traitWord)) {
                accessoryCount++;
                accessoryById[traits.accessory]++;
            }
            if (traits.eyes == 13 || (DaemonTraits.isMono(DaemonTraits.pack(traits)) && traits.eyes == 12)) {
                laserCount++;
            }
            if (traits.mouth == 3) ghostyCount++;
            if (DaemonTraits.isCorruptionOverdrive(traitWord)) overdriveCount++;
        }

        assert(accessoryCount >= 100 && accessoryCount <= 300);
        assert(laserCount >= 100 && laserCount <= 300);
        assert(ghostyCount >= 100 && ghostyCount <= 300);
        assert(overdriveCount >= 50 && overdriveCount <= 150);
        for (uint256 i = 0; i < DaemonArtData.ACCESSORY_COUNT; ++i) {
            assert(accessoryById[i] > 0);
        }

        uint256 overdriveTraitWord = DaemonTraits.pack(
            DaemonTraitSet({
                background: 1,
                daemonType: 0,
                eyes: 0,
                mouth: 0,
                glitchType: 4,
                facePalette: 3,
                shadowPalette: 0,
                accessory: 0,
                flags: 4
            })
        );
        string memory liveAttrs = renderer.attributesJson(
            DaemonRenderRequest({
                objectId: 42,
                originSwapBlock: 123,
                seed: uint256(keccak256("overdrive")),
                traitWord: overdriveTraitWord,
                corruptionState: bytes32(uint256(99)),
                poolId: poolId,
                corruptionEpoch: 7,
                tier: 1,
                frozen: false
            })
        );
        assert(_contains(liveAttrs, "Corruption Intensity"));
        assert(_contains(liveAttrs, "Overdrive"));

        uint256 signalTraitWord = DaemonTraits.pack(
            DaemonTraitSet({
                background: 1,
                daemonType: 0,
                eyes: 0,
                mouth: 0,
                glitchType: 0,
                facePalette: 3,
                shadowPalette: 0,
                accessory: 0,
                flags: 2
            })
        );
        string memory signalAttrs = renderer.attributesJson(
            DaemonRenderRequest({
                objectId: 43,
                originSwapBlock: 123,
                seed: uint256(keccak256("signal")),
                traitWord: signalTraitWord,
                corruptionState: bytes32(uint256(99)),
                poolId: poolId,
                corruptionEpoch: 7,
                tier: 1,
                frozen: false
            })
        );
        assert(_contains(signalAttrs, "Signal"));
        assert(!_contains(signalAttrs, "Accessory"));
    }

    function testExactOutputSwapsAreBlockedForTaxAccounting() public {
        vm.expectRevert(DaemonHook.ExactOutputNotAllowed.selector);
        poolManager.callBeforeSwapExactOutput(hook, poolKey, true, abi.encode(ALICE));
    }

    function _swapAndMint(address recipient, bool zeroForOne, int24 beforeTick, int24 afterTick)
        private
        returns (uint256 objectId)
    {
        _advanceHook(recipient, zeroForOne, beforeTick, afterTick);
        poolManager.transferTokenAsPool(token, recipient, 1 ether);
        objectId = token.OwnerDmn(recipient, token.OwnerDmnsCount(recipient) - 1).id;
    }

    function _swapAndMintMany(address recipient, uint256 count) private returns (uint256[] memory objectIds) {
        objectIds = new uint256[](count);
        for (uint256 i = 0; i < count; ++i) {
            objectIds[i] = _swapAndMint(recipient, true, int24(int256(i)), int24(int256(i + 1)));
        }
    }

    function _advanceHook(address recipient, bool zeroForOne, int24 beforeTick, int24 afterTick) private {
        bytes memory hookData = abi.encode(recipient);
        poolManager.setTick(poolId, beforeTick);
        poolManager.callBeforeSwap(hook, poolKey, zeroForOne, hookData);
        poolManager.setTick(poolId, afterTick);
        poolManager.callAfterSwap(
            hook, poolKey, zeroForOne, toBalanceDelta(int128(-1 ether), int128(1 ether)), hookData
        );
    }

    function _wrap(address owner, uint256 objectId) private returns (uint256 tokenId) {
        vm.prank(owner);
        tokenId = wrapper.wrap(objectId);
        assert(tokenId == objectId);
        assert(wrapper.ownerOf(tokenId) == owner);
        assert(token.OwnerOwns(address(wrapper), objectId));
        assert(token.balanceOf(address(wrapper)) == 1 ether);
    }

    function _deploySaltMinedHook(DaemonPoolManagerMock poolManager_) private returns (DaemonHook minedHook) {
        return _deploySaltMinedHookForToken(poolManager_, token);
    }

    function _deploySaltMinedHookForToken(DaemonPoolManagerMock poolManager_, DaemonToken token_)
        private
        returns (DaemonHook minedHook)
    {
        DaemonHookFactory factory = new DaemonHookFactory();
        bytes memory initCode = abi.encodePacked(
            type(DaemonHook).creationCode,
            abi.encode(IPoolManager(address(poolManager_)), address(token_), address(this))
        );

        (bytes32 salt, address predicted) = _mineHookSalt(address(factory), initCode);
        address deployed = factory.deploy(salt, initCode);

        assert(deployed == predicted);
        minedHook = DaemonHook(payable(deployed));
    }

    function _mineHookSalt(address factory, bytes memory initCode)
        private
        pure
        returns (bytes32 salt, address predicted)
    {
        bytes32 initCodeHash = keccak256(initCode);

        for (uint256 i = 0; i < 1_000_000; ++i) {
            salt = bytes32(i);
            predicted = _computeCreate2(factory, salt, initCodeHash);
            if ((uint160(predicted) & ALL_HOOK_MASK) == REQUIRED_HOOK_FLAGS) return (salt, predicted);
        }

        revert("hook salt not found");
    }

    function _computeCreate2(address factory, bytes32 salt, bytes32 initCodeHash) private pure returns (address) {
        return address(uint160(uint256(keccak256(abi.encodePacked(bytes1(0xff), factory, salt, initCodeHash)))));
    }

    function _poolKeyWithToken(DaemonHook hook_, address token_) private pure returns (PoolKey memory) {
        return PoolKey({
            currency0: Currency.wrap(address(0)),
            currency1: Currency.wrap(token_),
            fee: 0,
            tickSpacing: 60,
            hooks: IHooks(address(hook_))
        });
    }

    function _renderAccessorySvg(uint8 accessoryId, bool mono) private view returns (string memory) {
        uint256 traitWord = DaemonTraits.pack(
            DaemonTraitSet({
                background: 1,
                daemonType: 0,
                eyes: 0,
                mouth: 0,
                glitchType: 0,
                facePalette: 3,
                shadowPalette: 0,
                accessory: accessoryId,
                flags: mono ? 3 : 2
            })
        );

        return renderer.renderSvg(
            DaemonRenderRequest({
                objectId: accessoryId + 1,
                originSwapBlock: 123,
                seed: uint256(keccak256("fixed-accessory")),
                traitWord: traitWord,
                corruptionState: bytes32(0),
                poolId: poolId,
                corruptionEpoch: 0,
                tier: 1,
                frozen: false
            })
        );
    }

    function _assertNormalHolderBacking(address account) private view {
        if (account == address(0) || account == address(this) || account == address(poolManager)) return;
        assert(token.balanceOf(account) / 1 ether == token.OwnerDmnsCount(account));
    }

    function _accessoryId(string memory target) private pure returns (uint8) {
        bytes32 targetHash = keccak256(bytes(target));
        for (uint8 id = 0; id < DaemonArtData.ACCESSORY_COUNT; ++id) {
            if (keccak256(bytes(DaemonArtData.accessoryName(id))) == targetHash) return id;
        }
        revert("missing accessory");
    }

    function _visibleTraitFingerprint(uint256 traitWord) private pure returns (bytes32) {
        DaemonTraitSet memory traits = DaemonTraits.unpack(traitWord);
        bool mono = DaemonTraits.isMono(traitWord);
        bool signal = DaemonTraits.hasAccessory(traitWord);
        bool overdrive = DaemonTraits.isCorruptionOverdrive(traitWord);
        return keccak256(
            abi.encodePacked(
                traits.background,
                traits.daemonType,
                mono ? traits.eyes % DaemonArtData.MONOEYES_COUNT : traits.eyes,
                traits.mouth,
                traits.glitchType,
                mono ? uint8(0) : traits.facePalette,
                signal ? traits.accessory : uint8(0),
                mono,
                signal,
                overdrive
            )
        );
    }

    function _contains(string memory haystack, string memory needle) private pure returns (bool) {
        bytes memory a = bytes(haystack);
        bytes memory b = bytes(needle);
        if (b.length == 0) return true;
        if (b.length > a.length) return false;

        for (uint256 i = 0; i <= a.length - b.length; ++i) {
            bool matched = true;
            for (uint256 j = 0; j < b.length; ++j) {
                if (a[i + j] != b[j]) {
                    matched = false;
                    break;
                }
            }
            if (matched) return true;
        }

        return false;
    }
}
