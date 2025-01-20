// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

/*

░██╗░░░░░░░██╗░█████╗░░█████╗░░░░░░░███████╗██╗
░██║░░██╗░░██║██╔══██╗██╔══██╗░░░░░░██╔════╝██║
░╚██╗████╗██╔╝██║░░██║██║░░██║█████╗█████╗░░██║
░░████╔═████║░██║░░██║██║░░██║╚════╝██╔══╝░░██║
░░╚██╔╝░╚██╔╝░╚█████╔╝╚█████╔╝░░░░░░██║░░░░░██║
░░░╚═╝░░░╚═╝░░░╚════╝░░╚════╝░░░░░░░╚═╝░░░░░╚═╝

* MIT License
* ===========
*
* Copyright (c) 2024 WOOFi
*
* Permission is hereby granted, free of charge, to any person obtaining a copy
* of this software and associated documentation files (the "Software"), to deal
* in the Software without restriction, including without limitation the rights
* to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
* copies of the Software, and to permit persons to whom the Software is
* furnished to do so, subject to the following conditions:
*
* The above copyright notice and this permission notice shall be included in all
* copies or substantial portions of the Software.
*
* THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
* IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
* FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
* AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
* LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
* OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
* SOFTWARE.

*/

/// @title WOOFi cross router interface (version 5, supporting StargateV2, 1inch and Odos).
/// @notice functions to interface with WOOFi cross chain swap, and 1inch for local swap
interface IWOOFiCrossRouterV5 {
    /* ----- Structs ----- */

    struct SrcInfo {
        address fromToken;
        address bridgeToken;
        uint256 fromAmount;
        uint256 minBridgeAmount;
    }

    struct SrcExtSwapInfo {
        address swapRouter;
        bytes data;
    }

    struct DstInfo {
        uint32 eid;                 // Destination chain endpoint id
        address bridgeToken;        // Bridge token received on destination chain
        address toToken;            // Final toToken on destination chain
        uint256 minToAmount;
        uint128 airdropNativeAmount;
        uint128 dstGasForCall;
    }

    struct DstExtSwapInfo {
        address swapRouter;
        uint256 swapAmount;
        bytes data;
    }

    /* ----- Events ----- */

    event WOOFiCrossSwapOnSrcChain(
        uint32 dstEid,
        bytes32 indexed guid,
        address indexed sender,
        address indexed to,
        address fromToken,
        uint256 fromAmount,
        address bridgeToken,
        uint256 minBridgeAmount,
        uint256 realBridgeAmount,
        uint8 swapType,
        uint256 fee
    );

    event WOOFiCrossSwapOnDstChain(
        uint32 srcEid,
        bytes32 indexed guid,
        address indexed sender,
        address indexed to,
        address bridgedToken,
        uint256 bridgedAmount,
        uint256 swapAmount,
        address toToken,
        address realToToken,
        uint256 minToAmount,
        uint256 realToAmount,
        uint8 swapType,
        uint256 fee
    );

    /* ----- State Variables ----- */

    function bridgeSlippage() external view returns (uint256);

    function woofiCrossRouters(uint32 eid) external view returns (address woofiCrossRouter);

    /* ----- Functions ----- */

    function crossSwap(
        address payable to,
        SrcInfo memory srcInfo,
        DstInfo calldata dstInfo,
        SrcExtSwapInfo calldata srcExtSwapInfo,
        DstExtSwapInfo calldata dstExtSwapInfo
    ) external payable;

    function quoteLayerZeroFee(
        address to,
        SrcInfo calldata srcInfo,
        DstInfo calldata dstInfo,
        DstExtSwapInfo calldata dstExtSwapInfo
    ) external view returns (uint256 nativeAmount, uint256 zroAmount);
}
