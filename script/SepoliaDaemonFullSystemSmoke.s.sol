// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {DmnSeedData} from "../src/project/contracts/dmn/IDmn.sol";
import {IHooks} from "../src/npm/@uniswap/v4-core@1.0.2/src/interfaces/IHooks.sol";
import {SwapParams} from "../src/npm/@uniswap/v4-core@1.0.2/src/types/PoolOperation.sol";
import {BalanceDelta} from "../src/npm/@uniswap/v4-core@1.0.2/src/types/BalanceDelta.sol";
import {Currency} from "../src/npm/@uniswap/v4-core@1.0.2/src/types/Currency.sol";
import {PoolKey} from "../src/npm/@uniswap/v4-core@1.0.2/src/types/PoolKey.sol";
import {DaemonHook} from "../src/project/contracts/daemons/DaemonHook.sol";
import {DaemonItemNFT} from "../src/project/contracts/daemons/DaemonItemNFT.sol";
import {DaemonToken} from "../src/project/contracts/daemons/DaemonToken.sol";

interface DaemonFullSmokeVm {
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

/// @notice Live Sepolia smoke for objectURI mutation, frozen wrapper metadata, upgrades, and redeem.
contract SepoliaDaemonFullSystemSmoke {
    DaemonFullSmokeVm private constant vm = DaemonFullSmokeVm(address(uint160(uint256(keccak256("hevm cheat code")))));

    uint256 public constant SEPOLIA_CHAIN_ID = 11_155_111;
    address public constant SEPOLIA_POOL_SWAP_TEST = 0x9B6b46e2c869aa39918Db7f52f5557FE577B6eEe;

    uint24 public constant FEE = 0;
    int24 public constant TICK_SPACING = 60;
    uint256 public constant BUY_ETH_AMOUNT = 0.00002 ether;
    uint160 public constant MIN_SQRT_PRICE_PLUS_ONE = 4_295_128_740;
    uint256 public constant UPGRADE_BURN_COUNT = 9;

    error WrongChain(uint256 chainId);
    error SameSigner(address signer);
    error MissingCode(address target);
    error BuyerHasNoObject(address buyer);
    error BuyerNeedsMoreObjects(address buyer, uint256 actual, uint256 expected);
    error UnexpectedAddress(bytes32 field, address actual, address expected);
    error UnexpectedBool(bytes32 field);
    error UnexpectedUint(bytes32 field, uint256 actual, uint256 expected);
    error LiveUriDidNotMutate();
    error FrozenUriChanged();

    struct FullSmokeResult {
        address deployer;
        address buyer;
        address token;
        address hook;
        address wrapper;
        uint256 objectId;
        uint256 tokenId;
        uint256 liveUriLength;
        uint256 frozenUriLength;
        uint256 buyerBalanceAfterUpgrade;
        uint256 buyerBalanceAfterRedeem;
        uint256 buyerObjectCountAfterRedeem;
        uint256 wrapperSupplyAfterRedeem;
    }

    function run() external returns (FullSmokeResult memory result) {
        if (block.chainid != SEPOLIA_CHAIN_ID) revert WrongChain(block.chainid);

        address deployer = vm.envAddress("DEPLOYER");
        address buyer = vm.envAddress("BUYER");
        if (deployer == buyer) revert SameSigner(deployer);

        DaemonToken token = DaemonToken(vm.envAddress("DAEMON_TOKEN"));
        DaemonHook hook = DaemonHook(payable(vm.envAddress("DAEMON_HOOK")));
        DaemonItemNFT wrapper = DaemonItemNFT(vm.envAddress("DAEMON_WRAPPER"));
        _requireCode(address(token));
        _requireCode(address(hook));
        _requireCode(address(wrapper));
        _expectAddress("token.hook", token.hook(), address(hook));
        _expectAddress("hook.token", address(hook.daemonToken()), address(token));
        _expectAddress("wrapper.daemon", wrapper.daemon(), address(token));
        if (!wrapper.enabled()) revert UnexpectedBool("wrapper.enabled");

        uint256 buyerObjectCount = token.OwnerDmnsCount(buyer);
        if (buyerObjectCount == 0) revert BuyerHasNoObject(buyer);
        if (buyerObjectCount < 10) revert BuyerNeedsMoreObjects(buyer, buyerObjectCount, 10);
        DmnSeedData memory object = token.OwnerDmn(buyer, 0);

        string memory liveBefore = token.objectURI(object.id);

        vm.startBroadcast(buyer);
        _swap(token, hook, buyer);
        vm.stopBroadcast();

        string memory liveAfter = token.objectURI(object.id);
        if (keccak256(bytes(liveBefore)) == keccak256(bytes(liveAfter))) revert LiveUriDidNotMutate();

        vm.startBroadcast(buyer);
        uint256 tokenId = wrapper.wrap(object.id);
        vm.stopBroadcast();

        if (tokenId != object.id) revert UnexpectedUint("tokenId", tokenId, object.id);
        string memory frozenBefore = wrapper.tokenURI(tokenId);

        vm.startBroadcast(buyer);
        _swap(token, hook, buyer);
        vm.stopBroadcast();

        string memory frozenAfter = wrapper.tokenURI(tokenId);
        if (keccak256(bytes(frozenBefore)) != keccak256(bytes(frozenAfter))) revert FrozenUriChanged();

        uint256 buyerBalanceBeforeUpgrade = token.balanceOf(buyer);
        uint256[] memory tier5Sacrifices = _ownedObjectSlice(token, buyer, 0, 4);
        uint256[] memory tier10Sacrifices = _ownedObjectSlice(token, buyer, 4, 5);
        vm.startBroadcast(buyer);
        wrapper.upgrade(tokenId, 5, tier5Sacrifices);
        wrapper.upgrade(tokenId, 10, tier10Sacrifices);
        vm.stopBroadcast();

        uint256 buyerBalanceAfterUpgrade = token.balanceOf(buyer);
        if (buyerBalanceAfterUpgrade + UPGRADE_BURN_COUNT * 1 ether != buyerBalanceBeforeUpgrade) {
            revert UnexpectedUint(
                "upgradeBurn", buyerBalanceAfterUpgrade, buyerBalanceBeforeUpgrade - UPGRADE_BURN_COUNT * 1 ether
            );
        }

        vm.startBroadcast(buyer);
        wrapper.redeem(tokenId);
        vm.stopBroadcast();

        uint256 buyerBalanceAfterRedeem = token.balanceOf(buyer);
        if (!token.OwnerOwns(buyer, object.id)) revert UnexpectedBool("buyer.OwnerOwns");
        if (buyerBalanceAfterRedeem != buyerBalanceAfterUpgrade + 1 ether) {
            revert UnexpectedUint("redeemBacking", buyerBalanceAfterRedeem, buyerBalanceAfterUpgrade + 1 ether);
        }
        if (wrapper.totalSupply() != 0) revert UnexpectedUint("wrapper.totalSupply", wrapper.totalSupply(), 0);

        result = FullSmokeResult({
            deployer: deployer,
            buyer: buyer,
            token: address(token),
            hook: address(hook),
            wrapper: address(wrapper),
            objectId: object.id,
            tokenId: tokenId,
            liveUriLength: bytes(liveAfter).length,
            frozenUriLength: bytes(frozenAfter).length,
            buyerBalanceAfterUpgrade: buyerBalanceAfterUpgrade,
            buyerBalanceAfterRedeem: buyerBalanceAfterRedeem,
            buyerObjectCountAfterRedeem: token.OwnerDmnsCount(buyer),
            wrapperSupplyAfterRedeem: wrapper.totalSupply()
        });
    }

    function _swap(DaemonToken token, DaemonHook hook, address buyer) private {
        IPoolSwapTest(SEPOLIA_POOL_SWAP_TEST).swap{value: BUY_ETH_AMOUNT}(
            poolKey(token, hook),
            SwapParams({
                zeroForOne: true, amountSpecified: -int256(BUY_ETH_AMOUNT), sqrtPriceLimitX96: MIN_SQRT_PRICE_PLUS_ONE
            }),
            IPoolSwapTest.TestSettings({takeClaims: false, settleUsingBurn: false}),
            abi.encode(buyer)
        );
    }

    function _ownedObjectSlice(DaemonToken token, address owner, uint256 start, uint256 count)
        private
        view
        returns (uint256[] memory objectIds)
    {
        uint256 needed = start + count;
        if (token.OwnerDmnsCount(owner) < needed) {
            revert BuyerNeedsMoreObjects(owner, token.OwnerDmnsCount(owner), needed);
        }
        objectIds = new uint256[](count);
        for (uint256 i = 0; i < count; ++i) {
            objectIds[i] = token.OwnerDmn(owner, start + i).id;
        }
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
