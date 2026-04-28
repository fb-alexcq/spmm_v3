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

library Errors {
    error NotAdmin();
    error NotGasSetter();
    error NotPauser();
    error CapExceeded();
    error InsufficientQuoteTokenForSwapFee();
    error InsufficientQuoteToken();
    error InsufficientBaseToken1();
    error InsufficientToToken();
    error Deprecated1();
    error GasPriceTooHigh();
    error InvalidFeeAddress();
    error FeeRateExceeded();
    error InsufficientDepositAmount();
    error InvalidToken();
    error InvalidPool();
    error InvalidBaseToken();
    error InvalidBaseToken1();
    error InvalidBaseToken2();
    error InvalidTo();
    error BaseQuoteConflict();
    error Base1Base2Conflict();
    error InsufficientBaseToken();
    error QuoteAmountIsNotEnough();
    error BaseAmountIsNotEnough();
    error Base2AmountIsNotEnough();
    error FailedToCallBalanceOf();
    error OracleInfeasible();
    error OraclePriceHalted();
    error NotionalSwapExceeded();
    error GammaExceeded();
    error InvalidWooracle();
    error StaleChainlinkPrice();
    error InvalidChainlinkPrice();
}
