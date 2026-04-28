// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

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

import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {IERC20Metadata} from "@openzeppelin/contracts/token/ERC20/extensions/IERC20Metadata.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";

import {IUniversalRouter} from "@uniswap/universal-router/contracts/interfaces/IUniversalRouter.sol";
import {Commands} from "@uniswap/universal-router/contracts/libraries/Commands.sol";

import {TransferHelper} from "@uniswap/v3-periphery/contracts/libraries/TransferHelper.sol";

import {IHooks} from "@uniswap/v4-core/src/interfaces/IHooks.sol";
import {PoolKey} from "@uniswap/v4-core/src/types/PoolKey.sol";
import {Currency, CurrencyLibrary} from "@uniswap/v4-core/src/types/Currency.sol";

import {IV4Router} from "@uniswap/v4-periphery/src/interfaces/IV4Router.sol";
import {ActionConstants} from "@uniswap/v4-periphery/src/libraries/ActionConstants.sol";
import {Actions} from "@uniswap/v4-periphery/src/libraries/Actions.sol";

import {AggregatorV3Interface} from "../interfaces/AggregatorV3Interface.sol";
import {IPermit2} from "../interfaces/IPermit2.sol";
import {IWETH} from "../interfaces/IWETH.sol";

import {Errors} from "../libraries/staking/Errors.sol";

