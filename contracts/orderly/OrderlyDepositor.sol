// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

// OpenZeppelin Contracts
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {Initializable} from "@openzeppelin/contracts-upgradeable/proxy/utils/Initializable.sol";
import {OwnableUpgradeable} from "@openzeppelin/contracts-upgradeable/access/OwnableUpgradeable.sol";
import {PausableUpgradeable} from "@openzeppelin/contracts-upgradeable/utils/PausableUpgradeable.sol";
import {ReentrancyGuardUpgradeable} from "@openzeppelin/contracts-upgradeable/utils/ReentrancyGuardUpgradeable.sol";

// LayerZero Contracts
import {OptionsBuilder} from "@layerzerolabs/lz-evm-oapp-v2/contracts/oapp/libs/OptionsBuilder.sol";
import {SendParam, MessagingFee, MessagingReceipt} from "@layerzerolabs/lz-evm-oapp-v2/contracts/oft/interfaces/IOFT.sol";

// Stargate Contracts
import {IStargate} from "@stargatefinance/stg-evm-v2/src/interfaces/IStargate.sol";

// Uniswap Periphery
import {TransferHelper} from "@uniswap/v3-periphery/contracts/libraries/TransferHelper.sol";

// Local Contracts
import {ISgInfoV2} from "../interfaces/cross_chain/ISgInfoV2.sol";
import {IOrderlyDepositor} from "../interfaces/orderly/IOrderlyDepositor.sol";
import {IWETH} from "../interfaces/IWETH.sol";
import {IWOOFiRouterV2} from "../interfaces/IWOOFiRouterV2.sol";

import {Errors} from "../libraries/orderly/Errors.sol";

