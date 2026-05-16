// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {IHooks} from "../src/npm/@uniswap/v4-core@1.0.2/src/interfaces/IHooks.sol";
import {SwapParams} from "../src/npm/@uniswap/v4-core@1.0.2/src/types/PoolOperation.sol";
import {BalanceDelta} from "../src/npm/@uniswap/v4-core@1.0.2/src/types/BalanceDelta.sol";
import {Currency} from "../src/npm/@uniswap/v4-core@1.0.2/src/types/Currency.sol";
import {PoolKey} from "../src/npm/@uniswap/v4-core@1.0.2/src/types/PoolKey.sol";
import {DaemonHook} from "../src/project/contracts/daemons/DaemonHook.sol";
import {DaemonToken} from "../src/project/contracts/daemons/DaemonToken.sol";

interface DaemonSwapFuzzVm {
    function envAddress(string calldata name) external returns (address);
    function startBroadcast(address signer) external;
    function stopBroadcast() external;
}

interface IPoolSwapTestFuzz {
    struct TestSettings {
        bool takeClaims;
        bool settleUsingBurn;
    }

    function swap(PoolKey memory key, SwapParams memory params, TestSettings memory testSettings, bytes memory hookData)
        external
        payable
        returns (BalanceDelta delta);
}

/// @notice Runs a bounded Sepolia buy/sell batch to look for DAEMONS object sync edge cases.
contract SepoliaDaemonSwapFuzzBatch {
    DaemonSwapFuzzVm private constant vm = DaemonSwapFuzzVm(address(uint160(uint256(keccak256("hevm cheat code")))));

    uint256 public constant SEPOLIA_CHAIN_ID = 11_155_111;
    address public constant SEPOLIA_POOL_SWAP_TEST = 0x9B6b46e2c869aa39918Db7f52f5557FE577B6eEe;

    uint24 public constant FEE = 0;
    int24 public constant TICK_SPACING = 60;
    uint160 public constant MIN_SQRT_PRICE_PLUS_ONE = 4_295_128_740;
    uint160 public constant MAX_SQRT_PRICE_MINUS_ONE =
        1_461_446_703_485_210_103_287_273_052_203_988_822_378_723_970_341;

    error WrongChain(uint256 chainId);
    error BuyerHasNoObject(address buyer);
    error HookStateDidNotChange();
    error LiveUriDidNotMutate();

    struct StepResult {
        bool buy;
        uint256 amountSpecifiedAbs;
        uint256 balanceBefore;
        uint256 balanceAfter;
        uint256 objectCountBefore;
        uint256 objectCountAfter;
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
        StepResult[10] steps;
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
        token.approve(SEPOLIA_POOL_SWAP_TEST, type(uint256).max);
        result.steps[0] = _buy(token, hook, key, buyer, trackedObjectId, 0.000006 ether);
        result.steps[1] = _buy(token, hook, key, buyer, trackedObjectId, 0.000006 ether);
        result.steps[2] = _buy(token, hook, key, buyer, trackedObjectId, 0.000018 ether);
        result.steps[3] = _sell(token, hook, key, buyer, trackedObjectId, 1.1 ether);
        result.steps[4] = _buy(token, hook, key, buyer, trackedObjectId, 0.000027 ether);
        result.steps[5] = _buy(token, hook, key, buyer, trackedObjectId, 0.000014 ether);
        result.steps[6] = _sell(token, hook, key, buyer, trackedObjectId, 2.2 ether);
        result.steps[7] = _buy(token, hook, key, buyer, trackedObjectId, 0.000022 ether);
        result.steps[8] = _buy(token, hook, key, buyer, trackedObjectId, 0.000031 ether);
        result.steps[9] = _buy(token, hook, key, buyer, trackedObjectId, 0.000019 ether);
        vm.stopBroadcast();

        result.balanceAfter = token.balanceOf(buyer);
        result.objectCountAfter = token.OwnerDmnsCount(buyer);
        result.totalObjectsAfter = token.DmnsTotalCount();
        result.globalMintNonceAfter = token.globalMintNonce();
    }

    function _buy(
        DaemonToken token,
        DaemonHook hook,
        PoolKey memory key,
        address buyer,
        uint256 trackedObjectId,
        uint256 ethAmount
    ) private returns (StepResult memory result) {
        result = _before(token, hook, buyer, trackedObjectId);
        result.buy = true;
        result.amountSpecifiedAbs = ethAmount;
        IPoolSwapTestFuzz(SEPOLIA_POOL_SWAP_TEST).swap{value: ethAmount}(
            key,
            SwapParams({
                zeroForOne: true, amountSpecified: -int256(ethAmount), sqrtPriceLimitX96: MIN_SQRT_PRICE_PLUS_ONE
            }),
            IPoolSwapTestFuzz.TestSettings({takeClaims: false, settleUsingBurn: false}),
            abi.encode(buyer)
        );
        _after(token, hook, buyer, trackedObjectId, result);
    }

    function _sell(
        DaemonToken token,
        DaemonHook hook,
        PoolKey memory key,
        address buyer,
        uint256 trackedObjectId,
        uint256 tokenAmount
    ) private returns (StepResult memory result) {
        result = _before(token, hook, buyer, trackedObjectId);
        result.buy = false;
        result.amountSpecifiedAbs = tokenAmount;
        IPoolSwapTestFuzz(SEPOLIA_POOL_SWAP_TEST)
            .swap(
                key,
                SwapParams({
                    zeroForOne: false,
                    amountSpecified: -int256(tokenAmount),
                    sqrtPriceLimitX96: MAX_SQRT_PRICE_MINUS_ONE
                }),
                IPoolSwapTestFuzz.TestSettings({takeClaims: false, settleUsingBurn: false}),
                abi.encode(buyer)
            );
        _after(token, hook, buyer, trackedObjectId, result);
    }

    function _before(DaemonToken token, DaemonHook, address buyer, uint256 trackedObjectId)
        private
        view
        returns (StepResult memory result)
    {
        result.balanceBefore = token.balanceOf(buyer);
        result.objectCountBefore = token.OwnerDmnsCount(buyer);
        result.uriHashBefore = keccak256(bytes(token.objectURI(trackedObjectId)));
        (, result.hookStateBefore, result.hookEpochBefore) = token.currentCorruptionSnapshot();
    }

    function _after(DaemonToken token, DaemonHook, address buyer, uint256 trackedObjectId, StepResult memory result)
        private
        view
    {
        result.balanceAfter = token.balanceOf(buyer);
        result.objectCountAfter = token.OwnerDmnsCount(buyer);
        result.uriHashAfter = keccak256(bytes(token.objectURI(trackedObjectId)));
        (, result.hookStateAfter, result.hookEpochAfter) = token.currentCorruptionSnapshot();
        if (result.hookStateAfter == result.hookStateBefore || result.hookEpochAfter <= result.hookEpochBefore) {
            revert HookStateDidNotChange();
        }
        if (result.uriHashAfter == result.uriHashBefore) revert LiveUriDidNotMutate();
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