contract BuybackSwap is Ownable {
    /* ----- Constant variables ----- */

    address public constant ETH = address(0);
    address public constant WETH = 0x82aF49447D8a07e3bd95BD0d56f35241523fBab1;
    address public constant USDC = 0xaf88d065e77c8cC2239327C5EDb3A432268e5831;
    address public constant WOO = 0xcAFcD85D8ca7Ad1e1C6F82F651fA15E33AEfD07b;

    uint256 public constant SLIPPAGE_BASE = 10000;

    IUniversalRouter public immutable universalRouter;
    IPermit2 public immutable permit2;

    /* ----- State variables ----- */

    address public stakingManager;

    uint24 public feeETHUSDC;
    uint24 public feeETHWOO;
    uint256 public slippage; // 1 in 10000th: e.g. 100 = 1%; 50 = 0.5%, 10 = 0.1%
    uint256 public oracleTTL;

    mapping (uint24 => int24) feeToTickSpacing;
    
    mapping(address => address) public oracles;

    receive() external payable {}

    constructor(address _owner, address _universalRouter, address _permit2, address _stakingManager) Ownable(_owner) {
        universalRouter = IUniversalRouter(_universalRouter);
        permit2 = IPermit2(_permit2);

        stakingManager = _stakingManager;

        feeETHUSDC = 500;
        feeETHWOO = 3000;
        slippage = 50;
        oracleTTL = 3 hours;

        feeToTickSpacing[500] = 10;
        feeToTickSpacing[3000] = 60;

        _initOracles();
    }

    modifier onlyStakingManager() {
        if (msg.sender != stakingManager) revert Errors.CallerMustBeStakingManager();
        _;
    }

    function _initOracles() internal {
        oracles[ETH] = 0x639Fe6ab55C921f74e7fac1ee960C0B6293ba612;
        oracles[WETH] = 0x639Fe6ab55C921f74e7fac1ee960C0B6293ba612;
        oracles[USDC] = 0x50834F3163758fcC1Df9973b6e91f0F0F0434aD3;
        oracles[WOO] = 0x5e2b5C5C07cCA3437c4D724225Bb42c7E55d1597;
    }

    function swap(
        address tokenIn,
        address tokenOut,
        uint256 amountIn,
        uint256 minAmountOut,
        address to,
        address /*rebateTo*/
    ) external onlyStakingManager returns (uint256 toAmount) {
        if (tokenIn != USDC) {
            return 0;
        }
        if (tokenOut != WOO) revert Errors.ToTokenInvalid();
        if (IERC20(tokenIn).balanceOf(address(this)) < amountIn) revert Errors.TokenInInsufficient();

        // Calculate minimum WOO amount with slippage protection
        uint256 minWOOAmount = _getMinWOOAmount(tokenIn, amountIn);
        if (minWOOAmount < minAmountOut) revert Errors.InvalidMinWOOAmount();

        toAmount = _swapUSDCToWOOViaETH(amountIn, minWOOAmount, to);
    }

    function _swapUSDCToWOOViaETH(
        uint256 usdcAmount,
        uint256 minWOOAmount,
        address recipient
    ) internal returns (uint256 wooAmount) {
        // Store previous balance to calculate exact output
        // uint256 prevWOOBal = IERC20(WOO).balanceOf(address(this));

        TransferHelper.safeApprove(USDC, address(permit2), usdcAmount);
        permit2.approve(USDC, address(universalRouter), uint160(usdcAmount), uint48(block.timestamp));
        // Execute USDC -> ETH swap first
        uint256 ethAmount = _executeV3Swap(USDC, ETH, feeETHUSDC, usdcAmount, 0);
        // uint256 ethAmount = _executeV4Swap(USDC, ETH, feeETHUSDC, usdcAmount, 0);
        TransferHelper.safeApprove(USDC, address(permit2), 0);

        // Execute ETH -> WOO swap
        wooAmount = _executeV4Swap(ETH, WOO, feeETHWOO, ethAmount, minWOOAmount);

        // Calculate actual WOO received
        // uint256 curWOOBal = IERC20(WOO).balanceOf(address(this));
        // wooAmount = curWOOBal - prevWOOBal;

        // Transfer WOO to recipient
        if (wooAmount > 0) {
            TransferHelper.safeTransfer(WOO, recipient, wooAmount);
        }
    }

    function _executeV3Swap(
        address tokenIn,
        address tokenOut,
        uint24 fee,
        uint256 amountIn,
        uint256 minAmountOut
    ) internal returns (uint256 amountOut) {
        // Store previous balance to calculate output
        uint256 prevBal = _getTokenBalance(tokenOut);

        bytes memory commands = abi.encodePacked(
            uint8(Commands.V3_SWAP_EXACT_IN),
            uint8(Commands.UNWRAP_WETH)
        );

        bytes[] memory inputs = new bytes[](2);

        // Left WETH on UniversalRouter, then unwrap it to send back ETH in the inputs[1]
        address recipient = ActionConstants.ADDRESS_THIS;

        address _tokenOut = tokenOut == ETH ? WETH : tokenOut;
        bytes memory path = abi.encodePacked(tokenIn, fee, _tokenOut);
        bool payerIsUser = true;

        inputs[0] = abi.encode(
            recipient,
            amountIn,
            minAmountOut,
            path,
            payerIsUser
        );

        inputs[1] = abi.encode(
            address(this), // The send back ETH recipient address
            minAmountOut
        );

        uint256 attachETH = tokenIn == ETH ? amountIn : 0;
        // Execute the swap
        universalRouter.execute{value: attachETH}(commands, inputs, block.timestamp);

        // Calculate output amount
        uint256 curBal = _getTokenBalance(tokenOut);

        amountOut = curBal - prevBal;

        if (amountOut < minAmountOut) revert Errors.AmountOutInsufficient();
    }

    function _executeV4Swap(
        address tokenIn,
        address tokenOut,
        uint24 fee,
        uint256 amountIn,
        uint256 minAmountOut
    ) internal returns (uint256 amountOut) {
        // Store previous balance to calculate output
        uint256 prevBal = _getTokenBalance(tokenOut);

        // Prepare V4_SWAP command (0x10)
        bytes memory commands = abi.encodePacked(uint8(Commands.V4_SWAP));

        bytes[] memory inputs = new bytes[](1);

        // Prepare V4Router actions
        bytes memory actions = abi.encodePacked(
            uint8(Actions.SWAP_EXACT_IN_SINGLE),
            uint8(Actions.SETTLE_ALL),
            uint8(Actions.TAKE_ALL)
        );

        // Create PoolKey
        PoolKey memory poolKey = PoolKey({
            currency0: Currency.wrap(tokenIn < tokenOut ? tokenIn : tokenOut),
            currency1: Currency.wrap(tokenIn < tokenOut ? tokenOut : tokenIn),
            fee: fee,
            tickSpacing: feeToTickSpacing[fee],
            hooks: IHooks(address(0))
        });

        // Prepare parameters for each action
        bytes[] memory params = new bytes[](3);
        bool zeroForOne = tokenIn < tokenOut;
        params[0] = abi.encode(
            IV4Router.ExactInputSingleParams({
                poolKey: poolKey,
                zeroForOne: zeroForOne,
                amountIn: uint128(amountIn),
                amountOutMinimum: uint128(minAmountOut),
                hookData: bytes("")
            })
        );
        if (zeroForOne) {
            params[1] = abi.encode(poolKey.currency0, amountIn);
            params[2] = abi.encode(poolKey.currency1, minAmountOut);
        } else {
            params[1] = abi.encode(poolKey.currency1, amountIn);
            params[2] = abi.encode(poolKey.currency0, minAmountOut);
        }

        // Combine actions and params into inputs
        inputs[0] = abi.encode(actions, params);

        uint256 attachETH = tokenIn == ETH ? amountIn : 0;
        // Execute the swap
        universalRouter.execute{value: attachETH}(commands, inputs, block.timestamp);

        // Calculate output amount
        uint256 curBal = _getTokenBalance(tokenOut);
        
        amountOut = curBal - prevBal;

        if (amountOut < minAmountOut) revert Errors.AmountOutInsufficient();
    }

    function _getTokenBalance(address token) internal view returns (uint256) {
        if (token == ETH) {
            return address(this).balance;
        } else {
            return IERC20(token).balanceOf(address(this));
        }
    }

    // Calculate minimum WOO amount, based on Chainlink oracle price
    function _getMinWOOAmount(address _fromToken, uint256 _fromAmount) internal view returns (uint256 wooAmount) {
        if (oracles[WOO] == address(0) || oracles[_fromToken] == address(0)) revert Errors.OracleNotSet();

        AggregatorV3Interface baseOracle = AggregatorV3Interface(oracles[WOO]);
        AggregatorV3Interface quoteOracle = AggregatorV3Interface(oracles[_fromToken]);

        if (baseOracle.decimals() != quoteOracle.decimals()) revert Errors.OraclePriceDecimalsNotEqual();

        (uint80 baseRoundId, int256 rawBaseRefPrice, , uint256 baseUpdatedAt, uint80 baseAnsweredInRound) = baseOracle.latestRoundData();
        (uint80 quoteRoundId, int256 rawQuoteRefPrice, , uint256 quoteUpdatedAt, uint80 quoteAnsweredInRound) = quoteOracle.latestRoundData();

        if (rawBaseRefPrice <= 0 || rawQuoteRefPrice <= 0) revert Errors.InvalidChainlinkPrice();
        if (baseAnsweredInRound < baseRoundId || quoteAnsweredInRound < quoteRoundId) revert Errors.ChainlinkRoundIncomplete();
        if (baseUpdatedAt < block.timestamp - oracleTTL) revert Errors.BaseUpdatedAtTooLate();
        if (_fromToken != USDC) {
            if (quoteUpdatedAt < block.timestamp - oracleTTL) revert Errors.QuoteUpdatedAtTooLate();
        }

        uint256 baseRefPrice = uint256(rawBaseRefPrice);
        uint256 quoteRefPrice = uint256(rawQuoteRefPrice);

        // Handle decimal differences between fromToken and WOO token
        uint8 fromTokenDecimals = IERC20Metadata(_fromToken).decimals();
        uint8 wooTokenDecimals = IERC20Metadata(WOO).decimals();

        uint256 adjustedAmount = _fromAmount;
        if (fromTokenDecimals != wooTokenDecimals) {
            if (fromTokenDecimals < wooTokenDecimals) {
                // Scale up fromAmount to match WOO token decimals
                adjustedAmount = _fromAmount * (10 ** (wooTokenDecimals - fromTokenDecimals));
            } else {
                // Scale down fromAmount to match WOO token decimals
                adjustedAmount = _fromAmount / (10 ** (fromTokenDecimals - wooTokenDecimals));
            }
        }

        return (((adjustedAmount * quoteRefPrice) / baseRefPrice) * (SLIPPAGE_BASE - slippage)) / SLIPPAGE_BASE;
    }

    function setStakingManager(address _stakingManager) external onlyOwner {
        stakingManager = _stakingManager;
    }

    function setFeeETHUSDC(uint24 _fee) external onlyOwner {
        feeETHUSDC = _fee;
    }

    function setFeeETHWOO(uint24 _fee) external onlyOwner {
        feeETHWOO = _fee;
    }

    function setSlippage(uint256 _slippage) external onlyOwner {
        if (_slippage > SLIPPAGE_BASE) revert Errors.SlippageInvalid();
        slippage = _slippage;
    }

    function setOracleTTL(uint256 _oracleTTL) external onlyOwner {
        oracleTTL = _oracleTTL;
    }

    function setFeeToTickSpacing(uint24 _fee, int24 _tickSpacing) external onlyOwner {
        feeToTickSpacing[_fee] = _tickSpacing;
    }

    function setOracle(address _token, address _oracle) external onlyOwner {
        oracles[_token] = _oracle;
    }

    function inCaseTokensGotStuck(address[] memory _tokens) external onlyOwner {
        unchecked {
            for (uint256 i = 0; i < _tokens.length; i++) {
                address _token = _tokens[i];
                uint256 bal = _getTokenBalance(_token);
                if (_token == ETH) {
                    TransferHelper.safeTransferETH(owner(), bal);
                } else {
                    if (_token == WETH) {
                        IWETH(WETH).withdraw(bal);
                        TransferHelper.safeTransferETH(owner(), bal);
                    } else {
                        TransferHelper.safeTransfer(_token, owner(), bal);
                    }
                }
            }
        }
    }
}
