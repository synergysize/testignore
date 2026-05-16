// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {IPoolManager} from "../src/npm/@uniswap/v4-core@1.0.2/src/interfaces/IPoolManager.sol";
import {DaemonHookFactory} from "../src/project/contracts/daemons/DaemonHookFactory.sol";
import {DaemonHook} from "../src/project/contracts/daemons/DaemonHook.sol";
import {DaemonHookPermissions} from "../src/project/contracts/daemons/DaemonHookPermissions.sol";
import {DaemonItemNFT} from "../src/project/contracts/daemons/DaemonItemNFT.sol";
import {DaemonRenderer} from "../src/project/contracts/daemons/DaemonRenderer.sol";
import {DaemonToken} from "../src/project/contracts/daemons/DaemonToken.sol";

interface DeployDaemonV3Vm {
    function envAddress(string calldata name) external returns (address);
    function startBroadcast(address signer) external;
    function stopBroadcast() external;
}

/// @notice Deploys the DAEMONS V3 candidate to Ethereum Sepolia.
contract DeployDaemonV3Sepolia {
    DeployDaemonV3Vm private constant vm = DeployDaemonV3Vm(address(uint160(uint256(keccak256("hevm cheat code")))));

    uint256 public constant SEPOLIA_CHAIN_ID = 11_155_111;
    address public constant SEPOLIA_POOL_MANAGER = 0xE03A1074c86CFeDd5C142C4F04F1a1536e203543;

    uint160 public constant ALL_HOOK_MASK = DaemonHookPermissions.ALL_HOOK_MASK;
    uint160 public constant REQUIRED_HOOK_FLAGS = DaemonHookPermissions.REQUIRED_HOOK_FLAGS;

    error WrongChain(uint256 chainId);
    error HookSaltNotFound();
    error InvalidHookAddress(address hook);
    error InvalidDeploymentWiring();

    struct Deployment {
        address deployer;
        address renderer;
        address token;
        address hookFactory;
        address hook;
        bytes32 hookSalt;
        address wrapper;
        address poolManager;
    }

    function run() external returns (Deployment memory deployment) {
        if (block.chainid != SEPOLIA_CHAIN_ID) revert WrongChain(block.chainid);

        address deployer = vm.envAddress("DEPLOYER");

        vm.startBroadcast(deployer);

        DaemonRenderer renderer = new DaemonRenderer();
        DaemonToken token = new DaemonToken(deployer);
        DaemonHookFactory hookFactory = new DaemonHookFactory();

        bytes memory hookInitCode = abi.encodePacked(
            type(DaemonHook).creationCode, abi.encode(IPoolManager(SEPOLIA_POOL_MANAGER), address(token), deployer)
        );
        (bytes32 hookSalt, address predictedHook) = mineHookSalt(address(hookFactory), hookInitCode);

        address deployedHook = hookFactory.deploy(hookSalt, hookInitCode);
        if (deployedHook != predictedHook) revert InvalidHookAddress(deployedHook);
        if ((uint160(deployedHook) & ALL_HOOK_MASK) != REQUIRED_HOOK_FLAGS) revert InvalidHookAddress(deployedHook);

        DaemonHook hook = DaemonHook(payable(deployedHook));
        DaemonItemNFT wrapper = new DaemonItemNFT(address(token), address(renderer));

        token.setHook(address(hook));
        token.setRandomSeedProvider(address(hook));
        token.setRenderer(address(renderer));
        token.setUpgradeBurner(address(wrapper), true);
        token.renounceOwnership();

        if (
            token.hook() != address(hook) || token.renderer() != address(renderer)
                || address(token.randomSeedProvider()) != address(hook) || !token.upgradeBurner(address(wrapper))
                || token.owner() != address(0) || wrapper.daemon() != address(token)
                || wrapper.renderer() != address(renderer)
        ) {
            revert InvalidDeploymentWiring();
        }

        vm.stopBroadcast();

        deployment = Deployment({
            deployer: deployer,
            renderer: address(renderer),
            token: address(token),
            hookFactory: address(hookFactory),
            hook: address(hook),
            hookSalt: hookSalt,
            wrapper: address(wrapper),
            poolManager: SEPOLIA_POOL_MANAGER
        });
    }

    function mineHookSalt(address factory, bytes memory initCode)
        public
        pure
        returns (bytes32 salt, address predicted)
    {
        bytes32 initCodeHash = keccak256(initCode);

        for (uint256 i = 0; i < 1_000_000; ++i) {
            salt = bytes32(i);
            predicted = computeCreate2Address(factory, salt, initCodeHash);
            if ((uint160(predicted) & ALL_HOOK_MASK) == REQUIRED_HOOK_FLAGS) return (salt, predicted);
        }

        revert HookSaltNotFound();
    }

    function computeCreate2Address(address factory, bytes32 salt, bytes32 initCodeHash) public pure returns (address) {
        return address(uint160(uint256(keccak256(abi.encodePacked(bytes1(0xff), factory, salt, initCodeHash)))));
    }
}
