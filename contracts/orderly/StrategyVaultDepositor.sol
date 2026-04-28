// // SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

// LayerZero Contracts
import {OFTComposeMsgCodec} from "@layerzerolabs/lz-evm-oapp-v2/contracts/oft/libs/OFTComposeMsgCodec.sol";
import {ILayerZeroComposer} from "@layerzerolabs/lz-evm-protocol-v2/contracts/interfaces/ILayerZeroComposer.sol";

// Uniswap Periphery
import {TransferHelper} from "@uniswap/v3-periphery/contracts/libraries/TransferHelper.sol";

// Local Contracts
import {IWETH} from "../interfaces/IWETH.sol";
import {IOrderlyStrategyVault} from "../interfaces/orderly/IOrderlyStrategyVault.sol";

import {Errors} from "../libraries/orderly/Errors.sol";

import {OrderlyDepositor} from "./OrderlyDepositor.sol";

contract StrategyVaultDepositor is OrderlyDepositor, ILayerZeroComposer {
    /* ----- Variables ----- */

    mapping(uint32 => mapping(address => bool)) public approvedStrategyVaults; // lz chain id => strategy vault address => approved or not

    /* ----- Constructor ----- */

    /// @custom:oz-upgrades-unsafe-allow constructor
    constructor() {
        _disableInitializers();
    }

    /* ----- Initializer ----- */

    function initialize(
        address _owner,
        address _weth,
        address _woofiRouter,
        address _sgInfo
    ) external initializer {
        __OrderlyDepositor_init(_owner, _weth, _woofiRouter, _sgInfo);
    }

    /* ----- Functions ----- */

    function deposit(
        address receiver,
        uint128 orderlyBridgeFee,
        SrcInfo calldata info,
        SrcExtSwapInfo calldata extSwapInfo,
        StrategyAccountInfo calldata strategyAccountInfo
    ) external payable whenNotPaused nonReentrant {
        if (!approvedStrategyVaults[sgInfo.sgEidLocal()][strategyAccountInfo.strategyVault]) revert Errors.StrategyVaultNotApproved();

        address toToken = info.bridgeToken;
        uint256 depositAmount = _swapOnSrc(receiver, info, extSwapInfo);

        (
            uint256 valueToDeposit,
            IOrderlyStrategyVault.DepositParams memory depositParams
        ) = _prepareDepositToStrategyVault(receiver, toToken, depositAmount, orderlyBridgeFee, strategyAccountInfo);
        IOrderlyStrategyVault strategyVault = IOrderlyStrategyVault(strategyAccountInfo.strategyVault);
        _approve(toToken, address(strategyVault), depositAmount);
        strategyVault.deposit{value: valueToDeposit}(depositParams);

        emit OrderlyDeposit(
            msg.sender,
            receiver,
            info.fromToken,
            info.fromAmount,
            toToken,
            info.minBridgeAmount,
            extSwapInfo.swapRouter == address(0) ? SwapType.WooPP : SwapType.External
        );
    }

    function crossDeposit(
        address receiver,
        SrcInfo calldata srcInfo,
        DstInfo calldata dstInfo,
        SrcExtSwapInfo calldata srcExtSwapInfo,
        DstExtSwapInfo calldata dstExtSwapInfo,
        StrategyAccountInfo calldata dstStrategyAccountInfo
    ) external payable whenNotPaused nonReentrant {
        _validateCrossDepositParams(receiver, srcInfo, dstInfo);
        if (!approvedStrategyVaults[dstInfo.eid][dstStrategyAccountInfo.strategyVault]) revert Errors.StrategyVaultNotApproved();

        uint256 bridgeAmount = _swapOnSrc(receiver, srcInfo, srcExtSwapInfo);

        bytes memory composeMsg = abi.encode(
            receiver,
            dstInfo.bridgeToken,
            dstInfo.toToken,
            dstInfo.minToAmount,
            dstInfo.orderlyBridgeFee,
            dstExtSwapInfo,
            dstStrategyAccountInfo
        );

        bytes32 guid = _bridgeByStargateV2(bridgeAmount, srcInfo, dstInfo, composeMsg);

        emit OrderlyCrossDepositOnSrcChain(
            dstInfo.eid,
            guid,
            msg.sender,
            receiver,
            srcInfo.fromToken,
            srcInfo.fromAmount,
            srcInfo.bridgeToken,
            srcInfo.minBridgeAmount,
            bridgeAmount,
            srcExtSwapInfo.swapRouter == address(0) ? SwapType.WooPP : SwapType.External
        );
    }

    function lzCompose(
        address _from,
        bytes32 _guid,
        bytes calldata _message,
        address,
        bytes calldata
    ) external payable nonReentrant {
        uint32 eidLocal = sgInfo.sgEidLocal();
        if (msg.sender != sgInfo.endpoints(eidLocal)) revert Errors.InvalidCaller();

        uint32 srcEid = OFTComposeMsgCodec.srcEid(_message);
        uint256 bridgeAmount = OFTComposeMsgCodec.amountLD(_message);

        (
            address receiver,
            address bridgeToken,
            address toToken,
            uint256 minToAmount,
            uint128 orderlyBridgeFee,
            DstExtSwapInfo memory dstExtSwapInfo,
            StrategyAccountInfo memory dstStrategyAccountInfo
        ) = abi.decode(
            OFTComposeMsgCodec.composeMsg(_message),
            (address, address, address, uint256, uint128, DstExtSwapInfo, StrategyAccountInfo)
        );

        if (_from != sgInfo.stargates(eidLocal, bridgeToken)) revert Errors.FromNotPair();

        _handleTokenReceived(srcEid, _guid, receiver, bridgeToken, bridgeAmount, toToken, minToAmount, orderlyBridgeFee, dstExtSwapInfo, dstStrategyAccountInfo);
    }

    function _handleTokenReceived(
        uint32 srcEid,
        bytes32 guid,
        address receiver,
        address bridgeToken,
        uint256 bridgeAmount,
        address toToken,
        uint256 minToAmount,
        uint128 orderlyBridgeFee,
        DstExtSwapInfo memory dstExtSwapInfo,
        StrategyAccountInfo memory dstStrategyAccountInfo
    ) internal {
        (
            uint256 depositAmount,
            uint256 swapBridgeAmount,
            bool ableToDeposit
        ) = _swapOnDst(
            receiver,
            bridgeToken,
            bridgeAmount,
            toToken,
            minToAmount,
            dstExtSwapInfo
        );

        // initialize to bridgeToken and bridgeAmount
        address realToToken = bridgeToken;
        uint256 realToAmount = bridgeAmount;

        // extra logic to check it's depositable or not
        if (ableToDeposit) {
            if (!approvedStrategyVaults[sgInfo.sgEidLocal()][dstStrategyAccountInfo.strategyVault]) revert Errors.StrategyVaultNotApproved();
            realToToken = toToken;
            realToAmount = depositAmount;
            (
                uint256 valueToDeposit,
                IOrderlyStrategyVault.DepositParams memory depositParams
            ) = _prepareDepositToStrategyVault(receiver, toToken, depositAmount, orderlyBridgeFee, dstStrategyAccountInfo);
            IOrderlyStrategyVault strategyVault = IOrderlyStrategyVault(dstStrategyAccountInfo.strategyVault);
            _approve(toToken, address(strategyVault), depositAmount);
            try strategyVault.deposit{value: valueToDeposit}(depositParams) {} catch {
                _approve(toToken, address(strategyVault), 0);
                _transfer(toToken, receiver, depositAmount);
                ableToDeposit = false;
            }
        }
        
        emit OrderlyCrossDepositOnDstChain(
            srcEid,
            guid,
            msg.sender,
            receiver,
            bridgeToken,
            bridgeAmount,
            swapBridgeAmount,
            toToken,
            minToAmount,
            depositAmount,
            realToToken,
            realToAmount,
            dstExtSwapInfo.swapRouter == address(0) ? SwapType.WooPP : SwapType.External,
            ableToDeposit
        );
    }

    function _prepareDepositToStrategyVault(
        address receiver,
        address toToken,
        uint256 toAmount,
        uint128 orderlyBridgeFee,
        StrategyAccountInfo memory strategyAccountInfo
    ) internal pure returns (uint256 valueToDeposit, IOrderlyStrategyVault.DepositParams memory depositParams) {
        valueToDeposit = toToken == ETH_PLACEHOLDER ? toAmount + orderlyBridgeFee : orderlyBridgeFee;
        depositParams = IOrderlyStrategyVault.DepositParams(
            strategyAccountInfo.payloadType,
            receiver,
            toToken,
            toAmount,
            strategyAccountInfo.brokerHash
        );
    }

    /* ----- Owner Setter ----- */

    function setApprovedStrategyVault(uint16 _chainId, address _strategyVault, bool _isApproved) external onlyOwner {
        if (_strategyVault == address(0)) revert Errors.InvalidStrategyVault();
        approvedStrategyVaults[_chainId][_strategyVault] = _isApproved;
    }
}
