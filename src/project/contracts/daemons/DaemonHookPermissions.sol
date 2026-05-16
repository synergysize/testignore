// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {Hooks} from "../../../npm/@uniswap/v4-core@1.0.2/src/libraries/Hooks.sol";

library DaemonHookPermissions {
    uint160 internal constant ALL_HOOK_MASK = uint160((1 << 14) - 1);
    uint160 internal constant REQUIRED_HOOK_FLAGS = Hooks.AFTER_ADD_LIQUIDITY_FLAG | Hooks.BEFORE_SWAP_FLAG
        | Hooks.AFTER_SWAP_FLAG | Hooks.BEFORE_SWAP_RETURNS_DELTA_FLAG | Hooks.AFTER_SWAP_RETURNS_DELTA_FLAG;
}
