// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {IHooks} from "../src/npm/@uniswap/v4-core@1.0.2/src/interfaces/IHooks.sol";
import {SwapParams} from "../src/npm/@uniswap/v4-core@1.0.2/src/types/PoolOperation.sol";
import {BalanceDelta} from "../src/npm/@uniswap/v4-core@1.0.2/src/types/BalanceDelta.sol";
import {Currency} from "../src/npm/@uniswap/v4-core@1.0.2/src/types/Currency.sol";
import {PoolKey} from "../src/npm/@uniswap/v4-core@1.0.2/src/types/PoolKey.sol";
import {DaemonHook} from "../src/project/contracts/daemons/DaemonHook.sol";
import {DaemonToken} from "../src/project/contracts/daemons/DaemonToken.sol";

interface DaemonBuy500Vm {
    function envAddress(string calldata name) external returns (address);
    function startBroadcast(address signer) external;
    function stopBroadcast() external;
}

interface IPoolSwapTestBuy500 {
    struct TestSettings {
        bool takeClaims;
        bool settleUsingBurn;
    }

    function swap(PoolKey memory key, SwapParams memory params, TestSettings memory testSettings, bytes memory hookData)
        external
        payable
        returns (BalanceDelta delta);
}

/// @notice Exercises repeated exact-input DAEMON buys against the V3 compact-range mint path.
contract SepoliaDaemonBuy500BoundaryBatch {
    DaemonBuy500Vm private constant vm = DaemonBuy500Vm(address(uint160(uint256(keccak256("hevm cheat code")))));

    uint256 public constant SEPOLIA_CHAIN_ID = 11_155_111;
    address public constant SEPOLIA_POOL_SWAP_TEST = 0x9B6b46e2c869aa39918Db7f52f5557FE577B6eEe;

    uint24 public constant FEE = 0;
    int24 public constant TICK_SPACING = 60;
    uint160 public constant MIN_SQRT_PRICE_PLUS_ONE = 4_295_128_740;
    uint256 public constant ETH_VALUE_PER_SWAP = 0.002 ether;

    error WrongChain(uint256 chainId);
    error BuyerHasNoObject(address buyer);
    error HookStateDidNotChange(uint256 step);
    error LiveUriDidNotMutate(uint256 step);
    error UnexpectedObjectDelta(uint256 actualDelta, uint256 expectedMinimum);

    struct StepResult {
        int128 amount0;
        int128 amount1;
        uint256 balanceBefore;
        uint256 balanceAfter;
        uint256 objectCountBefore;
        uint256 objectCountAfter;
        uint256 totalObjectsBefore;
        uint256 totalObjectsAfter;
        bytes32 uriHashBefore;
        bytes32 uriHashAfter;
        bytes32 hookStateBefore;
        bytes32 hookStateAfter;
        uint64 hookEpochBefore;
        uint64 hookEpochAfter;
    }

    struct BatchResult {
        address buyer;
        uint256 trackedObjectId;
        uint256 balanceBefore;
        uint256 balanceAfter;
        uint256 objectCountBefore;
        uint256 objectCountAfter;
        uint256 totalObjectsBefore;
        uint256 totalObjectsAfter;
        uint256 globalMintNonceBefore;
        uint256 globalMintNonceAfter;
        StepResult[5] steps;
    }

    function run() external returns (BatchResult memory result) {
        if (block.chainid != SEPOLIA_CHAIN_ID) revert WrongChain(block.chainid);

        address buyer = vm.envAddress("BUYER");
        DaemonToken token = DaemonToken(vm.envAddress("DAEMON_TOKEN"));
        DaemonHook hook = DaemonHook(payable(vm.envAddress("DAEMON_HOOK")));
        PoolKey memory key = poolKey(token, hook);

        uint256 objectCountBefore = token.OwnerDmnsCount(buyer);
        if (objectCountBefore == 0) revert BuyerHasNoObject(buyer);
        uint256 trackedObjectId = token.OwnerDmn(buyer, 0).id;

        result.buyer = buyer;
        result.trackedObjectId = trackedObjectId;
        result.balanceBefore = token.balanceOf(buyer);
        result.objectCountBefore = objectCountBefore;
        result.totalObjectsBefore = token.DmnsTotalCount();
        result.globalMintNonceBefore = token.globalMintNonce();

        vm.startBroadcast(buyer);
        for (uint256 i = 0; i < 5; i++) {
            result.steps[i] = _buyExactInput(token, hook, key, buyer, trackedObjectId, i + 1);
        }
        vm.stopBroadcast();

        result.balanceAfter = token.balanceOf(buyer);
        result.objectCountAfter = token.OwnerDmnsCount(buyer);
        result.totalObjectsAfter = token.DmnsTotalCount();
        result.globalMintNonceAfter = token.globalMintNonce();

        uint256 objectDelta = result.objectCountAfter - result.objectCountBefore;
        if (objectDelta == 0) revert UnexpectedObjectDelta(objectDelta, 1);
    }

    function _buyExactInput(
        DaemonToken token,
        DaemonHook,
        PoolKey memory key,
        address buyer,
        uint256 trackedObjectId,
        uint256 step
    ) private returns (StepResult memory result) {
        result.balanceBefore = token.balanceOf(buyer);
        result.objectCountBefore = token.OwnerDmnsCount(buyer);
        result.totalObjectsBefore = token.DmnsTotalCount();
        result.uriHashBefore = keccak256(bytes(token.objectURI(trackedObjectId)));
        (, result.hookStateBefore, result.hookEpochBefore) = token.currentCorruptionSnapshot();

        BalanceDelta delta = IPoolSwapTestBuy500(SEPOLIA_POOL_SWAP_TEST).swap{value: ETH_VALUE_PER_SWAP}(
            key,
            SwapParams({
                zeroForOne: true,
                amountSpecified: -int256(ETH_VALUE_PER_SWAP),
                sqrtPriceLimitX96: MIN_SQRT_PRICE_PLUS_ONE
            }),
            IPoolSwapTestBuy500.TestSettings({takeClaims: false, settleUsingBurn: false}),
            abi.encode(buyer)
        );

        result.amount0 = delta.amount0();
        result.amount1 = delta.amount1();

        result.balanceAfter = token.balanceOf(buyer);
        result.objectCountAfter = token.OwnerDmnsCount(buyer);
        result.totalObjectsAfter = token.DmnsTotalCount();
        result.uriHashAfter = keccak256(bytes(token.objectURI(trackedObjectId)));
        (, result.hookStateAfter, result.hookEpochAfter) = token.currentCorruptionSnapshot();

        if (result.hookStateAfter == result.hookStateBefore || result.hookEpochAfter <= result.hookEpochBefore) {
            revert HookStateDidNotChange(step);
        }
        if (result.uriHashAfter == result.uriHashBefore) revert LiveUriDidNotMutate(step);
    }

    function poolKey(DaemonToken token, DaemonHook hook) public pure returns (PoolKey memory key) {
        key = PoolKey({
            currency0: Currency.wrap(address(0)),
            currency1: Currency.wrap(address(token)),
            fee: FEE,
            tickSpacing: TICK_SPACING,
            hooks: IHooks(address(hook))
        });
    }
}
