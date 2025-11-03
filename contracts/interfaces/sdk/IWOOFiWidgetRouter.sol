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

import {IWOOFiCrossRouterV5} from "../cross_chain/IWOOFiCrossRouterV5.sol";

interface IWOOFiWidgetRouter {

    struct SwapInfo {
        address fromToken;
        address toToken;
        uint256 fromAmount;
        uint256 minToAmount;
        address rebateTo;
    }

    struct ExtSwapInfo {
        address router;
        bytes data;
    }

    event BrokerSwap(
        uint8 swapType,
        address fromToken,
        uint256 fromAmount,
        address toToken,
        uint256 toAmount,
        uint32 brokerFeeRate,
        uint32 brokerFeeShareRate
    );

    event BrokerCrossSwap(
        address fromToken,
        uint256 fromAmount,
        address bridgeToken,
        uint32 dstEid,
        address toToken,
        uint32 brokerFeeRate,
        uint32 brokerFeeShareRate
    );

    event BrokerSet(address indexed broker, bool flag);
    event BrokerFeeRateSet(address indexed broker, uint32 feeRate);
    event BrokerFeeShareRateSet(address indexed broker, uint32 feeShareRate);
    event AdminSet(address indexed admin, bool flag);

    function swap(
        address payable to,
        address broker,
        SwapInfo memory swapInfo,
        ExtSwapInfo memory extSwapInfo
    ) external payable returns (uint256 toAmount);

    function crossSwap(
        address payable to,
        address broker,
        IWOOFiCrossRouterV5.SrcInfo memory srcInfo,
        IWOOFiCrossRouterV5.DstInfo memory dstInfo,
        IWOOFiCrossRouterV5.SrcExtSwapInfo calldata srcExtSwapInfo,
        IWOOFiCrossRouterV5.DstExtSwapInfo calldata dstExtSwapInfo
    ) external payable;
}
