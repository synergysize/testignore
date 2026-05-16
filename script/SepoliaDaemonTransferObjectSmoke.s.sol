// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {DaemonToken} from "../src/project/contracts/daemons/DaemonToken.sol";

interface DaemonTransferVm {
    function envAddress(string calldata name) external returns (address);
    function envUint(string calldata name) external returns (uint256);
    function startBroadcast(address signer) external;
    function stopBroadcast() external;
}

/// @notice Transfers one native DAEMON object and proves the art follows the object ID.
contract SepoliaDaemonTransferObjectSmoke {
    DaemonTransferVm private constant vm = DaemonTransferVm(address(uint160(uint256(keccak256("hevm cheat code")))));

    uint256 public constant SEPOLIA_CHAIN_ID = 11_155_111;

    error WrongChain(uint256 chainId);
    error SameRecipient();
    error SenderDoesNotOwnObject();
    error RecipientDidNotReceiveObject();
    error SenderStillOwnsObject();
    error ObjectUriChangedOnTransfer();
    error TraitWordChangedOnTransfer();
    error SeedChangedOnTransfer();

    struct Result {
        address from;
        address to;
        uint256 objectId;
        uint256 senderBalanceBefore;
        uint256 senderBalanceAfter;
        uint256 recipientBalanceBefore;
        uint256 recipientBalanceAfter;
        bytes32 uriHashBefore;
        bytes32 uriHashAfter;
        uint256 seed;
        uint256 traitWord;
    }

    function run() external returns (Result memory result) {
        if (block.chainid != SEPOLIA_CHAIN_ID) revert WrongChain(block.chainid);

        address from = vm.envAddress("BUYER");
        address to = vm.envAddress("DAEMON_TRANSFER_TO");
        uint256 objectId = vm.envUint("DAEMON_OBJECT_ID");
        if (from == to) revert SameRecipient();

        DaemonToken token = DaemonToken(vm.envAddress("DAEMON_TOKEN"));
        if (!token.OwnerOwns(from, objectId)) revert SenderDoesNotOwnObject();

        bytes32 uriHashBefore = keccak256(bytes(token.objectURI(objectId)));
        uint256 seedBefore = token.objectSeed(objectId);
        uint256 traitWordBefore = token.objectTraitWord(objectId);
        uint256 senderBalanceBefore = token.balanceOf(from);
        uint256 recipientBalanceBefore = token.balanceOf(to);

        vm.startBroadcast(from);
        token.transferDmn(to, objectId);
        vm.stopBroadcast();

        if (token.OwnerOwns(from, objectId)) revert SenderStillOwnsObject();
        if (!token.OwnerOwns(to, objectId)) revert RecipientDidNotReceiveObject();
        if (keccak256(bytes(token.objectURI(objectId))) != uriHashBefore) revert ObjectUriChangedOnTransfer();
        if (token.objectSeed(objectId) != seedBefore) revert SeedChangedOnTransfer();
        if (token.objectTraitWord(objectId) != traitWordBefore) revert TraitWordChangedOnTransfer();

        result = Result({
            from: from,
            to: to,
            objectId: objectId,
            senderBalanceBefore: senderBalanceBefore,
            senderBalanceAfter: token.balanceOf(from),
            recipientBalanceBefore: recipientBalanceBefore,
            recipientBalanceAfter: token.balanceOf(to),
            uriHashBefore: uriHashBefore,
            uriHashAfter: keccak256(bytes(token.objectURI(objectId))),
            seed: seedBefore,
            traitWord: traitWordBefore
        });
    }
}
