// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {IHooks} from "../src/npm/@uniswap/v4-core@1.0.2/src/interfaces/IHooks.sol";
import {SwapParams} from "../src/npm/@uniswap/v4-core@1.0.2/src/types/PoolOperation.sol";
import {BalanceDelta} from "../src/npm/@uniswap/v4-core@1.0.2/src/types/BalanceDelta.sol";
import {Currency} from "../src/npm/@uniswap/v4-core@1.0.2/src/types/Currency.sol";
import {PoolKey} from "../src/npm/@uniswap/v4-core@1.0.2/src/types/PoolKey.sol";
import {DaemonHook} from "../src/project/contracts/daemons/DaemonHook.sol";
import {DaemonToken} from "../src/project/contracts/daemons/DaemonToken.sol";

interface DaemonSwapOnlyVm {
    function envAddress(string calldata name) external returns (address);
    function startBroadcast(address signer) external;
    function stopBroadcast() external;
}

interface IPoolSwapTest {
    struct TestSettings {
        bool takeClaims;
        bool settleUsingBurn;
    }

    function swap(PoolKey memory key, SwapParams memory params, TestSettings memory testSettings, bytes memory hookData)
        external
        payable
        returns (BalanceDelta delta);
}

/// @notice Performs one additional buyer swap and proves live ERC20 object art mutates.
contract SepoliaDaemonSwapOnlySmoke {
    DaemonSwapOnlyVm private constant vm = DaemonSwapOnlyVm(address(uint160(uint256(keccak256("hevm cheat code")))));

    uint256 public constant SEPOLIA_CHAIN_ID = 11_155_111;
    address public constant SEPOLIA_POOL_SWAP_TEST = 0x9B6b46e2c869aa39918Db7f52f5557FE577B6eEe;

    uint24 public constant FEE = 0;
    int24 public constant TICK_SPACING = 60;
    uint256 public constant BUY_ETH_AMOUNT = 0.00002 ether;
    uint160 public constant MIN_SQRT_PRICE_PLUS_ONE = 4_295_128_740;

    error WrongChain(uint256 chainId);
    error BuyerHasNoObject(address buyer);
    error HookStateDidNotChange();
    error LiveUriDidNotMutate();
    error BuyerReceivedNoTokens();

    struct Result {
        address buyer;
        uint256 objectId;
        uint256 buyerBalanceBefore;
        uint256 buyerBalanceAfter;
        uint256 buyerObjectCountBefore;
        uint256 buyerObjectCountAfter;
        bytes32 uriHashBefore;
        bytes32 uriHashAfter;
        bytes32 hookStateBefore;
        bytes32 hookStateAfter;
        uint64 hookEpochBefore;
        uint64 hookEpochAfter;
    }

    function run() external returns (Result memory result) {
        if (block.chainid != SEPOLIA_CHAIN_ID) revert WrongChain(block.chainid);

        address buyer = vm.envAddress("BUYER");
        DaemonToken token = DaemonToken(vm.envAddress("DAEMON_TOKEN"));
        DaemonHook hook = DaemonHook(payable(vm.envAddress("DAEMON_HOOK")));

        uint256 objectCountBefore = token.OwnerDmnsCount(buyer);
        if (objectCountBefore == 0) revert BuyerHasNoObject(buyer);
        uint256 objectId = token.OwnerDmn(buyer, 0).id;
        bytes32 uriHashBefore = keccak256(bytes(token.objectURI(objectId)));
        uint256 balanceBefore = token.balanceOf(buyer);
        (, bytes32 hookStateBefore, uint64 hookEpochBefore) = token.currentCorruptionSnapshot();

        vm.startBroadcast(buyer);
        IPoolSwapTest(SEPOLIA_POOL_SWAP_TEST).swap{value: BUY_ETH_AMOUNT}(
            poolKey(token, hook),
            SwapParams({
                zeroForOne: true, amountSpecified: -int256(BUY_ETH_AMOUNT), sqrtPriceLimitX96: MIN_SQRT_PRICE_PLUS_ONE
            }),
            IPoolSwapTest.TestSettings({takeClaims: false, settleUsingBurn: false}),
            abi.encode(buyer)
        );
        vm.stopBroadcast();

        uint256 balanceAfter = token.balanceOf(buyer);
        uint256 objectCountAfter = token.OwnerDmnsCount(buyer);
        (, bytes32 hookStateAfter, uint64 hookEpochAfter) = token.currentCorruptionSnapshot();
        bytes32 uriHashAfter = keccak256(bytes(token.objectURI(objectId)));

        if (balanceAfter <= balanceBefore) revert BuyerReceivedNoTokens();
        if (hookStateAfter == hookStateBefore || hookEpochAfter <= hookEpochBefore) revert HookStateDidNotChange();
        if (uriHashAfter == uriHashBefore) revert LiveUriDidNotMutate();

        result = Result({
            buyer: buyer,
            objectId: objectId,
            buyerBalanceBefore: balanceBefore,
            buyerBalanceAfter: balanceAfter,
            buyerObjectCountBefore: objectCountBefore,
            buyerObjectCountAfter: objectCountAfter,
            uriHashBefore: uriHashBefore,
            uriHashAfter: uriHashAfter,
            hookStateBefore: hookStateBefore,
            hookStateAfter: hookStateAfter,
            hookEpochBefore: hookEpochBefore,
            hookEpochAfter: hookEpochAfter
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
