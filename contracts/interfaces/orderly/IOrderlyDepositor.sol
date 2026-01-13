// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

import {IOrderlyStrategyVault} from "./IOrderlyStrategyVault.sol";

interface IOrderlyDepositor {

    /* ----- Enums ----- */

    enum SwapType {
        WooPP,
        External
    }

    /* ----- Structs ----- */

    struct SrcInfo {
        address fromToken;
        address bridgeToken;
        uint256 fromAmount;
        uint256 minBridgeAmount;
    }

    struct DstInfo {
        uint32 eid;                 // Destination chain endpoint id
        address bridgeToken;        // Bridge token received on destination chain
        address toToken;            // Final toToken on destination chain
        uint256 minToAmount;
        uint128 orderlyBridgeFee;
        uint128 dstGasForCall;
    }

    struct SrcExtSwapInfo {
        address swapRouter;
        bytes data;
    }

    struct DstExtSwapInfo {
        address swapRouter;
        uint256 swapAmount;
        bytes data;
    }

    struct PerpAccountInfo {
        bytes32 accountId;
        bytes32 brokerHash;
        bytes32 tokenHash;
    }

    struct StrategyAccountInfo {
        address strategyVault;
        IOrderlyStrategyVault.PayloadType payloadType;
        bytes32 brokerHash;
    }

    /* ----- Events ----- */

    event OrderlyDeposit(
        address indexed sender,
        address indexed to,
        address fromToken,
        uint256 fromAmount,
        address toToken,
        uint256 minToAmount,
        SwapType swapType
    );

    event OrderlyCrossDepositOnSrcChain(
        uint32 dstEid,
        bytes32 indexed guid,
        address indexed sender,
        address indexed to,
        address fromToken,
        uint256 fromAmount,
        address bridgeToken,
        uint256 minBridgeAmount,
        uint256 realBridgeAmount,
        SwapType swapType
    );

    event OrderlyCrossDepositOnDstChain(
        uint32 srcEid,
        bytes32 indexed guid,
        address indexed sender,
        address indexed to,
        address bridgeToken,
        uint256 bridgeAmount,
        uint256 swapBridgeAmount,
        address toToken,
        uint256 minToAmount,
        uint256 toAmount,
        address realToToken,
        uint256 realToAmount,
        SwapType swapType,
        bool ableToDeposit
    );

    /* ----- Functions ----- */

    function quoteLayerZeroFee(
        SrcInfo calldata srcInfo,
        DstInfo calldata dstInfo,
        bytes calldata composeMsg
    ) external view returns (uint256, uint256);
}
