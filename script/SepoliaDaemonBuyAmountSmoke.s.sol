// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {IHooks} from "../src/npm/@uniswap/v4-core@1.0.2/src/interfaces/IHooks.sol";
import {SwapParams} from "../src/npm/@uniswap/v4-core@1.0.2/src/types/PoolOperation.sol";
import {BalanceDelta} from "../src/npm/@uniswap/v4-core@1.0.2/src/types/BalanceDelta.sol";
import {Currency} from "../src/npm/@uniswap/v4-core@1.0.2/src/types/Currency.sol";
import {PoolKey} from "../src/npm/@uniswap/v4-core@1.0.2/src/types/PoolKey.sol";
import {DaemonHook} from "../src/project/contracts/daemons/DaemonHook.sol";
import {DaemonToken} from "../src/project/contracts/daemons/DaemonToken.sol";

interface DaemonBuyAmountVm {
    function envAddress(string calldata name) external returns (address);
    function envOr(string calldata name, uint256 defaultValue) external returns (uint256);
    function startBroadcast(address signer) external;
    function stopBroadcast() external;
}

interface IPoolSwapTestBuyAmount {
    struct TestSettings {
        bool takeClaims;
        bool settleUsingBurn;
    }

    function swap(PoolKey memory key, SwapParams memory params, TestSettings memory testSettings, bytes memory hookData)
        external
        payable
        returns (BalanceDelta delta);
}

/// @notice Performs one exact-input V3 DAEMON buy for a configurable ETH amount.
contract SepoliaDaemonBuyAmountSmoke {
    DaemonBuyAmountVm private constant vm = DaemonBuyAmountVm(address(uint160(uint256(keccak256("hevm cheat code")))));

    uint256 public constant SEPOLIA_CHAIN_ID = 11_155_111;
    address public constant SEPOLIA_POOL_SWAP_TEST = 0x9B6b46e2c869aa39918Db7f52f5557FE577B6eEe;

    uint24 public constant FEE = 0;
    int24 public constant TICK_SPACING = 60;
    uint160 public constant MIN_SQRT_PRICE_PLUS_ONE = 4_295_128_740;

    error WrongChain(uint256 chainId);
    error BuyerReceivedNoTokens(address buyer);
    error BuyerReceivedNoObjects(address buyer);
    error HookStateDidNotChange();
    error ObjectUriEmpty();

    struct Result {
        address buyer;
        uint256 buyEthAmount;
        int128 amount0;
        int128 amount1;
        uint256 buyerTokenBalanceBefore;
        uint256 buyerTokenBalanceAfter;
        uint256 buyerTokenDelta;
        uint256 buyerObjectCountBefore;
        uint256 buyerObjectCountAfter;
        uint256 buyerObjectDelta;
        uint256 totalObjectsBefore;
        uint256 totalObjectsAfter;
        bytes32 hookStateBefore;
        bytes32 hookStateAfter;
        uint64 hookEpochBefore;
        uint64 hookEpochAfter;
        uint256 firstNewObjectId;
        uint256 lastNewObjectId;
        uint256 lastObjectUriLength;
    }

    function run() external returns (Result memory result) {
        if (block.chainid != SEPOLIA_CHAIN_ID) revert WrongChain(block.chainid);

        address buyer = vm.envAddress("BUYER");
        DaemonToken token = DaemonToken(vm.envAddress("DAEMON_TOKEN"));
        DaemonHook hook = DaemonHook(payable(vm.envAddress("DAEMON_HOOK")));
        uint256 buyEthAmount = vm.envOr("BUY_ETH_AMOUNT_WEI", uint256(0.00102 ether));

        uint256 balanceBefore = token.balanceOf(buyer);
        uint256 objectCountBefore = token.OwnerDmnsCount(buyer);
        uint256 totalObjectsBefore = token.DmnsTotalCount();
        (, bytes32 hookStateBefore, uint64 hookEpochBefore) = token.currentCorruptionSnapshot();

        vm.startBroadcast(buyer);
        BalanceDelta delta = IPoolSwapTestBuyAmount(SEPOLIA_POOL_SWAP_TEST).swap{value: buyEthAmount}(
            poolKey(token, hook),
            SwapParams({
                zeroForOne: true, amountSpecified: -int256(buyEthAmount), sqrtPriceLimitX96: MIN_SQRT_PRICE_PLUS_ONE
            }),
            IPoolSwapTestBuyAmount.TestSettings({takeClaims: false, settleUsingBurn: false}),
            abi.encode(buyer)
        );
        vm.stopBroadcast();

        uint256 balanceAfter = token.balanceOf(buyer);
        uint256 objectCountAfter = token.OwnerDmnsCount(buyer);
        uint256 totalObjectsAfter = token.DmnsTotalCount();
        (, bytes32 hookStateAfter, uint64 hookEpochAfter) = token.currentCorruptionSnapshot();

        if (balanceAfter <= balanceBefore) revert BuyerReceivedNoTokens(buyer);
        if (objectCountAfter <= objectCountBefore) revert BuyerReceivedNoObjects(buyer);
        if (hookStateAfter == hookStateBefore || hookEpochAfter <= hookEpochBefore) revert HookStateDidNotChange();

        uint256 firstNewObjectId = token.OwnerDmn(buyer, objectCountBefore).id;
        uint256 lastNewObjectId = token.OwnerDmn(buyer, objectCountAfter - 1).id;
        uint256 lastObjectUriLength = bytes(token.objectURI(lastNewObjectId)).length;
        if (lastObjectUriLength == 0) revert ObjectUriEmpty();

        result = Result({
            buyer: buyer,
            buyEthAmount: buyEthAmount,
            amount0: delta.amount0(),
            amount1: delta.amount1(),
            buyerTokenBalanceBefore: balanceBefore,
            buyerTokenBalanceAfter: balanceAfter,
            buyerTokenDelta: balanceAfter - balanceBefore,
            buyerObjectCountBefore: objectCountBefore,
            buyerObjectCountAfter: objectCountAfter,
            buyerObjectDelta: objectCountAfter - objectCountBefore,
            totalObjectsBefore: totalObjectsBefore,
            totalObjectsAfter: totalObjectsAfter,
            hookStateBefore: hookStateBefore,
            hookStateAfter: hookStateAfter,
            hookEpochBefore: hookEpochBefore,
            hookEpochAfter: hookEpochAfter,
            firstNewObjectId: firstNewObjectId,
            lastNewObjectId: lastNewObjectId,
            lastObjectUriLength: lastObjectUriLength
        });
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
