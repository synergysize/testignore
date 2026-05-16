// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {IHooks} from "../src/npm/@uniswap/v4-core@1.0.2/src/interfaces/IHooks.sol";
import {IPoolManager} from "../src/npm/@uniswap/v4-core@1.0.2/src/interfaces/IPoolManager.sol";
import {ModifyLiquidityParams, SwapParams} from "../src/npm/@uniswap/v4-core@1.0.2/src/types/PoolOperation.sol";
import {BalanceDelta} from "../src/npm/@uniswap/v4-core@1.0.2/src/types/BalanceDelta.sol";
import {Currency} from "../src/npm/@uniswap/v4-core@1.0.2/src/types/Currency.sol";
import {PoolId, PoolIdLibrary} from "../src/npm/@uniswap/v4-core@1.0.2/src/types/PoolId.sol";
import {PoolKey} from "../src/npm/@uniswap/v4-core@1.0.2/src/types/PoolKey.sol";
import {DaemonHook} from "../src/project/contracts/daemons/DaemonHook.sol";
import {DaemonToken} from "../src/project/contracts/daemons/DaemonToken.sol";

interface DaemonSmokeVm {
    function envAddress(string calldata name) external returns (address);
    function startBroadcast(address signer) external;
    function stopBroadcast() external;
}

