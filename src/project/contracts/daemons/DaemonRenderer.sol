// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Base64} from "solady/src/utils/Base64.sol";
import {LibString} from "solady/src/utils/LibString.sol";
import {DaemonArtData} from "./DaemonArtData.sol";
import {DaemonCorruption} from "./DaemonCorruption.sol";
import {DaemonTraitSet, DaemonTraits} from "./DaemonTraits.sol";

struct DaemonRenderRequest {
    uint256 objectId;
    uint256 originSwapBlock;
    uint256 seed;
    uint256 traitWord;
    bytes32 corruptionState;
    bytes32 poolId;
    uint64 corruptionEpoch;
    uint8 tier;
    bool frozen;
}

contract DaemonRenderer {
    using LibString for uint256;

    uint8 private constant SIZE = 24;
    uint8 private constant LIGHT_BACKGROUND_ID = 3;

    function tokenURI(DaemonRenderRequest memory request) external pure returns (string memory) {
        string memory svg = renderSvg(request);
        string memory image = string.concat("data:image/svg+xml;base64,", Base64.encode(bytes(svg)));
        string memory animation = "";
        if (request.tier >= 10) {
            animation = string.concat(
                '","animation_url":"',
                string.concat("data:image/svg+xml;base64,", Base64.encode(bytes(renderAnimatedSvg(request))))
            );
        }
        string memory json = string.concat(
            '{"name":"DAEMON #',
            request.objectId.toString(),
            '","description":"On-chain ERC20 object art mutated by Uniswap v4 hook corruption state and frozen through an ERC721 wrapper.",',
            '"image":"',
            image,
            animation,
            '","attributes":',
            attributesJson(request),
            "}"
        );
        return string.concat("data:application/json;base64,", Base64.encode(bytes(json)));
    }

    function renderSvg(DaemonRenderRequest memory request) public pure returns (string memory) {
        return _renderSvg(request, false);
    }

    function renderAnimatedSvg(DaemonRenderRequest memory request) public pure returns (string memory) {
        return _renderSvg(request, true);
    }

    function _renderSvg(DaemonRenderRequest memory request, bool animated) private pure returns (string memory) {
        DaemonTraitSet memory traits = DaemonTraits.unpack(request.traitWord);
        string memory svg = "<svg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 24 24' shape-rendering='crispEdges'>";
        svg = string.concat(svg, _background(traits.background));

        uint24[24] memory typeRows = DaemonArtData.typeRows(traits.daemonType);
        bool cleanBody = request.tier >= 5;
        bool showAura = request.tier >= 10;
        bool overdrive = DaemonTraits.isCorruptionOverdrive(request.traitWord);
        uint24[24] memory bodyRows = cleanBody
            ? typeRows
            : DaemonCorruption.mutate(
                typeRows,
                request.seed,
                request.objectId,
                request.corruptionState,
                request.corruptionEpoch,
                request.tier,
                traits.glitchType,
                overdrive
            );
        string memory bodyColor = traits.background == LIGHT_BACKGROUND_ID ? "#f0f0f0" : "#0f0f0f";
        bool mono = DaemonTraits.isMono(request.traitWord);
        string memory auraColor = mono ? "#ffffff" : DaemonArtData.paletteColor(traits.facePalette);

        if (showAura) svg = string.concat(svg, _rowsToSvg(typeRows, auraColor, -1, 0));
        if (!cleanBody && traits.glitchType == 4) svg = string.concat(svg, _staticPixels(request, bodyColor));

        svg = string.concat(svg, _rowsToSvg(bodyRows, bodyColor, 0, 0));

        if (DaemonTraits.hasAccessory(request.traitWord)) {
            if (DaemonArtData.accessoryUsesFixedColors(traits.accessory)) {
                for (uint8 color = 0; color < DaemonArtData.accessoryFixedColorCount(traits.accessory); ++color) {
                    svg = string.concat(
                        svg,
                        _rowsToSvg(
                            DaemonArtData.accessoryFixedColorRows(traits.accessory, color),
                            DaemonArtData.accessoryFixedColor(traits.accessory, color),
                            0,
                            0
                        )
                    );
                }
            } else {
                svg = string.concat(
                    svg, _rowsToSvg(DaemonArtData.accessoryRows(traits.accessory), mono ? "#ffffff" : auraColor, 0, 0)
                );
            }
        }

        if (animated && request.tier >= 10) {
            svg = string.concat(svg, _eyesToSvg(traits.eyes, traits.facePalette, true, mono));
            svg = string.concat(svg, _mouthToSvg(traits.mouth, traits.facePalette, true, mono));
        } else {
            svg = string.concat(svg, _eyesToSvg(traits.eyes, traits.facePalette, false, mono));
            svg = string.concat(svg, _mouthToSvg(traits.mouth, traits.facePalette, false, mono));
        }

        return string.concat(svg, "</svg>");
    }

    function attributesJson(DaemonRenderRequest memory request) public pure returns (string memory) {
        DaemonTraitSet memory traits = DaemonTraits.unpack(request.traitWord);
        string memory attrs = string.concat(
            "[",
            _strAttr("Render Mode", request.frozen ? "Frozen ERC721" : "Live ERC20 Object"),
            ",",
            _numAttr("Object ID", request.objectId),
            ",",
            _numAttr("Mint Block", request.originSwapBlock),
            ",",
            _strAttr("Background", DaemonArtData.backgroundName(traits.background)),
            ",",
            _strAttr("Type", DaemonArtData.typeName(traits.daemonType)),
            ",",
            _strAttr(
                "Eyes",
                DaemonTraits.isMono(request.traitWord)
                    ? DaemonArtData.monoEyesName(traits.eyes % DaemonArtData.MONOEYES_COUNT)
                    : DaemonArtData.eyesName(traits.eyes)
            ),
            ",",
            _strAttr("Mouth", DaemonArtData.mouthName(traits.mouth))
        );
        if (!request.frozen) {
            attrs = string.concat(attrs, ",", _strAttr("Corruption", DaemonArtData.glitchTypeName(traits.glitchType)));
            if (DaemonTraits.isCorruptionOverdrive(request.traitWord)) {
                attrs = string.concat(attrs, ",", _strAttr("Corruption Intensity", "Overdrive"));
            }
        } else if (request.tier < 5 && DaemonTraits.isCorruptionOverdrive(request.traitWord)) {
            attrs = string.concat(attrs, ",", _strAttr("Corruption Intensity", "Overdrive"));
        } else if (request.tier >= 5) {
            attrs = string.concat(attrs, ",", _strAttr("Corruption", "Sanitized"));
        }
        attrs = string.concat(
            attrs,
            ",",
            _strAttr(
                "Face Color",
                DaemonTraits.isMono(request.traitWord) ? "Monochrome" : DaemonArtData.paletteName(traits.facePalette)
            )
        );
        if (request.tier >= 10) {
            attrs = string.concat(
                attrs,
                ",",
                _strAttr("Aura", "On"),
                ",",
                _strAttr(
                    "Aura Color",
                    DaemonTraits.isMono(request.traitWord) ? "White" : DaemonArtData.paletteName(traits.facePalette)
                )
            );
        }
        attrs = string.concat(
            attrs,
            ",",
            _numAttr(request.frozen ? "Frozen Corruption Epoch" : "Corruption Epoch", request.corruptionEpoch)
        );
        if (DaemonTraits.hasAccessory(request.traitWord)) {
            attrs = string.concat(attrs, ",", _strAttr("Signal", DaemonArtData.accessoryName(traits.accessory)));
        }
        attrs = string.concat(
            attrs,
            ",",
            _strAttr("Mono Mode", DaemonTraits.isMono(request.traitWord) ? "Yes" : "No"),
            ",",
            _strAttr("Upgrade Tier", _tierName(request.tier)),
            ",",
            _numAttr("Backing Tokens", 1),
            ",",
            _numAttr("Redeemable Tokens", 1),
            ",",
            _numAttr("Tokens Burned For Upgrade", _burnedForTier(request.tier)),
            "]"
        );
        return attrs;
    }

    function _background(uint8 id) private pure returns (string memory svg) {
        (string memory evenRow, string memory oddRow) = DaemonArtData.backgroundColors(id);
        for (uint8 y = 0; y < SIZE; ++y) {
            svg = string.concat(
                svg,
                "<rect x='0' y='",
                uint256(y).toString(),
                "' width='24' height='1' fill='",
                y % 2 == 0 ? evenRow : oddRow,
                "'/>"
            );
        }
    }

    function _rowsToSvg(uint24[24] memory rows, string memory color, int8 dx, int8 dy)
        private
        pure
        returns (string memory svg)
    {
        for (uint8 y = 0; y < SIZE; ++y) {
            uint24 row = rows[y];
            for (uint8 x = 0; x < SIZE; ++x) {
                if ((row & (uint24(1) << x)) == 0) continue;
                int16 px = int16(uint16(x)) + dx;
                int16 py = int16(uint16(y)) + dy;
                if (px < 0 || py < 0 || px >= int16(uint16(SIZE)) || py >= int16(uint16(SIZE))) continue;
                svg = string.concat(
                    svg,
                    "<rect x='",
                    uint256(uint16(px)).toString(),
                    "' y='",
                    uint256(uint16(py)).toString(),
                    "' width='1' height='1' fill='",
                    color,
                    "'/>"
                );
            }
        }
    }

    function _eyesToSvg(uint8 eyesId, uint8 paletteId, bool animated, bool mono)
        private
        pure
        returns (string memory svg)
    {
        if (mono) {
            uint8 id = eyesId % DaemonArtData.MONOEYES_COUNT;
            for (uint8 tone = 0; tone < DaemonArtData.MONO_FACE_TONE_COUNT; ++tone) {
                string memory color = DaemonArtData.monoFaceToneColor(tone);
                string memory altColor = tone == 0 ? color : "#000000";
                svg = string.concat(
                    svg, _faceRowsToSvg(DaemonArtData.monoEyesToneRows(id, tone), color, altColor, animated)
                );
            }
            return svg;
        }

        uint8 opposite = _oppositePalette(paletteId);
        for (uint8 tone = 0; tone < DaemonArtData.FACE_TONE_COUNT; ++tone) {
            svg = string.concat(
                svg,
                _faceRowsToSvg(
                    DaemonArtData.eyesToneRows(eyesId, tone),
                    DaemonArtData.paletteToneColor(paletteId, tone),
                    DaemonArtData.paletteToneColor(opposite, tone),
                    animated
                )
            );
        }
    }

    function _mouthToSvg(uint8 mouthId, uint8 paletteId, bool animated, bool mono)
        private
        pure
        returns (string memory svg)
    {
        if (mono) {
            svg = _faceRowsToSvg(DaemonArtData.mouthRows(mouthId), "#ffffff", "#000000", animated);
            return svg;
        }

        uint8 opposite = _oppositePalette(paletteId);
        for (uint8 tone = 0; tone < DaemonArtData.FACE_TONE_COUNT; ++tone) {
            svg = string.concat(
                svg,
                _faceRowsToSvg(
                    DaemonArtData.mouthToneRows(mouthId, tone),
                    DaemonArtData.paletteToneColor(paletteId, tone),
                    DaemonArtData.paletteToneColor(opposite, tone),
                    animated
                )
            );
        }
    }

    function _faceRowsToSvg(uint24[24] memory rows, string memory color, string memory altColor, bool animated)
        private
        pure
        returns (string memory)
    {
        if (animated) return _rowsToSvgAnimatedFill(rows, color, altColor, 0, 0);
        return _rowsToSvg(rows, color, 0, 0);
    }

    function _rowsToSvgAnimatedFill(
        uint24[24] memory rows,
        string memory color,
        string memory altColor,
        int8 dx,
        int8 dy
    ) private pure returns (string memory svg) {
        for (uint8 y = 0; y < SIZE; ++y) {
            uint24 row = rows[y];
            for (uint8 x = 0; x < SIZE; ++x) {
                if ((row & (uint24(1) << x)) == 0) continue;
                int16 px = int16(uint16(x)) + dx;
                int16 py = int16(uint16(y)) + dy;
                if (px < 0 || py < 0 || px >= int16(uint16(SIZE)) || py >= int16(uint16(SIZE))) continue;
                svg = string.concat(
                    svg,
                    "<rect x='",
                    uint256(uint16(px)).toString(),
                    "' y='",
                    uint256(uint16(py)).toString(),
                    "' width='1' height='1' fill='",
                    color,
                    "'><animate attributeName='fill' values='",
                    color,
                    ";",
                    color,
                    ";",
                    altColor,
                    ";",
                    color,
                    "' keyTimes='0;.82;.9;1' dur='1.2s' repeatCount='indefinite'/></rect>"
                );
            }
        }
    }

    function _staticPixels(DaemonRenderRequest memory request, string memory color)
        private
        pure
        returns (string memory svg)
    {
        bytes32 entropy = keccak256(
            abi.encodePacked("DAEMON_STATIC_V3", request.seed, request.corruptionState, request.corruptionEpoch)
        );
        for (uint8 i = 0; i < 8; ++i) {
            uint8 x = uint8(uint256(entropy >> (i * 16))) % SIZE;
            uint8 y = uint8(uint256(entropy >> (i * 16 + 8))) % SIZE;
            svg = string.concat(
                svg,
                "<rect x='",
                uint256(x).toString(),
                "' y='",
                uint256(y).toString(),
                "' width='1' height='1' fill='",
                color,
                "'/>"
            );
        }
    }

    function _tierName(uint8 tier) private pure returns (string memory) {
        if (tier >= 10) return "10x";
        if (tier >= 5) return "5x";
        return "1x";
    }

    function _burnedForTier(uint8 tier) private pure returns (uint256) {
        if (tier >= 10) return 9;
        if (tier >= 5) return 4;
        return 0;
    }

    function _oppositePalette(uint8 id) private pure returns (uint8) {
        if (id == 0) return 3;
        if (id == 1) return 4;
        if (id == 2) return 5;
        if (id == 3) return 0;
        if (id == 4) return 1;
        return 2;
    }

    function _numAttr(string memory traitType, uint256 value) private pure returns (string memory) {
        return string.concat('{"display_type":"number","trait_type":"', traitType, '","value":', value.toString(), "}");
    }

    function _strAttr(string memory traitType, string memory value) private pure returns (string memory) {
        return string.concat('{"trait_type":"', traitType, '","value":"', value, '"}');
    }
}