abstract contract OrderlyDepositor is
    IOrderlyDepositor,
    Initializable,
    OwnableUpgradeable,
    PausableUpgradeable,
    ReentrancyGuardUpgradeable
{
    using OptionsBuilder for bytes;

    /* ----- Constants ----- */

    address public constant ETH_PLACEHOLDER = 0xEeeeeEeeeEeEeeEeEeEeeEEEeeeeEeeeeeeeEEeE;
    uint256 public constant BRIDGE_SLIPPAGE_BASE = 1e4;

    /* ----- Variables ----- */

    IWOOFiRouterV2 public woofiRouter;
    ISgInfoV2 public sgInfo;

    address public weth;
    uint256 public bridgeSlippage; // 1 in 10,000th: default 1%, unit 0.01%

    mapping(uint32 => address) public depositors; // lz chain id => depositor address

    receive() external payable {}

    /* ----- Initializer ----- */

    function __OrderlyDepositor_init(
        address _owner,
        address _weth,
        address _woofiRouter,
        address _sgInfo
    ) internal onlyInitializing {
        __OrderlyDepositor_init_unchained(_owner, _weth, _woofiRouter, _sgInfo);
    }

    function __OrderlyDepositor_init_unchained(
        address _owner,
        address _weth,
        address _woofiRouter,
        address _sgInfo
    ) internal onlyInitializing {
        __Ownable_init(_owner);
        __Pausable_init();
        __ReentrancyGuard_init();

        weth = _weth;
        woofiRouter = IWOOFiRouterV2(_woofiRouter);
        sgInfo = ISgInfoV2(_sgInfo);

        bridgeSlippage = 20;
    }

    /* ----- Functions ----- */

    function quoteLayerZeroFee(
        SrcInfo calldata srcInfo,
        DstInfo calldata dstInfo,
        bytes calldata composeMsg
    ) external view returns (uint256, uint256) {
        bytes memory extraOptions = OptionsBuilder.newOptions().addExecutorLzComposeOption(
            0, // _index: The index for the lzCompose() function call.
            dstInfo.dstGasForCall, // _gas: The gasLimit for the lzCompose() function call.
            dstInfo.orderlyBridgeFee // _value: The msg.value for the lzCompose() function call.
        );

        SendParam memory _sendParam = SendParam({
            dstEid: dstInfo.eid,
            to: _addressToBytes32(depositors[dstInfo.eid]),
            amountLD: srcInfo.minBridgeAmount,
            minAmountLD: _amountAfterSlippage(srcInfo.minBridgeAmount),
            extraOptions: extraOptions,
            composeMsg: composeMsg,
            oftCmd: ""
        });

        IStargate stargate = IStargate(sgInfo.stargates(sgInfo.sgEidLocal(), srcInfo.bridgeToken));
        MessagingFee memory fee = stargate.quoteSend(_sendParam, false);
        return (fee.nativeFee, fee.lzTokenFee);
    }

    function _swapOnSrc(
        address receiver,
        SrcInfo calldata srcInfo,
        SrcExtSwapInfo calldata srcExtSwapInfo
    ) internal returns (uint256 bridgeAmount) {
        uint256 bridgeBalBefore = _generalBalanceOf(srcInfo.bridgeToken, address(this));
        if (srcInfo.bridgeToken == ETH_PLACEHOLDER) {
            bridgeBalBefore -= msg.value;
        }

        if (srcInfo.fromToken == ETH_PLACEHOLDER) {
            if (srcInfo.fromAmount > msg.value) revert Errors.InvalidSrcFromAmount();
        } else {
            TransferHelper.safeTransferFrom(srcInfo.fromToken, msg.sender, address(this), srcInfo.fromAmount);
        }

        if (srcInfo.fromToken == srcInfo.bridgeToken) {
            bridgeAmount = srcInfo.fromAmount;
        } else if (srcInfo.fromToken == weth && srcInfo.bridgeToken == ETH_PLACEHOLDER) {
            IWETH(weth).withdraw(srcInfo.fromAmount);
            bridgeAmount = srcInfo.fromAmount;
        } else {
            _approve(srcInfo.fromToken, address(woofiRouter), srcInfo.fromAmount);
            uint256 valueToSwap = srcInfo.fromToken == ETH_PLACEHOLDER ? srcInfo.fromAmount : 0;
            if (srcExtSwapInfo.swapRouter != address(0)) {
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
            } else {
                bridgeAmount = woofiRouter.swap{value: valueToSwap}(
                    srcInfo.fromToken,
                    srcInfo.bridgeToken,
                    srcInfo.fromAmount,
                    srcInfo.minBridgeAmount,
                    payable(address(this)),
                    receiver
                );
            }
        }

        uint256 bridgeBalAfter = _generalBalanceOf(srcInfo.bridgeToken, address(this));
        if (bridgeAmount > bridgeBalAfter - bridgeBalBefore) revert Errors.InvalidBridgeAmount();

        if (bridgeAmount < srcInfo.minBridgeAmount) revert Errors.BridgeTokenNotEnough();
    }

    function _swapOnDst(
        address receiver,
        address bridgeToken,
        uint256 bridgeAmount,
        address toToken,
        uint256 minToAmount,
        DstExtSwapInfo memory dstExtSwapInfo
    ) internal returns (uint256 depositAmount, uint256 swapBridgeAmount, bool ableToDeposit) {
        bool bridgeTokenIsETH = bridgeToken == ETH_PLACEHOLDER;
        ableToDeposit = true; // initialize to true
        if (bridgeToken == toToken) {
            // keep swapBridgeAmount to 0
            depositAmount = bridgeAmount;
        } else {
            if (dstExtSwapInfo.swapRouter != address(0)) {
                swapBridgeAmount = dstExtSwapInfo.swapAmount;
                if (swapBridgeAmount > bridgeAmount) {
                    _transfer(bridgeToken, receiver, bridgeAmount);
                    ableToDeposit = false;
                } else {
                    _approve(bridgeToken, address(woofiRouter), swapBridgeAmount);
                    try woofiRouter.externalSwap{value: bridgeTokenIsETH ? swapBridgeAmount : 0}(
                        dstExtSwapInfo.swapRouter,
                        dstExtSwapInfo.swapRouter,
                        bridgeToken,
                        toToken,
                        swapBridgeAmount,
                        minToAmount,
                        payable(address(this)),
                        dstExtSwapInfo.data
                    ) returns (uint256 toAmount) {
                        depositAmount = toAmount;
                    } catch {
                        _approve(bridgeToken, address(woofiRouter), 0);
                        _transfer(bridgeToken, receiver, bridgeAmount);
                        ableToDeposit = false;
                    }
                }
            } else {
                swapBridgeAmount = bridgeAmount;
                _approve(bridgeToken, address(woofiRouter), swapBridgeAmount);
                try woofiRouter.swap{value: bridgeTokenIsETH ? swapBridgeAmount : 0}(
                    bridgeToken,
                    toToken,
                    swapBridgeAmount,
                    minToAmount,
                    payable(address(this)),
                    receiver
                ) returns (uint256 toAmount) {
                    depositAmount = toAmount;
                } catch {
                    _approve(bridgeToken, address(woofiRouter), 0);
                    _transfer(bridgeToken, receiver, bridgeAmount);
                    ableToDeposit = false;
                }
            }
        }
    }

    function _bridgeByStargateV2(
        uint256 bridgeAmount,
        SrcInfo memory srcInfo,
        DstInfo calldata dstInfo,
        bytes memory composeMsg
    ) internal returns (bytes32) {
        address dstDepositor = depositors[dstInfo.eid];
        if (dstDepositor == address(0)) revert Errors.DstDepositorNotSet();

        bytes memory extraOptions = OptionsBuilder.newOptions().addExecutorLzComposeOption(
            0, // _index: The index for the lzCompose() function call.
            dstInfo.dstGasForCall, // _gas: The gasLimit for the lzCompose() function call.
            dstInfo.orderlyBridgeFee // _value: The msg.value for the lzCompose() function call.
        );

        IStargate stargate = IStargate(sgInfo.stargates(sgInfo.sgEidLocal(), srcInfo.bridgeToken));

        _approve(srcInfo.bridgeToken, address(stargate), bridgeAmount);

        SendParam memory _sendParam = SendParam({
            dstEid: dstInfo.eid,
            to: _addressToBytes32(dstDepositor),
            amountLD: bridgeAmount,
            minAmountLD: _amountAfterSlippage(bridgeAmount),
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
            msg.sender
        );

        return msgReceipt.guid;
    }

    function _approve(address token, address spender, uint256 amount) internal {
        if (token != ETH_PLACEHOLDER) {
            TransferHelper.safeApprove(token, spender, amount);
        }
    }

    function _transfer(address token, address receiver, uint256 amount) internal {
        if (token == ETH_PLACEHOLDER) {
            TransferHelper.safeTransferETH(receiver, amount);
        } else {
            TransferHelper.safeTransfer(token, receiver, amount);
        }
    }

    function _validateCrossDepositParams(
        address receiver,
        SrcInfo calldata srcInfo,
        DstInfo calldata dstInfo
    ) internal view {
        if (receiver == address(0)) revert Errors.InvalidReceiver();
        if (srcInfo.fromToken == address(0)) revert Errors.InvalidSrcFromToken();
        if (dstInfo.toToken == address(0)) revert Errors.InvalidDstToToken();
        if (sgInfo.stargates(sgInfo.sgEidLocal(), srcInfo.bridgeToken) == address(0)) revert Errors.InvalidSrcBridgeToken();
    }

    function _generalBalanceOf(address token, address who) internal view returns (uint256) {
        return token == ETH_PLACEHOLDER ? who.balance : IERC20(token).balanceOf(who);
    }

    function _addressToBytes32(address _address) internal pure returns (bytes32) {
        return bytes32(uint256(uint160(_address)));
    }

    function _amountAfterSlippage(uint256 amount) internal view returns (uint256) {
        return (amount * (BRIDGE_SLIPPAGE_BASE - bridgeSlippage)) / BRIDGE_SLIPPAGE_BASE;
    }

    /* ----- Owner Setter ----- */

    function setWOOFiRouter(address _woofiRouter) external onlyOwner {
        if (_woofiRouter == address(0)) revert Errors.InvalidWOOFiRouter();
        woofiRouter = IWOOFiRouterV2(_woofiRouter);
    }

    function setBridgeSlippage(uint256 _bridgeSlippage) external onlyOwner {
        if (_bridgeSlippage > BRIDGE_SLIPPAGE_BASE) revert Errors.InvalidBridgeSlippage();
        bridgeSlippage = _bridgeSlippage;
    }

    function setDepositor(uint16 _chainId, address _depositor) external onlyOwner {
        if (_depositor == address(0)) revert Errors.InvalidDepositor();
        depositors[_chainId] = _depositor;
    }

    /* ----- Owner Operations ----- */

    function pause() external onlyOwner {
        _pause();
    }

    function unpause() external onlyOwner {
        _unpause();
    }

    function inCaseTokenGotStuck(address _stuckToken, uint256 _amount) external onlyOwner {
        _transfer(_stuckToken, msg.sender, _amount);
    }
}