interface IPoolModifyLiquidityTest {
    function modifyLiquidity(PoolKey memory key, ModifyLiquidityParams memory params, bytes memory hookData)
        external
        payable
        returns (BalanceDelta delta);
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

/// @notice Initializes an ETH/DAEMON v4 pool and performs the first buyer swap on Sepolia.
contract SepoliaDaemonFirstSwapSmoke {
    using PoolIdLibrary for PoolKey;

    DaemonSmokeVm private constant vm = DaemonSmokeVm(address(uint160(uint256(keccak256("hevm cheat code")))));

    uint256 public constant SEPOLIA_CHAIN_ID = 11_155_111;
    address public constant SEPOLIA_POOL_MANAGER = 0xE03A1074c86CFeDd5C142C4F04F1a1536e203543;
    address public constant SEPOLIA_POOL_SWAP_TEST = 0x9B6b46e2c869aa39918Db7f52f5557FE577B6eEe;
    address public constant SEPOLIA_POOL_MODIFY_LIQUIDITY_TEST = 0x0C478023803a644c94c4CE1C1e7b9A087e411B0A;

    uint24 public constant FEE = 0;
    int24 public constant TICK_SPACING = 60;
    // 10,000 DAEMON per 1 ETH.
    uint160 public constant INITIAL_SQRT_PRICE_X96 = 7_922_816_251_426_433_759_354_395_033_600;
    int24 public constant TICK_LOWER = 84_000;
    int24 public constant TICK_UPPER = 100_800;
    uint256 public constant LP_TOKEN_APPROVAL = 2_000e18;
    uint256 public constant LP_ETH_VALUE = 0.02 ether;
    int256 public constant LIQUIDITY_DELTA = 5e18;
    // First buy pays the 30% launch tax. At the launch price this leaves
    // several whole DAEMON for the first art/object smoke checks.
    uint256 public constant BUY_ETH_AMOUNT = 0.0011 ether;
    uint160 public constant MIN_SQRT_PRICE_PLUS_ONE = 4_295_128_740;

    error WrongChain(uint256 chainId);
    error SameSigner(address signer);
    error MissingCode(address target);
    error UnexpectedAddress(bytes32 field, address actual, address expected);
    error UnexpectedBool(bytes32 field);
    error BuyerReceivedNoTokens(address buyer);
    error BuyerReceivedNoObjects(address buyer);
    error HookStateDidNotChange();
    error ObjectUriEmpty();

    struct SmokeResult {
        address deployer;
        address buyer;
        address token;
        address hook;
        bytes32 poolId;
        uint256 buyerTokenBalanceBefore;
        uint256 buyerTokenBalanceAfter;
        uint256 buyerObjectCountBefore;
        uint256 buyerObjectCountAfter;
        bytes32 hookStateBefore;
        bytes32 hookStateAfter;
        uint64 hookEpochBefore;
        uint64 hookEpochAfter;
        uint256 objectId;
        uint256 objectUriLength;
    }

    function run() external returns (SmokeResult memory result) {
        if (block.chainid != SEPOLIA_CHAIN_ID) revert WrongChain(block.chainid);

        address deployer = vm.envAddress("DEPLOYER");
        address buyer = vm.envAddress("BUYER");
        if (deployer == buyer) revert SameSigner(deployer);

        DaemonToken token = DaemonToken(vm.envAddress("DAEMON_TOKEN"));
        DaemonHook hook = DaemonHook(payable(vm.envAddress("DAEMON_HOOK")));
        _requireCode(address(token));
        _requireCode(address(hook));
        _requireCode(token.renderer());
        _requireCode(SEPOLIA_POOL_MANAGER);
        _requireCode(SEPOLIA_POOL_SWAP_TEST);
        _requireCode(SEPOLIA_POOL_MODIFY_LIQUIDITY_TEST);
        _expectAddress("token.hook", token.hook(), address(hook));
        _expectAddress("hook.token", address(hook.daemonToken()), address(token));
        _expectAddress("hook.poolManager", address(hook.poolManager()), SEPOLIA_POOL_MANAGER);

        PoolKey memory key = poolKey(token, hook);
        bytes32 poolId = PoolId.unwrap(key.toId());

        vm.startBroadcast(deployer);
        token.approve(SEPOLIA_POOL_MODIFY_LIQUIDITY_TEST, LP_TOKEN_APPROVAL);
        IPoolManager(SEPOLIA_POOL_MANAGER).initialize(key, INITIAL_SQRT_PRICE_X96);
        IPoolModifyLiquidityTest(SEPOLIA_POOL_MODIFY_LIQUIDITY_TEST).modifyLiquidity{value: LP_ETH_VALUE}(
            key,
            ModifyLiquidityParams({
                tickLower: TICK_LOWER, tickUpper: TICK_UPPER, liquidityDelta: LIQUIDITY_DELTA, salt: bytes32(0)
            }),
            ""
        );
        vm.stopBroadcast();

        if (!token.isStarted()) revert UnexpectedBool("token.isStarted");
        _expectAddress("token.pool", token.pool(), SEPOLIA_POOL_MANAGER);

        uint256 buyerTokenBalanceBefore = token.balanceOf(buyer);
        uint256 buyerObjectCountBefore = token.OwnerDmnsCount(buyer);
        (bytes32 hookStateBefore, uint64 hookEpochBefore) = hook.corruptionSnapshot(poolId);

        vm.startBroadcast(buyer);
        IPoolSwapTest(SEPOLIA_POOL_SWAP_TEST).swap{value: BUY_ETH_AMOUNT}(
            key,
            SwapParams({
                zeroForOne: true, amountSpecified: -int256(BUY_ETH_AMOUNT), sqrtPriceLimitX96: MIN_SQRT_PRICE_PLUS_ONE
            }),
            IPoolSwapTest.TestSettings({takeClaims: false, settleUsingBurn: false}),
            abi.encode(buyer)
        );
        vm.stopBroadcast();

        uint256 buyerTokenBalanceAfter = token.balanceOf(buyer);
        uint256 buyerObjectCountAfter = token.OwnerDmnsCount(buyer);
        (bytes32 hookStateAfter, uint64 hookEpochAfter) = hook.corruptionSnapshot(poolId);

        if (buyerTokenBalanceAfter <= buyerTokenBalanceBefore) revert BuyerReceivedNoTokens(buyer);
        if (buyerObjectCountAfter <= buyerObjectCountBefore) revert BuyerReceivedNoObjects(buyer);
        if (hookStateAfter == hookStateBefore || hookEpochAfter <= hookEpochBefore) revert HookStateDidNotChange();

        uint256 objectId = token.OwnerDmn(buyer, buyerObjectCountAfter - 1).id;
        uint256 objectUriLength = bytes(token.objectURI(objectId)).length;
        if (objectUriLength == 0) revert ObjectUriEmpty();

        result = SmokeResult({
            deployer: deployer,
            buyer: buyer,
            token: address(token),
            hook: address(hook),
            poolId: poolId,
            buyerTokenBalanceBefore: buyerTokenBalanceBefore,
            buyerTokenBalanceAfter: buyerTokenBalanceAfter,
            buyerObjectCountBefore: buyerObjectCountBefore,
            buyerObjectCountAfter: buyerObjectCountAfter,
            hookStateBefore: hookStateBefore,
            hookStateAfter: hookStateAfter,
            hookEpochBefore: hookEpochBefore,
            hookEpochAfter: hookEpochAfter,
            objectId: objectId,
            objectUriLength: objectUriLength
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

    function _requireCode(address target) private view {
        if (target.code.length == 0) revert MissingCode(target);
    }

    function _expectAddress(bytes32 field, address actual, address expected) private pure {
        if (actual != expected) revert UnexpectedAddress(field, actual, expected);
    }
}
