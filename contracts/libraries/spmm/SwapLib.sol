// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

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

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {IERC20Metadata} from "@openzeppelin/contracts/token/ERC20/extensions/IERC20Metadata.sol";

import {IWooPPV2} from "../../interfaces/spmm/IWooPPV2.sol";
import {IWooracleV2_2} from "../../interfaces/spmm/IWooracleV2_2.sol";

import {Errors} from "./Errors.sol";

library SwapLib {
    uint256 internal constant BASE_FEE_RATE = 1e5;
    uint256 internal constant BASE_MULTIPLIER = 1e5;

    function querySellBase(
        address wooracle,
        address baseToken,
        uint256 baseAmount,
        IWooPPV2.TokenInfo memory baseTokenInfo,
        uint256 feeRateMultiplier
    ) internal view returns (uint256 quoteAmountAfterFee, uint256 swapFee, uint256 newBasePrice) {
        IWooracleV2_2.State memory baseState = IWooracleV2_2(wooracle).state(baseToken);
        uint256 quoteAmount;
        (quoteAmount, newBasePrice) = calcQuoteAmountSellBase(
            wooracle, baseToken, baseAmount, baseTokenInfo, baseState
        );
        swapFee = (quoteAmount * baseTokenInfo.feeRate * feeRateMultiplier) / BASE_MULTIPLIER / BASE_FEE_RATE;
        quoteAmountAfterFee = quoteAmount - swapFee;
    }

    function querySellQuote(
        address wooracle,
        address baseToken,
        uint256 quoteAmount,
        IWooPPV2.TokenInfo memory baseTokenInfo,
        uint256 feeRateMultiplier
    ) internal view returns (uint256 baseAmount, uint256 swapFee, uint256 newBasePrice) {
        swapFee = (quoteAmount * baseTokenInfo.feeRate * feeRateMultiplier) / BASE_MULTIPLIER / BASE_FEE_RATE;
        uint256 quoteAmountAfterFee = quoteAmount - swapFee;
        IWooracleV2_2.State memory baseState = IWooracleV2_2(wooracle).state(baseToken);
        (baseAmount, newBasePrice) = calcBaseAmountSellQuote(
            wooracle, baseToken, quoteAmountAfterFee, baseTokenInfo, baseState
        );
    }

    function queryBaseToBase(
        address wooracle,
        address baseToken1,
        address baseToken2,
        uint256 base1Amount,
        IWooPPV2.TokenInfo memory base1TokenInfo,
        IWooPPV2.TokenInfo memory base2TokenInfo,
        uint256 feeRateMultiplier
    ) internal view returns (uint256 quoteAmountAfterFee, uint256 base2Amount, uint256 swapFee, uint256 newBase1Price, uint256 newBase2Price) {
        IWooracleV2_2.State memory base1State = IWooracleV2_2(wooracle).state(baseToken1);
        IWooracleV2_2.State memory base2State = IWooracleV2_2(wooracle).state(baseToken2);

        uint64 spread = maxUInt64(base1State.spread, base2State.spread) / 2;
        uint16 feeRate = maxUInt16(base1TokenInfo.feeRate, base2TokenInfo.feeRate);

        base1State.spread = spread;
        base2State.spread = spread;

        uint256 quoteAmount;
        (quoteAmount, newBase1Price) = calcQuoteAmountSellBase(
            wooracle, baseToken1, base1Amount, base1TokenInfo, base1State
        );

        swapFee = (quoteAmount * feeRate * feeRateMultiplier) / BASE_MULTIPLIER / BASE_FEE_RATE;
        quoteAmountAfterFee = quoteAmount - swapFee;

        (base2Amount, newBase2Price) = calcBaseAmountSellQuote(
            wooracle, baseToken2, quoteAmountAfterFee, base2TokenInfo, base2State
        );
    }

    function calcQuoteAmountSellBase(
        address wooracle,
        address baseToken,
        uint256 baseAmount,
        IWooPPV2.TokenInfo memory baseTokenInfo,
        IWooracleV2_2.State memory baseState
    ) internal view returns (uint256 quoteAmount, uint256 newBasePrice) {
        if (!baseState.woFeasible) revert Errors.OracleInfeasible();
        if (baseState.price <= 0) revert Errors.OraclePriceHalted();

        IWooPPV2.DecimalInfo memory decsInfo = decimalsInfo(wooracle, baseToken);

        uint256 notionalSwap = (baseAmount * baseState.price * decsInfo.quoteDec) /
            decsInfo.baseDec / decsInfo.priceDec;
        if (notionalSwap > baseTokenInfo.maxNotionalSwap) revert Errors.NotionalSwapExceeded();

        // gamma = baseAmount * oracle.price * oracle.k, decimals: 18
        uint256 gamma = (baseAmount * baseState.price * baseState.coeff) /
            decsInfo.priceDec / decsInfo.baseDec;
        if (gamma > baseTokenInfo.maxGamma) revert Errors.GammaExceeded();

        // quoteAmount = baseAmount * oracle.price * (1 - baseAmount * oracle.price * oracle.k - oracle.spread)
        quoteAmount = (
            ((baseAmount * baseState.price * decsInfo.quoteDec) / decsInfo.priceDec) *
            (uint256(1e18) - gamma - baseState.spread)
        ) / 1e18 / decsInfo.baseDec;

        // newBasePrice = oracle.price * (1 - baseAmount * oracle.price * oracle.k)
        newBasePrice = ((uint256(1e18) - gamma) * baseState.price) / 1e18;
    }

    function calcBaseAmountSellQuote(
        address wooracle,
        address baseToken,
        uint256 quoteAmount,
        IWooPPV2.TokenInfo memory baseTokenInfo,
        IWooracleV2_2.State memory baseState
    ) internal view returns (uint256 baseAmount, uint256 newBasePrice) {
        if (!baseState.woFeasible) revert Errors.OracleInfeasible();
        if (baseState.price <= 0) revert Errors.OraclePriceHalted();

        IWooPPV2.DecimalInfo memory decsInfo = decimalsInfo(wooracle, baseToken);

        if (quoteAmount > baseTokenInfo.maxNotionalSwap) revert Errors.NotionalSwapExceeded();

        // gamma = quoteAmount * oracle.k, decimals: 18
        uint256 gamma = (quoteAmount * baseState.coeff) / decsInfo.quoteDec;
        if (gamma > baseTokenInfo.maxGamma) revert Errors.GammaExceeded();

        // baseAmount = quoteAmount / oracle.price * (1 - quoteAmount * oracle.k - oracle.spread)
        baseAmount = (
            ((quoteAmount * decsInfo.baseDec * decsInfo.priceDec) / baseState.price) *
            (uint256(1e18) - gamma - baseState.spread)
        ) / 1e18 / decsInfo.quoteDec;

        // newBasePrice = oracle.price / (1 - quoteAmount * oracle.k)
        newBasePrice = (uint256(1e18) * baseState.price) / (uint256(1e18) - gamma);
    }

    function rawBalance(address token) internal view returns (uint256) {
        (bool success, bytes memory data) = token.staticcall(
            abi.encodeWithSelector(IERC20.balanceOf.selector, address(this))
        );
        if (!success || data.length < 32) revert Errors.FailedToCallBalanceOf();
        return abi.decode(data, (uint256));
    }

    function decimalsInfo(
        address wooracle,
        address baseToken
    ) internal view returns (IWooPPV2.DecimalInfo memory) {
        address quoteToken = IWooracleV2_2(wooracle).quoteToken();
        return
            IWooPPV2.DecimalInfo({
                priceDec: uint64(10) ** IWooracleV2_2(wooracle).decimals(baseToken), // 8
                quoteDec: uint64(10) ** IERC20Metadata(quoteToken).decimals(), // 18 or 6
                baseDec: uint64(10) ** IERC20Metadata(baseToken).decimals() // 18 or 8 or 6
            });
    }

    function maxUInt16(uint16 a, uint16 b) internal pure returns (uint16) {
        return a > b ? a : b;
    }

    function maxUInt64(uint64 a, uint64 b) internal pure returns (uint64) {
        return a > b ? a : b;
    }

    function maxUInt256(uint256 a, uint256 b) internal pure returns (uint256) {
        return a > b ? a : b;
    }
}
