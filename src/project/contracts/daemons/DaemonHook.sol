// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {BaseHook} from "@openzeppelin/uniswap-hooks/src/base/BaseHook.sol";
import {IPoolManager, SwapParams, ModifyLiquidityParams} from "@uniswap/v4-core/src/interfaces/IPoolManager.sol";
import {Hooks} from "@uniswap/v4-core/src/libraries/Hooks.sol";
import {PoolId, PoolIdLibrary} from "@uniswap/v4-core/src/types/PoolId.sol";
import {PoolKey} from "@uniswap/v4-core/src/types/PoolKey.sol";
import {Currency, CurrencyLibrary} from "@uniswap/v4-core/src/types/Currency.sol";
import {BalanceDelta, BalanceDeltaLibrary} from "@uniswap/v4-core/src/types/BalanceDelta.sol";
import {
    BeforeSwapDelta,
    BeforeSwapDeltaLibrary,
    toBeforeSwapDelta
} from "@uniswap/v4-core/src/types/BeforeSwapDelta.sol";
import {IRandomSeedProvider} from "../library/IRandomSeedProvider.sol";
import {IStartableToken} from "../token/IStartableToken.sol";
import {IDaemonToken} from "./IDaemonToken.sol";

/// @notice Uniswap v4 hook that turns pool-level swap activity into DAEMONS corruption state.
contract DaemonHook is BaseHook, IRandomSeedProvider {
    using BalanceDeltaLibrary for BalanceDelta;
    using PoolIdLibrary for PoolKey;
    using CurrencyLibrary for Currency;

    enum MutationMode {
        EverySwap,
        Cadence,
        Magnitude,
        Hybrid
    }

    struct CorruptionState {
        bytes32 state;
        uint64 epoch;
        uint64 swapCount;
        uint64 zeroForOneCount;
        uint64 oneForZeroCount;
        int24 lastTick;
        int24 lastTickDelta;
        uint128 lastMagnitude;
    }

    bytes32 private constant POOLS_SLOT = bytes32(uint256(6));
    uint256 public constant TOTAL_BIPS = 10_000;
    uint256 public constant MAX_OBJECTS_PER_SWAP = 100;
    uint24 public constant REQUIRED_POOL_FEE = 0;
    int24 public constant REQUIRED_TICK_SPACING = 60;

    IDaemonToken public daemonToken;
    IStartableToken public startableToken;

    uint256 private _randomSeed;
    bytes32 public latestPoolId;
    bytes32 public canonicalPoolId;
    address public immutable launchFeeRecipient;
    uint256 public accruedLaunchFees;

    MutationMode public mutationMode = MutationMode.EverySwap;
    uint64 public mutationCadence = 1;
    uint128 public magnitudeGate;

    bool public constant launchFeesEnabled = true;
    uint16 public constant baseBuyTaxBps = 100;
    uint16 public constant baseSellTaxBps = 100;
    uint16 public constant sniperStartTaxBps = 3000;
    uint16 public constant sniperDecayBpsPerStep = 100;
    uint16 public constant sniperDecayBlocksPerStep = 2;
    uint256 public launchBlock;

    mapping(bytes32 poolId => CorruptionState state) private _corruption;
    mapping(bytes32 poolId => int24 tick) private _beforeSwapTick;
    mapping(bytes32 poolId => uint256 ethFee) private _pendingBuyEthFee;

    error ExactOutputNotAllowed();
    error TaxCurrencyNotEth();
    error TaxTooLarge();
    error InvalidFeeRecipient();
    error InvalidDaemonToken();
    error NonCanonicalDaemonPool(bytes32 poolId, bytes32 canonicalPoolId);
    error PartialFillPriceLimitUnsupported();
    error NoLaunchFees();
    error MaxObjectsPerSwapExceeded(uint256 objectsRequested, uint256 maxObjects);
    error UnsupportedPoolFee(uint24 fee);
    error UnsupportedTickSpacing(int24 tickSpacing);
    error UnsupportedCurrencyOrder();
    error LiquidityAddAfterLaunchUnsupported();
    error NoExcessETH();
    error InvalidHookDataRecipient();

    event CanonicalPoolSet(bytes32 indexed poolId);
    event DaemonTokenSet(address indexed token);
    event TradingLaunched(uint256 indexed launchBlock);
    event LaunchFeesAccrued(bytes32 indexed poolId, uint256 amount, uint256 totalAccrued);
    event LaunchFeesClaimed(address indexed recipient, uint256 amount);
    event SwapEthTax(
        bytes32 indexed poolId,
        address indexed sender,
        address indexed recipient,
        bool isBuy,
        uint16 taxBps,
        uint256 ethFee
    );
    event CorruptionMutated(
        bytes32 indexed poolId,
        bytes32 indexed state,
        uint64 indexed epoch,
        uint64 swapCount,
        bool zeroForOne,
        int128 amount0,
        int128 amount1,
        int24 tickDelta,
        uint128 magnitude
    );

    constructor(IPoolManager poolManager_, address tokenAddress, address feeRecipient) BaseHook(poolManager_) {
        if (tokenAddress == address(0)) revert InvalidDaemonToken();
        if (feeRecipient == address(0)) revert InvalidFeeRecipient();
        daemonToken = IDaemonToken(tokenAddress);
        startableToken = IStartableToken(tokenAddress);
        launchFeeRecipient = feeRecipient;
        _randomSeed = uint256(keccak256(abi.encodePacked("DAEMON_HOOK_V3", block.chainid, address(this), block.number)));
        emit DaemonTokenSet(tokenAddress);
    }

    receive() external payable {}

    function randomSeed() external view override returns (uint256) {
        return _randomSeed;
    }

    function corruptionSnapshot(bytes32 poolId) external view returns (bytes32 state, uint64 epoch) {
        CorruptionState storage corruption = _corruption[poolId];
        return (corruption.state, corruption.epoch);
    }

    function corruptionState(bytes32 poolId) external view returns (CorruptionState memory) {
        return _corruption[poolId];
    }

    function claimLaunchFees() external returns (uint256 amount) {
        amount = accruedLaunchFees;
        if (amount == 0) revert NoLaunchFees();
        accruedLaunchFees = 0;
        _safeTransferETH(launchFeeRecipient, amount);
        emit LaunchFeesClaimed(launchFeeRecipient, amount);
    }

    function sweepExcessETH() external returns (uint256 amount) {
        uint256 balance = address(this).balance;
        uint256 reserved = accruedLaunchFees;
        if (balance <= reserved) revert NoExcessETH();
        amount = balance - reserved;
        _safeTransferETH(launchFeeRecipient, amount);
    }

    function getHookPermissions() public pure override returns (Hooks.Permissions memory) {
        return Hooks.Permissions({
            beforeInitialize: false,
            afterInitialize: false,
            beforeAddLiquidity: false,
            afterAddLiquidity: true,
            beforeRemoveLiquidity: false,
            afterRemoveLiquidity: false,
            beforeSwap: true,
            afterSwap: true,
            beforeDonate: false,
            afterDonate: false,
            beforeSwapReturnDelta: true,
            afterSwapReturnDelta: true,
            afterAddLiquidityReturnDelta: false,
            afterRemoveLiquidityReturnDelta: false
        });
    }

    function _afterAddLiquidity(
        address,
        PoolKey calldata key,
        ModifyLiquidityParams calldata,
        BalanceDelta,
        BalanceDelta,
        bytes calldata
    ) internal override returns (bytes4, BalanceDelta) {
        if (_isDaemonPool(key)) {
            if (launchBlock != 0) {
                revert LiquidityAddAfterLaunchUnsupported();
            }
            _requireLaunchPoolShape(key);
            bytes32 poolId = _canonicalDaemonPoolId(key);
            latestPoolId = poolId;
            daemonToken.setActivePoolId(poolId);
            if (!startableToken.isStarted()) startableToken.start(address(poolManager));
        }
        return (BaseHook.afterAddLiquidity.selector, BalanceDelta.wrap(0));
    }

    function _beforeSwap(address sender, PoolKey calldata key, SwapParams calldata params, bytes calldata hookData)
        internal
        override
        returns (bytes4, BeforeSwapDelta, uint24)
    {
        if (_isDaemonPool(key)) {
            _requireLaunchPoolShape(key);
            bytes32 poolId = _canonicalDaemonPoolId(key);
            _beforeSwapTick[poolId] = _readPoolTick(PoolId.wrap(poolId));
            if (params.amountSpecified > 0) revert ExactOutputNotAllowed();
            if (!_usesNoPartialFillPriceLimit(params)) revert PartialFillPriceLimitUnsupported();

            address recipient = _recipient(sender, hookData);
            bool isBuy = _isDaemonOutput(key, params);
            if (isBuy) {
                if (launchFeesEnabled && launchBlock == 0) {
                    launchBlock = block.number;
                    emit TradingLaunched(block.number);
                }

                uint16 taxBps = effectiveTaxBps(true, sender, recipient);
                uint256 ethFee = (_exactInputAmount(params) * taxBps) / TOTAL_BIPS;
                if (ethFee != 0) {
                    _pendingBuyEthFee[poolId] = ethFee;
                    emit SwapEthTax(poolId, sender, recipient, true, taxBps, ethFee);
                    return (BaseHook.beforeSwap.selector, toBeforeSwapDelta(_toInt128(ethFee), 0), 0);
                }
            }
        }
        return (BaseHook.beforeSwap.selector, BeforeSwapDeltaLibrary.ZERO_DELTA, 0);
    }

    function effectiveTaxBps(bool isBuy, address, address) public view returns (uint16) {
        uint16 baseBps = isBuy ? baseBuyTaxBps : baseSellTaxBps;
        if (!isBuy) return baseBps;
        if (!launchFeesEnabled) return baseBps;
        if (launchBlock == 0 || block.number < launchBlock) return baseBps;

        uint256 stepsElapsed = (block.number - launchBlock) / sniperDecayBlocksPerStep;
        uint256 decayed = uint256(sniperDecayBpsPerStep) * stepsElapsed;
        uint256 sniperBps = decayed >= sniperStartTaxBps ? 0 : uint256(sniperStartTaxBps) - decayed;
        if (sniperBps < baseBps) return baseBps;
        return uint16(sniperBps);
    }

    function _afterSwap(
        address sender,
        PoolKey calldata key,
        SwapParams calldata params,
        BalanceDelta delta,
        bytes calldata hookData
    ) internal override returns (bytes4, int128) {
        if (!_isDaemonPool(key)) return (BaseHook.afterSwap.selector, 0);

        _requireLaunchPoolShape(key);
        bytes32 poolId = _canonicalDaemonPoolId(key);
        int24 beforeTick = _beforeSwapTick[poolId];
        int24 afterTick = _readPoolTick(PoolId.wrap(poolId));
        int24 tickDelta = _clampTickDelta(int256(afterTick) - int256(beforeTick));
        int128 amount0 = delta.amount0();
        int128 amount1 = delta.amount1();
        uint128 magnitude = _combinedMagnitude(amount0, amount1);
        address recipient = _recipient(sender, hookData);
        bool isBuy = _isDaemonOutput(key, params);

        CorruptionState storage corruption = _corruption[poolId];
        bytes32 previous = corruption.state;
        if (previous == bytes32(0)) previous = keccak256(abi.encodePacked("DAEMON_CORRUPTION_GENESIS", poolId));

        unchecked {
            corruption.swapCount += 1;
            if (params.zeroForOne) corruption.zeroForOneCount += 1;
            else corruption.oneForZeroCount += 1;
        }

        corruption.state = keccak256(
            abi.encode(
                "DAEMON_CORRUPTION_V3",
                poolId,
                previous,
                params.zeroForOne,
                amount0,
                amount1,
                tickDelta,
                block.number,
                corruption.swapCount
            )
        );
        corruption.lastTick = afterTick;
        corruption.lastTickDelta = tickDelta;
        corruption.lastMagnitude = magnitude;

        if (_shouldAdvanceEpoch(corruption.swapCount, magnitude)) {
            unchecked {
                corruption.epoch += 1;
            }
        }

        latestPoolId = poolId;
        _randomSeed = uint256(corruption.state);
        daemonToken.setActivePoolId(poolId);
        daemonToken.sealTraitEntropy(poolId, corruption.state);
        if (isBuy) {
            uint256 daemonAmount = _daemonAmount(key, delta);
            if (daemonAmount > 0) {
                daemonToken.registerMintContext(
                    recipient, daemonAmount, _maxObjectsForDaemonOutput(daemonAmount), poolId, corruption.state
                );
            }
        }

        emit CorruptionMutated(
            poolId,
            corruption.state,
            corruption.epoch,
            corruption.swapCount,
            params.zeroForOne,
            amount0,
            amount1,
            tickDelta,
            magnitude
        );

        int128 hookDelta;
        if (isBuy) {
            uint256 buyEthFee = _pendingBuyEthFee[poolId];
            if (buyEthFee != 0) {
                delete _pendingBuyEthFee[poolId];
                _takeAndAccrueEthTax(poolId, key, buyEthFee);
            }
        } else {
            uint16 taxBps = effectiveTaxBps(false, sender, recipient);
            uint256 ethOutput = _quoteAmount(key, delta);
            uint256 sellEthFee = (ethOutput * taxBps) / TOTAL_BIPS;
            if (sellEthFee != 0) {
                _takeAndAccrueEthTax(poolId, key, sellEthFee);
                emit SwapEthTax(poolId, sender, recipient, false, taxBps, sellEthFee);
                hookDelta = _toInt128(sellEthFee);
            }
        }

        return (BaseHook.afterSwap.selector, hookDelta);
    }

    function _isDaemonPool(PoolKey calldata key) private view returns (bool) {
        address tokenAddress = address(daemonToken);
        return address(key.hooks) == address(this) && tokenAddress != address(0)
            && (Currency.unwrap(key.currency0) == tokenAddress || Currency.unwrap(key.currency1) == tokenAddress);
    }

    function _canonicalDaemonPoolId(PoolKey calldata key) private returns (bytes32 poolId) {
        poolId = PoolId.unwrap(key.toId());
        bytes32 current = canonicalPoolId;
        if (current == bytes32(0)) {
            canonicalPoolId = poolId;
            emit CanonicalPoolSet(poolId);
        } else if (current != poolId) {
            revert NonCanonicalDaemonPool(poolId, current);
        }
    }

    function _recipient(address, bytes calldata hookData) private pure returns (address recipient) {
        if (hookData.length != 32) revert InvalidHookDataRecipient();
        recipient = abi.decode(hookData, (address));
        if (recipient == address(0)) revert InvalidHookDataRecipient();
    }

    function _isDaemonOutput(PoolKey calldata key, SwapParams calldata params) private view returns (bool) {
        bool daemonIsCurrency0 = Currency.unwrap(key.currency0) == address(daemonToken);
        return daemonIsCurrency0 ? !params.zeroForOne : params.zeroForOne;
    }

    function _daemonAmount(PoolKey calldata key, BalanceDelta delta) private view returns (uint256) {
        int128 daemonDelta = Currency.unwrap(key.currency0) == address(daemonToken) ? delta.amount0() : delta.amount1();
        return uint256(_magnitude(daemonDelta));
    }

    function _quoteAmount(PoolKey calldata key, BalanceDelta delta) private view returns (uint256) {
        int128 quoteDelta = Currency.unwrap(key.currency0) == address(daemonToken) ? delta.amount1() : delta.amount0();
        return uint256(_magnitude(quoteDelta));
    }

    function _quoteCurrency(PoolKey calldata key) private view returns (Currency) {
        return Currency.unwrap(key.currency0) == address(daemonToken) ? key.currency1 : key.currency0;
    }

    function _requireEthQuote(PoolKey calldata key) private view {
        if (!_quoteCurrency(key).isAddressZero()) revert TaxCurrencyNotEth();
    }

    function _requireLaunchPoolShape(PoolKey calldata key) private view {
        _requireEthQuote(key);
        if (!key.currency0.isAddressZero() || Currency.unwrap(key.currency1) != address(daemonToken)) {
            revert UnsupportedCurrencyOrder();
        }
        if (key.fee != REQUIRED_POOL_FEE) revert UnsupportedPoolFee(key.fee);
        if (key.tickSpacing != REQUIRED_TICK_SPACING) revert UnsupportedTickSpacing(key.tickSpacing);
    }

    function _usesNoPartialFillPriceLimit(SwapParams calldata params) private pure returns (bool) {
        if (params.sqrtPriceLimitX96 == 0) return true;
        if (params.zeroForOne) return params.sqrtPriceLimitX96 == 4_295_128_740;
        return params.sqrtPriceLimitX96 == 1_461_446_703_485_210_103_287_273_052_203_988_822_378_723_970_341;
    }

    function _maxObjectsForDaemonOutput(uint256 daemonAmount) private pure returns (uint256) {
        if (daemonAmount == 0) return 0;
        uint256 objectsRequested = ((daemonAmount - 1) / 1e18) + 1;
        if (objectsRequested > MAX_OBJECTS_PER_SWAP) {
            revert MaxObjectsPerSwapExceeded(objectsRequested, MAX_OBJECTS_PER_SWAP);
        }
        return objectsRequested;
    }

    function _shouldAdvanceEpoch(uint64 swapCount, uint128 magnitude) private view returns (bool) {
        if (mutationMode == MutationMode.EverySwap) return true;
        if (mutationMode == MutationMode.Cadence) return swapCount % mutationCadence == 0;
        if (mutationMode == MutationMode.Magnitude) return magnitudeGate == 0 || magnitude >= magnitudeGate;
        return swapCount % mutationCadence == 0 || (magnitudeGate != 0 && magnitude >= magnitudeGate);
    }

    function _magnitude(int128 amount) private pure returns (uint128) {
        if (amount == type(int128).min) return uint128(1) << 127;
        return uint128(amount < 0 ? -amount : amount);
    }

    function _combinedMagnitude(int128 amount0, int128 amount1) private pure returns (uint128) {
        uint128 first = _magnitude(amount0);
        uint128 second = _magnitude(amount1);
        unchecked {
            uint128 sum = first + second;
            if (sum < first) return type(uint128).max;
            return sum;
        }
    }

    function _clampTickDelta(int256 tickDelta) private pure returns (int24) {
        if (tickDelta > type(int24).max) return type(int24).max;
        if (tickDelta < type(int24).min) return type(int24).min;
        return int24(tickDelta);
    }

    function _exactInputAmount(SwapParams calldata params) private pure returns (uint256) {
        return uint256(-params.amountSpecified);
    }

    function _toInt128(uint256 amount) private pure returns (int128) {
        if (amount > uint256(uint128(type(int128).max))) revert TaxTooLarge();
        return int128(uint128(amount));
    }

    function _takeAndAccrueEthTax(bytes32 poolId, PoolKey calldata key, uint256 amount) private {
        poolManager.take(_quoteCurrency(key), address(this), amount);
        accruedLaunchFees += amount;
        emit LaunchFeesAccrued(poolId, amount, accruedLaunchFees);
    }

    function _safeTransferETH(address to, uint256 amount) private {
        (bool success,) = to.call{value: amount}("");
        require(success, "ETH transfer failed");
    }

    function _readPoolTick(PoolId poolId) private view returns (int24 tick) {
        bytes32 stateSlot = keccak256(abi.encodePacked(PoolId.unwrap(poolId), POOLS_SLOT));
        try poolManager.extsload(stateSlot) returns (bytes32 data) {
            assembly ("memory-safe") {
                tick := signextend(2, shr(160, data))
            }
        } catch {
            tick = _corruption[PoolId.unwrap(poolId)].lastTick;
        }
    }
}
