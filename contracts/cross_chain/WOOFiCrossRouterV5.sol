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

import {OptionsBuilder} from "@layerzerolabs/lz-evm-oapp-v2/contracts/oapp/libs/OptionsBuilder.sol";
import {SendParam, MessagingFee, MessagingReceipt} from "@layerzerolabs/lz-evm-oapp-v2/contracts/oft/interfaces/IOFT.sol";
import {OFTComposeMsgCodec} from "@layerzerolabs/lz-evm-oapp-v2/contracts/oft/libs/OFTComposeMsgCodec.sol";
import {ILayerZeroComposer} from "@layerzerolabs/lz-evm-protocol-v2/contracts/interfaces/ILayerZeroComposer.sol";
import {IStargate} from "@stargatefinance/stg-evm-v2/src/interfaces/IStargate.sol";

import {TransferHelper} from "@uniswap/v3-periphery/contracts/libraries/TransferHelper.sol";

import {ISgInfoV2} from "../interfaces/cross_chain/ISgInfoV2.sol";
import {IWOOFiCrossRouterV5} from "../interfaces/cross_chain/IWOOFiCrossRouterV5.sol";
import {IWETH} from "../interfaces/IWETH.sol";
import {IWOOFiRouterV2} from "../interfaces/IWOOFiRouterV2.sol";

