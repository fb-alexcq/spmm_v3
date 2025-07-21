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
import {OwnableUpgradeable} from "@openzeppelin/contracts-upgradeable/access/OwnableUpgradeable.sol";
import {PausableUpgradeable} from "@openzeppelin/contracts-upgradeable/utils/PausableUpgradeable.sol";
import {ReentrancyGuardUpgradeable} from "@openzeppelin/contracts-upgradeable/utils/ReentrancyGuardUpgradeable.sol";

import {TransferHelper} from "@uniswap/v3-periphery/contracts/libraries/TransferHelper.sol";

import {IWOOFiCrossRouterNearIntents} from "../interfaces/cross_chain/IWOOFiCrossRouterNearIntents.sol";
import {IWETH} from "../interfaces/IWETH.sol";
import {IWOOFiRouterV2} from "../interfaces/IWOOFiRouterV2.sol";

import {Errors} from "../libraries/cross_chain/Errors.sol";

/// @title Cross chain router implementation specifically for Near Intents.
/// @notice bridge via Near Intents and swap support both Odos and 1inch
contract WOOFiCrossRouterNearIntents is IWOOFiCrossRouterNearIntents, OwnableUpgradeable, PausableUpgradeable, ReentrancyGuardUpgradeable {
    /* ----- Constants ----- */

    address public constant ETH_PLACEHOLDER = 0xEeeeeEeeeEeEeeEeEeEeeEEEeeeeEeeeeeeeEEeE;
    uint256 public constant FEE_BASE = 1e5;

    /* ----- Variables ----- */

    IWOOFiRouterV2 public woofiRouter;

    address public weth;
    address public feeRecipient;

    uint16 public srcExternalFeeRate; // 1 in 100,000th: default 2.5 bps, unit 0.1 bps

    receive() external payable {}

    /* ----- Constructor ----- */

    /// @custom:oz-upgrades-unsafe-allow constructor
    constructor() {
        _disableInitializers();
    }

    /* ----- Functions ----- */

    function initialize(
        address _owner,
        address _weth,
        address _woofiRouter
    ) external initializer {
        __Ownable_init(_owner);
        __Pausable_init();
        __ReentrancyGuard_init();

        weth = _weth;
        woofiRouter = IWOOFiRouterV2(_woofiRouter);

        srcExternalFeeRate = 25;
    }

    function crossSwap(
        address payable to,
        address nearIntentsDepositTo,
        SrcInfo memory srcInfo,
        SrcExtSwapInfo calldata srcExtSwapInfo
    ) external payable whenNotPaused nonReentrant {
        if (to == address(0)) revert Errors.InvalidTo();
        if (nearIntentsDepositTo == address(0)) revert Errors.InvalidNearIntentsDepositTo();
        if (srcInfo.fromToken == address(0)) revert Errors.InvalidSrcFromToken();

        uint256 bridgeAmount;
        uint256 fee;

        // Step 1: transfer
        if (srcInfo.fromToken == ETH_PLACEHOLDER) {
            if (srcInfo.fromAmount != msg.value) revert Errors.InvalidSrcFromAmount();
        } else {
            TransferHelper.safeTransferFrom(srcInfo.fromToken, _msgSender(), address(this), srcInfo.fromAmount);
        }

        // Step 2: local swap
        if (srcInfo.fromToken == srcInfo.bridgeToken) {
            // No swap needed
            bridgeAmount = srcInfo.fromAmount;
        } else if (srcInfo.fromToken == weth && srcInfo.bridgeToken == ETH_PLACEHOLDER) {
            // No swap needed, but withdraw required
            IWETH(weth).withdraw(srcInfo.fromAmount);
            bridgeAmount = srcInfo.fromAmount;
        } else {
            // Swap required
            TransferHelper.safeApprove(srcInfo.fromToken, address(woofiRouter), srcInfo.fromAmount);
            uint256 valueToSwap = srcInfo.fromToken == ETH_PLACEHOLDER ? srcInfo.fromAmount : 0;
            if (srcExtSwapInfo.swapRouter != address(0)) {
                // External swap via aggregator (1inch or Odos)
                bridgeAmount = woofiRouter.externalSwap{value: valueToSwap}(
                    srcExtSwapInfo.swapRouter,
                    srcExtSwapInfo.swapRouter,
                    srcInfo.fromToken,
                    srcInfo.bridgeToken,
                    srcInfo.fromAmount,
                    srcInfo.minBridgeAmount,
                    payable(address(this)),
                    srcExtSwapInfo.data
                );
                fee = (bridgeAmount * srcExternalFeeRate) / FEE_BASE;
            } else {
                // Swap via WOOFi
                bridgeAmount = woofiRouter.swap{value: valueToSwap}(
                    srcInfo.fromToken,
                    srcInfo.bridgeToken,
                    srcInfo.fromAmount,
                    srcInfo.minBridgeAmount,
                    payable(address(this)),
                    to
                );
            }
        }

        if (_generalBalanceOf(srcInfo.bridgeToken, address(this)) < bridgeAmount) revert Errors.InsufficientSrcBridgeAmount();

        // Step 3: deduct the swap fee and check the slippage
        bridgeAmount -= fee;
        if (bridgeAmount < srcInfo.minBridgeAmount) revert Errors.SrcBridgeAmountIsNotEnough();

        // Step 4: deposit asset to Near Intents
        if (srcInfo.bridgeToken == ETH_PLACEHOLDER) {
            TransferHelper.safeTransferETH(nearIntentsDepositTo, bridgeAmount);
        } else {
            TransferHelper.safeTransfer(srcInfo.bridgeToken, nearIntentsDepositTo, bridgeAmount);
        }

        emit WOOFiCrossSwapOnSrcChain(
            _msgSender(),
            to,
            nearIntentsDepositTo,
            srcInfo.fromToken,
            srcInfo.fromAmount,
            srcInfo.bridgeToken,
            srcInfo.minBridgeAmount,
            bridgeAmount,
            srcExtSwapInfo.swapRouter == address(0) ? 0 : 1,
            fee
        );
    }

    /// @dev OKAY to be public method
    function claimFee(address token) external nonReentrant {
        if (feeRecipient == address(0)) revert Errors.InvalidFeeRecipient();
        uint256 amount = _generalBalanceOf(token, address(this));
        if (amount > 0) {
            if (token == ETH_PLACEHOLDER) {
                TransferHelper.safeTransferETH(feeRecipient, amount);
            } else {
                TransferHelper.safeTransfer(token, feeRecipient, amount);
            }
        }
    }

    function _generalBalanceOf(address token, address who) internal view returns (uint256) {
        return token == ETH_PLACEHOLDER ? who.balance : IERC20(token).balanceOf(who);
    }

    /* ----- Owner & Admin Functions ----- */

    function setFeeRecipient(address _feeRecipient) external onlyOwner {
        feeRecipient = _feeRecipient;
    }

    function setSrcExternalFeeRate(uint16 _srcExternalFeeRate) external onlyOwner {
        srcExternalFeeRate = _srcExternalFeeRate;
    }

    function setWOOFiRouter(address _woofiRouter) external onlyOwner {
        woofiRouter = IWOOFiRouterV2(_woofiRouter);
    }

    function pause() external onlyOwner {
        _pause();
    }

    function unpause() external onlyOwner {
        _unpause();
    }

    function inCaseTokenGotStuck(address _stuckToken) external onlyOwner {
        if (_stuckToken == ETH_PLACEHOLDER) {
            TransferHelper.safeTransferETH(owner(), address(this).balance);
        } else {
            uint256 amount = IERC20(_stuckToken).balanceOf(address(this));
            TransferHelper.safeTransfer(_stuckToken, owner(), amount);
        }
    }
}
