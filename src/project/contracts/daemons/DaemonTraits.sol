// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {DaemonArtData} from "./DaemonArtData.sol";

struct DaemonTraitSet {
    uint8 background;
    uint8 daemonType;
    uint8 eyes;
    uint8 mouth;
    uint8 glitchType;
    uint8 facePalette;
    uint8 shadowPalette;
    uint8 accessory;
    uint8 flags;
}

library DaemonTraits {
    uint8 internal constant FLAG_MONO = 1 << 0;
    uint8 internal constant FLAG_ACCESSORY = 1 << 1;
    uint8 internal constant FLAG_CORRUPTION_OVERDRIVE = 1 << 2;
    uint8 internal constant REGULAR_LASER_EYES_ID = 13;
    uint8 internal constant MONO_LASER_EYES_ID = 12;
    uint8 internal constant GHOSTY_MOUTH_ID = 3;

    function pack(DaemonTraitSet memory traits) internal pure returns (uint256 word) {
        word |= uint256(traits.background);
        word |= uint256(traits.daemonType) << 8;
        word |= uint256(traits.eyes) << 16;
        word |= uint256(traits.mouth) << 24;
        word |= uint256(traits.glitchType) << 32;
        word |= uint256(traits.facePalette) << 40;
        word |= uint256(traits.shadowPalette) << 48;
        word |= uint256(traits.accessory) << 56;
        word |= uint256(traits.flags) << 64;
    }

    function unpack(uint256 word) internal pure returns (DaemonTraitSet memory traits) {
        traits.background = uint8(word);
        traits.daemonType = uint8(word >> 8);
        traits.eyes = uint8(word >> 16);
        traits.mouth = uint8(word >> 24);
        traits.glitchType = uint8(word >> 32);
        traits.facePalette = uint8(word >> 40);
        traits.shadowPalette = uint8(word >> 48);
        traits.accessory = uint8(word >> 56);
        traits.flags = uint8(word >> 64);
    }

    function derive(uint256 seed, uint256 objectId) internal pure returns (uint256) {
        uint256 index = _traitScheduleIndex(seed, objectId);
        (uint8 background, uint256 serial) = _weightedBackgroundSerial(index);
        (bool mono, uint256 monoSerial) = _weightedFlagSerial(serial, 6, 5);
        (bool accessory, uint256 accessorySerial) = _weightedFlagSerial(monoSerial, 2, 17);
        (bool laserEyes, uint256 eyesSerial) = _weightedFlagSerial(accessorySerial, 2, 43);
        (bool ghostyMouth, uint256 mouthSerial) = _weightedFlagSerial(eyesSerial, 2, 71);
        (bool overdrive, uint256 overdriveSerial) = _weightedFlagSerial(mouthSerial, 1, 89);
        uint256 eyesCount = mono ? DaemonArtData.MONOEYES_COUNT : DaemonArtData.EYES_COUNT;
        uint256 value = _permute(
            overdriveSerial,
            mono
                ? uint256(DaemonArtData.TYPE_COUNT) * (eyesCount - 1) * (DaemonArtData.MOUTH_COUNT - 1)
                    * DaemonArtData.GLITCH_TYPE_COUNT
                : uint256(DaemonArtData.TYPE_COUNT) * (eyesCount - 1) * (DaemonArtData.MOUTH_COUNT - 1)
                    * DaemonArtData.GLITCH_TYPE_COUNT * DaemonArtData.PALETTE_COUNT
        );

        DaemonTraitSet memory traits;
        traits.background = background;
        traits.daemonType = uint8(value % DaemonArtData.TYPE_COUNT);
        value /= DaemonArtData.TYPE_COUNT;
        uint8 laserEyeId = mono ? MONO_LASER_EYES_ID : REGULAR_LASER_EYES_ID;
        traits.eyes = laserEyes ? laserEyeId : _nonRareId(uint8(value % (eyesCount - 1)), laserEyeId);
        value /= eyesCount - 1;
        traits.mouth =
            ghostyMouth ? GHOSTY_MOUTH_ID : _nonRareId(uint8(value % (DaemonArtData.MOUTH_COUNT - 1)), GHOSTY_MOUTH_ID);
        value /= DaemonArtData.MOUTH_COUNT - 1;
        traits.glitchType = uint8(value % DaemonArtData.GLITCH_TYPE_COUNT);
        value /= DaemonArtData.GLITCH_TYPE_COUNT;
        if (!mono) {
            traits.facePalette = uint8(value % DaemonArtData.PALETTE_COUNT);
            traits.shadowPalette = traits.facePalette;
        }
        if (accessory) {
            traits.accessory = uint8(_permute(accessorySerial, DaemonArtData.ACCESSORY_COUNT));
        }
        if (accessory) traits.flags |= FLAG_ACCESSORY;
        if (mono) traits.flags |= FLAG_MONO;
        if (overdrive) traits.flags |= FLAG_CORRUPTION_OVERDRIVE;
        return pack(traits);
    }

    function fingerprint(uint256 word) internal pure returns (bytes32) {
        return keccak256(abi.encodePacked(canonicalFingerprintWord(word)));
    }

    function canonicalFingerprintWord(uint256 word) internal pure returns (uint256) {
        DaemonTraitSet memory traits = unpack(word);
        traits.flags &= FLAG_MONO | FLAG_ACCESSORY | FLAG_CORRUPTION_OVERDRIVE;
        if ((traits.flags & FLAG_ACCESSORY) == 0) traits.accessory = 0;
        if ((traits.flags & FLAG_MONO) != 0) {
            traits.facePalette = 0;
            traits.shadowPalette = 0;
        } else {
            traits.shadowPalette = traits.facePalette;
        }
        return pack(traits);
    }

    function isMono(uint256 word) internal pure returns (bool) {
        return (uint8(word >> 64) & FLAG_MONO) != 0;
    }

    function hasAccessory(uint256 word) internal pure returns (bool) {
        return (uint8(word >> 64) & FLAG_ACCESSORY) != 0;
    }

    function isCorruptionOverdrive(uint256 word) internal pure returns (bool) {
        return (uint8(word >> 64) & FLAG_CORRUPTION_OVERDRIVE) != 0;
    }

    function _weightedBackgroundSerial(uint256 index) private pure returns (uint8 background, uint256 serial) {
        uint256 cycle = index / 100;
        uint256 slot = index % 100;
        if (slot < 2) return (0, cycle * 2 + slot);
        if (slot < 51) return (1, cycle * 49 + slot - 2);
        if (slot < 98) return (2, cycle * 47 + slot - 51);
        return (3, cycle * 2 + slot - 98);
    }

    function _weightedFlagSerial(uint256 index, uint256 trueSlots, uint256 offset)
        private
        pure
        returns (bool selected, uint256 serial)
    {
        uint256 cycle = index / 100;
        uint256 slot = ((index % 100) * 97 + offset) % 100;
        if (slot < trueSlots) return (true, cycle * trueSlots + slot);
        return (false, cycle * (100 - trueSlots) + slot - trueSlots);
    }

    function _nonRareId(uint8 index, uint8 rareId) private pure returns (uint8) {
        return index >= rareId ? index + 1 : index;
    }

    function _permute(uint256 index, uint256 modulus) private pure returns (uint256) {
        return (index * 1_234_567 + uint256(keccak256("DAEMON_TRAIT_PERMUTATION_V3"))) % modulus;
    }

    function _traitScheduleIndex(uint256 seed, uint256 objectId) private pure returns (uint256) {
        uint256 multiplier = (uint256(keccak256(abi.encodePacked("DAEMON_TRAIT_INDEX_A_V3", seed))) % 10_000) | 1;
        while (multiplier % 5 == 0) multiplier += 2;
        uint256 offset = uint256(keccak256(abi.encodePacked("DAEMON_TRAIT_INDEX_B_V3", seed))) % 10_000;
        return (((objectId - 1) % 10_000) * multiplier + offset) % 10_000;
    }
}