/// @title Cross chain router implementation, version 5.
/// @notice V5: bridge via Stargate V2 and swap support both Odos and 1inch
contract WOOFiCrossRouterV5 is IWOOFiCrossRouterV5, ILayerZeroComposer, OwnableUpgradeable, PausableUpgradeable, ReentrancyGuardUpgradeable {
    using OptionsBuilder for bytes;

    /* ----- Constants ----- */

    address public constant ETH_PLACEHOLDER = 0xEeeeeEeeeEeEeeEeEeEeeEEEeeeeEeeeeeeeEEeE;
    uint256 public constant BRIDGE_SLIPPAGE_BASE = 1e4;
    uint256 public constant FEE_BASE = 1e5;

    /* ----- Variables ----- */

    IWOOFiRouterV2 public woofiRouter;
    ISgInfoV2 public sgInfo;

    address public weth;
    address public feeRecipient;
    uint256 public bridgeSlippage; // 1 in 10,000th: default 1%, unit 0.01%

    uint16 public srcExternalFeeRate; // 1 in 100,000th: default 2.5 bps, unit 0.1 bps
    uint16 public dstExternalFeeRate; // 1 in 100,000th: default 2.5 bps, unit 0.1 bps

    mapping(uint32 => address) public woofiCrossRouters; // eid => WOOFiCrossRouterV5 address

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
        address _woofiRouter,
        address _sgInfo
    ) external initializer {
        __Ownable_init(_owner);
        __Pausable_init();
        __ReentrancyGuard_init();

        weth = _weth;
        woofiRouter = IWOOFiRouterV2(_woofiRouter);
        sgInfo = ISgInfoV2(_sgInfo);

        bridgeSlippage = 100;

        srcExternalFeeRate = 25;
        dstExternalFeeRate = 25;
    }

    function crossSwap(
        address payable to,
        SrcInfo memory srcInfo,
        DstInfo calldata dstInfo,
        SrcExtSwapInfo calldata srcExtSwapInfo,
        DstExtSwapInfo calldata dstExtSwapInfo
    ) external payable whenNotPaused nonReentrant {
        require(to != address(0), "WOOFiCrossRouterV5: !to");
        require(srcInfo.fromToken != address(0), "WOOFiCrossRouterV5: !srcInfo.fromToken");
        require(dstInfo.toToken != address(0), "WOOFiCrossRouterV5: !dstInfo.toToken");
        require(
            sgInfo.stargates(sgInfo.sgEidLocal(), srcInfo.bridgeToken) != address(0),
            "WOOFiCrossRouterV5: !srcInfo.bridgeToken"
        );

        uint256 bridgeAmount;
        uint256 fee = 0;

        {
            // Step 1: transfer
            if (srcInfo.fromToken == ETH_PLACEHOLDER) {
                require(srcInfo.fromAmount <= msg.value, "WOOFiCrossRouterV5: !srcInfo.fromAmount");
            } else {
                TransferHelper.safeTransferFrom(srcInfo.fromToken, msg.sender, address(this), srcInfo.fromAmount);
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

            require(
                _generalBalanceOf(srcInfo.bridgeToken, address(this)) >= bridgeAmount,
                "WOOFiCrossRouterV5: BALANCE_NOT_ENOUGH"
            );
        }

        // Step 3: deduct the swap fee
        bridgeAmount -= fee;
        require(bridgeAmount >= srcInfo.minBridgeAmount, "WOOFiCrossRouterV5: !srcInfo.minBridgeAmount");

        // Step 4: cross chain swap by StargateRouterV2
        bytes32 guid = _bridgeByStargateV2(to, bridgeAmount, srcInfo, dstInfo, dstExtSwapInfo);

        emit WOOFiCrossSwapOnSrcChain(
            dstInfo.eid,
            guid,
            _msgSender(),
            to,
            srcInfo.fromToken,
            srcInfo.fromAmount,
            srcInfo.bridgeToken,
            srcInfo.minBridgeAmount,
            bridgeAmount,
            srcExtSwapInfo.swapRouter == address(0) ? 0 : 1,
            fee
        );
    }

    function lzCompose(
        address _from,
        bytes32 _guid,
        bytes calldata _message,
        address,
        bytes calldata
    ) external payable {
        uint32 eidLocal = sgInfo.sgEidLocal();
        require(msg.sender == sgInfo.endpoints(eidLocal), "WOOFiCrossRouterV5: INVALID_CALLER");

        uint32 srcEid = OFTComposeMsgCodec.srcEid(_message);
        uint256 amountLD = OFTComposeMsgCodec.amountLD(_message);

        // Make sure the same order to abi.encode when decode payload
        (address to, address bridgedToken, address toToken, uint256 minToAmount, DstExtSwapInfo memory dstExtSwapInfo) = abi.decode(
            OFTComposeMsgCodec.composeMsg(_message),
            (address, address, address, uint256, DstExtSwapInfo)
        );

        require(_from == sgInfo.stargates(eidLocal, bridgedToken), "WOOFiCrossRouterV5: !_from_NOT_PAIR");

        if (bridgedToken == ETH_PLACEHOLDER) {
            _handleNativeReceived(srcEid, _guid, to, toToken, amountLD, minToAmount, dstExtSwapInfo);
        } else {
            _handleERC20Received(srcEid, _guid, to, toToken, bridgedToken, amountLD, minToAmount, dstExtSwapInfo);
        }
    }

    function quoteLayerZeroFee(
        address to,
        SrcInfo calldata srcInfo,
        DstInfo calldata dstInfo,
        DstExtSwapInfo calldata dstExtSwapInfo
    ) external view returns (uint256, uint256) {
        bytes memory composeMsg = abi.encode(
            to, dstInfo.bridgeToken, dstInfo.toToken, dstInfo.minToAmount, dstExtSwapInfo);

        bytes memory extraOptions = OptionsBuilder.newOptions().addExecutorLzComposeOption(
            0, // _index: The index for the lzCompose() function call.
            dstInfo.dstGasForCall, // _gas The gasLimit for the lzCompose() function call.
            0 // _value The msg.value for the lzCompose() function call.
        );

        if (dstInfo.airdropNativeAmount > 0) {
            extraOptions = extraOptions.addExecutorNativeDropOption(
                dstInfo.airdropNativeAmount,
                _addressToBytes32(to)
            );
        }

        SendParam memory _sendParam = SendParam({
            dstEid: dstInfo.eid,
            to: _addressToBytes32(woofiCrossRouters[dstInfo.eid]),
            amountLD: srcInfo.minBridgeAmount,
            minAmountLD: _amountAfterSlip(srcInfo.minBridgeAmount),
            extraOptions: extraOptions,
            composeMsg: composeMsg,
            oftCmd: ""
        });

        IStargate stargate = IStargate(sgInfo.stargates(sgInfo.sgEidLocal(), srcInfo.bridgeToken));
        MessagingFee memory fee = stargate.quoteSend(_sendParam, false);
        return (fee.nativeFee, fee.lzTokenFee);
    }

    /// @dev OKAY to be public method
    function claimFee(address token) external nonReentrant {
        require(feeRecipient != address(0), "WOOFiCrossRouterV5: !feeRecipient");
        uint256 amount = _generalBalanceOf(token, address(this));
        if (amount > 0) {
            if (token == ETH_PLACEHOLDER) {
                TransferHelper.safeTransferETH(feeRecipient, amount);
            } else {
                TransferHelper.safeTransfer(token, feeRecipient, amount);
            }
        }
    }

    function _bridgeByStargateV2(
        address payable to,
        uint256 bridgeAmount,
        SrcInfo memory srcInfo,
        DstInfo calldata dstInfo,
        DstExtSwapInfo calldata dstExtSwapInfo
    ) internal returns (bytes32) {
        // Compose payload
        bytes memory composeMsg = abi.encode(
            to, dstInfo.bridgeToken, dstInfo.toToken, dstInfo.minToAmount, dstExtSwapInfo);

        bytes memory extraOptions = OptionsBuilder.newOptions().addExecutorLzComposeOption(
            0, // _index: The index for the lzCompose() function call.
            dstInfo.dstGasForCall, // _gas The gasLimit for the lzCompose() function call.
            0 // _value The msg.value for the lzCompose() function call.
        );

        if (dstInfo.airdropNativeAmount > 0) {
            extraOptions = extraOptions.addExecutorNativeDropOption(
                dstInfo.airdropNativeAmount,
                _addressToBytes32(to)
            );
        }

        IStargate stargate = IStargate(sgInfo.stargates(sgInfo.sgEidLocal(), srcInfo.bridgeToken));

        if (srcInfo.bridgeToken != ETH_PLACEHOLDER) {
            TransferHelper.safeApprove(srcInfo.bridgeToken, address(stargate), bridgeAmount);
        }

        SendParam memory _sendParam = SendParam({
            dstEid: dstInfo.eid,
            to: _addressToBytes32(woofiCrossRouters[dstInfo.eid]),
            amountLD: bridgeAmount,
            minAmountLD: _amountAfterSlip(bridgeAmount),
            extraOptions: extraOptions,
            composeMsg: composeMsg,
            oftCmd: ""
        });

        MessagingFee memory messagingFee = stargate.quoteSend(_sendParam, false);
        uint256 valueToSend = (srcInfo.bridgeToken == ETH_PLACEHOLDER)
            ? messagingFee.nativeFee + bridgeAmount
            : messagingFee.nativeFee;
        (MessagingReceipt memory msgReceipt, ) = stargate.send{value: valueToSend}(
            _sendParam,
            messagingFee,
            payable(msg.sender)
        );

        return msgReceipt.guid;
    }

    function _amountAfterSlip(uint256 amount) internal view returns (uint256) {
        return (amount * (BRIDGE_SLIPPAGE_BASE - bridgeSlippage)) / BRIDGE_SLIPPAGE_BASE;
    }

    function _handleNativeReceived(
        uint32 srcEid,
        bytes32 guid,
        address to,
        address toToken,
        uint256 bridgedAmount,
        uint256 minToAmount,
        DstExtSwapInfo memory dstExtSwapInfo
    ) internal {
        address msgSender = _msgSender();

        if (toToken == ETH_PLACEHOLDER) {
            // Directly transfer ETH
            TransferHelper.safeTransferETH(to, bridgedAmount);
            emit WOOFiCrossSwapOnDstChain(
                srcEid,
                guid,
                msgSender,
                to,
                ETH_PLACEHOLDER,
                bridgedAmount,
                0,
                toToken,
                ETH_PLACEHOLDER,
                minToAmount,
                bridgedAmount,
                dstExtSwapInfo.swapRouter == address(0) ? 0 : 1,
                0
            );
            return;
        }

        if (toToken == weth) {
            // Directly transfer WETH
            IWETH(weth).deposit{value: bridgedAmount}();
            TransferHelper.safeTransfer(weth, to, bridgedAmount);
            emit WOOFiCrossSwapOnDstChain(
                srcEid,
                guid,
                msgSender,
                to,
                ETH_PLACEHOLDER,
                bridgedAmount,
                0,
                toToken,
                weth,
                minToAmount,
                bridgedAmount,
                dstExtSwapInfo.swapRouter == address(0) ? 0 : 1,
                0
            );
            return;
        }

        // Now have to swap ETH to `toToken`
        if (dstExtSwapInfo.swapRouter != address(0)) {
            uint256 swapAmount = dstExtSwapInfo.swapAmount;
            // swapAmount more than bridged amount, just send over the bridged token.
            if (swapAmount > bridgedAmount) {
                TransferHelper.safeTransferETH(to, bridgedAmount);
                emit WOOFiCrossSwapOnDstChain(
                    srcEid,
                    guid,
                    msgSender,
                    to,
                    ETH_PLACEHOLDER,
                    bridgedAmount,
                    swapAmount,
                    toToken,
                    ETH_PLACEHOLDER,
                    minToAmount,
                    bridgedAmount,
                    dstExtSwapInfo.swapRouter == address(0) ? 0 : 1,
                    0
                );
                return;
            }
            // NOTE: fee is intended calculating based on bridgedAmount
            uint256 fee = (bridgedAmount * dstExternalFeeRate) / FEE_BASE;
            try
                woofiRouter.externalSwap{value: swapAmount}(
                    dstExtSwapInfo.swapRouter,
                    dstExtSwapInfo.swapRouter,
                    ETH_PLACEHOLDER,
                    toToken,
                    swapAmount,
                    minToAmount,
                    payable(to),
                    dstExtSwapInfo.data
                )
            returns (uint256 realToAmount) {
                emit WOOFiCrossSwapOnDstChain(
                    srcEid,
                    guid,
                    msgSender,
                    to,
                    ETH_PLACEHOLDER,
                    bridgedAmount,
                    swapAmount,
                    toToken,
                    toToken,
                    minToAmount,
                    realToAmount,
                    dstExtSwapInfo.swapRouter == address(0) ? 0 : 1,
                    fee
                );
            } catch {
                TransferHelper.safeTransferETH(to, bridgedAmount);
                emit WOOFiCrossSwapOnDstChain(
                    srcEid,
                    guid,
                    msgSender,
                    to,
                    ETH_PLACEHOLDER,
                    bridgedAmount,
                    swapAmount,
                    toToken,
                    ETH_PLACEHOLDER,
                    minToAmount,
                    bridgedAmount,
                    dstExtSwapInfo.swapRouter == address(0) ? 0 : 1,
                    0
                );
            }
        } else {
            try woofiRouter.swap{value: bridgedAmount}(
                ETH_PLACEHOLDER,
                toToken,
                bridgedAmount,
                minToAmount,
                payable(to),
                to
            ) returns (
                uint256 realToAmount
            ) {
                emit WOOFiCrossSwapOnDstChain(
                    srcEid,
                    guid,
                    msgSender,
                    to,
                    ETH_PLACEHOLDER,
                    bridgedAmount,
                    bridgedAmount,
                    toToken,
                    toToken,
                    minToAmount,
                    realToAmount,
                    dstExtSwapInfo.swapRouter == address(0) ? 0 : 1,
                    0
                );
            } catch {
                TransferHelper.safeTransferETH(to, bridgedAmount);
                emit WOOFiCrossSwapOnDstChain(
                    srcEid,
                    guid,
                    msgSender,
                    to,
                    ETH_PLACEHOLDER,
                    bridgedAmount,
                    bridgedAmount,
                    toToken,
                    ETH_PLACEHOLDER,
                    minToAmount,
                    bridgedAmount,
                    dstExtSwapInfo.swapRouter == address(0) ? 0 : 1,
                    0
                );
            }
        }
    }

    function _handleERC20Received(
        uint32 srcEid,
        bytes32 guid,
        address to,
        address toToken,
        address bridgedToken,
        uint256 bridgedAmount,
        uint256 minToAmount,
        DstExtSwapInfo memory dstExtSwapInfo
    ) internal {
        address msgSender = _msgSender();

        if (toToken == bridgedToken) {
            TransferHelper.safeTransfer(bridgedToken, to, bridgedAmount);
            emit WOOFiCrossSwapOnDstChain(
                srcEid,
                guid,
                msgSender,
                to,
                bridgedToken,
                bridgedAmount,
                0,
                toToken,
                toToken,
                minToAmount,
                bridgedAmount,
                dstExtSwapInfo.swapRouter == address(0) ? 0 : 1,
                0
            );
        } else {
            if (dstExtSwapInfo.swapRouter != address(0)) {
                uint256 swapAmount = dstExtSwapInfo.swapAmount;
                // swapAmount more than bridged amount, just send over the bridged token.
                if (swapAmount > bridgedAmount) {
                    TransferHelper.safeTransfer(bridgedToken, to, bridgedAmount);
                    emit WOOFiCrossSwapOnDstChain(
                        srcEid,
                        guid,
                        msgSender,
                        to,
                        bridgedToken,
                        bridgedAmount,
                        swapAmount,
                        toToken,
                        bridgedToken,
                        minToAmount,
                        bridgedAmount,
                        dstExtSwapInfo.swapRouter == address(0) ? 0 : 1,
                        0
                    );
                    return;
                }
                // NOTE: fee is intended calculating based on bridgedAmount
                uint256 fee = (bridgedAmount * dstExternalFeeRate) / FEE_BASE;
                TransferHelper.safeApprove(bridgedToken, address(woofiRouter), swapAmount);
                try
                    woofiRouter.externalSwap(
                        dstExtSwapInfo.swapRouter,
                        dstExtSwapInfo.swapRouter,
                        bridgedToken,
                        toToken,
                        swapAmount,
                        minToAmount,
                        payable(to),
                        dstExtSwapInfo.data
                    )
                returns (uint256 realToAmount) {
                    emit WOOFiCrossSwapOnDstChain(
                        srcEid,
                        guid,
                        msgSender,
                        to,
                        bridgedToken,
                        bridgedAmount,
                        swapAmount,
                        toToken,
                        toToken,
                        minToAmount,
                        realToAmount,
                        dstExtSwapInfo.swapRouter == address(0) ? 0 : 1,
                        fee
                    );
                } catch {
                    TransferHelper.safeApprove(bridgedToken, address(woofiRouter), 0);
                    TransferHelper.safeTransfer(bridgedToken, to, bridgedAmount);
                    emit WOOFiCrossSwapOnDstChain(
                        srcEid,
                        guid,
                        msgSender,
                        to,
                        bridgedToken,
                        bridgedAmount,
                        swapAmount,
                        toToken,
                        bridgedToken,
                        minToAmount,
                        bridgedAmount,
                        dstExtSwapInfo.swapRouter == address(0) ? 0 : 1,
                        0
                    );
                }
            } else {
                TransferHelper.safeApprove(bridgedToken, address(woofiRouter), bridgedAmount);
                try woofiRouter.swap(
                    bridgedToken,
                    toToken,
                    bridgedAmount,
                    minToAmount,
                    payable(to),
                    to
                ) returns (
                    uint256 realToAmount
                ) {
                    emit WOOFiCrossSwapOnDstChain(
                        srcEid,
                        guid,
                        msgSender,
                        to,
                        bridgedToken,
                        bridgedAmount,
                        bridgedAmount,
                        toToken,
                        toToken,
                        minToAmount,
                        realToAmount,
                        dstExtSwapInfo.swapRouter == address(0) ? 0 : 1,
                        0
                    );
                } catch {
                    TransferHelper.safeApprove(bridgedToken, address(woofiRouter), 0);
                    TransferHelper.safeTransfer(bridgedToken, to, bridgedAmount);
                    emit WOOFiCrossSwapOnDstChain(
                        srcEid,
                        guid,
                        msgSender,
                        to,
                        bridgedToken,
                        bridgedAmount,
                        bridgedAmount,
                        toToken,
                        bridgedToken,
                        minToAmount,
                        bridgedAmount,
                        dstExtSwapInfo.swapRouter == address(0) ? 0 : 1,
                        0
                    );
                }
            }
        }
    }

    function _generalBalanceOf(address token, address who) internal view returns (uint256) {
        return token == ETH_PLACEHOLDER ? who.balance : IERC20(token).balanceOf(who);
    }

    function _addressToBytes32(address _address) internal pure returns (bytes32) {
        return bytes32(uint256(uint160(_address)));
    }

    /* ----- Owner & Admin Functions ----- */

    function setFeeRecipient(address _feeRecipient) external onlyOwner {
        feeRecipient = _feeRecipient;
    }

    function setWOOFiRouter(address _woofiRouter) external onlyOwner {
        require(_woofiRouter != address(0), "WOOFiCrossRouterV5: !_woofiRouter");
        woofiRouter = IWOOFiRouterV2(_woofiRouter);
    }

    function setSgInfo(address _sgInfo) external onlyOwner {
        require(_sgInfo != address(0), "WOOFiCrossRouterV5: !_sgInfo");
        sgInfo = ISgInfoV2(_sgInfo);
    }

    function setBridgeSlippage(uint256 _bridgeSlippage) external onlyOwner {
        require(_bridgeSlippage <= BRIDGE_SLIPPAGE_BASE, "WOOFiCrossRouterV5: !_bridgeSlippage");
        bridgeSlippage = _bridgeSlippage;
    }

    function setWOOFiCrossRouter(uint32 _eid, address _crossRouter) external onlyOwner {
        require(_crossRouter != address(0), "WOOFiCrossRouterV5: !_crossRouter");
        woofiCrossRouters[_eid] = _crossRouter;
    }

    function pause() external onlyOwner {
        _pause();
    }

    function unpause() external onlyOwner {
        _unpause();
    }

    function inCaseTokenGotStuck(address _stuckToken) external onlyOwner {
        if (_stuckToken == ETH_PLACEHOLDER) {
            TransferHelper.safeTransferETH(msg.sender, address(this).balance);
        } else {
            uint256 amount = IERC20(_stuckToken).balanceOf(address(this));
            TransferHelper.safeTransfer(_stuckToken, msg.sender, amount);
        }
    }
}
