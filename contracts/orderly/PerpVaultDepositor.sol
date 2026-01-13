// // SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

// LayerZero Contracts
import {OFTComposeMsgCodec} from "@layerzerolabs/lz-evm-oapp-v2/contracts/oft/libs/OFTComposeMsgCodec.sol";
import {ILayerZeroComposer} from "@layerzerolabs/lz-evm-protocol-v2/contracts/interfaces/ILayerZeroComposer.sol";

// Uniswap Periphery
import {TransferHelper} from "@uniswap/v3-periphery/contracts/libraries/TransferHelper.sol";

// Local Contracts
import {IWETH} from "../interfaces/IWETH.sol";
import {IOrderlyPerpVault} from "../interfaces/orderly/IOrderlyPerpVault.sol";

import {Errors} from "../libraries/orderly/Errors.sol";

import {OrderlyDepositor} from "./OrderlyDepositor.sol";

contract PerpVaultDepositor is OrderlyDepositor, ILayerZeroComposer {
    /* ----- Variables ----- */

    mapping(uint32 => address) public perpVaults; // lz chain id => perp vault address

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
        PerpAccountInfo calldata perpAccountInfo
    ) external payable whenNotPaused nonReentrant {
        if (perpVaults[sgInfo.sgEidLocal()] == address(0)) revert Errors.InvalidPerpVault();

        address toToken = info.bridgeToken;
        uint256 depositAmount = _swapOnSrc(receiver, info, extSwapInfo);

        if (depositAmount > type(uint128).max) revert Errors.DepositAmountExceed();
        (
            uint256 valueToDeposit,
            IOrderlyPerpVault.VaultDepositFE memory vaultDepositFE
        ) = _prepareDepositToPerpVault(toToken, depositAmount, orderlyBridgeFee, perpAccountInfo);
        IOrderlyPerpVault perpVault = IOrderlyPerpVault(perpVaults[sgInfo.sgEidLocal()]);
        _approve(toToken, address(perpVault), depositAmount);
        perpVault.depositTo{value: valueToDeposit}(receiver, vaultDepositFE);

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
        PerpAccountInfo calldata dstPerpAccountInfo
    ) external payable whenNotPaused nonReentrant {
        _validateCrossDepositParams(receiver, srcInfo, dstInfo);
        if (perpVaults[dstInfo.eid] == address(0)) revert Errors.InvalidPerpVault();

        uint256 bridgeAmount = _swapOnSrc(receiver, srcInfo, srcExtSwapInfo);

        bytes memory composeMsg = abi.encode(
            receiver,
            dstInfo.bridgeToken,
            dstInfo.toToken,
            dstInfo.minToAmount,
            dstInfo.orderlyBridgeFee,
            dstExtSwapInfo,
            dstPerpAccountInfo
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
            PerpAccountInfo memory dstPerpAccountInfo
        ) = abi.decode(
            OFTComposeMsgCodec.composeMsg(_message),
            (address, address, address, uint256, uint128, DstExtSwapInfo, PerpAccountInfo)
        );

        if (_from != sgInfo.stargates(eidLocal, bridgeToken)) revert Errors.FromNotPair();

        _handleTokenReceived(srcEid, _guid, receiver, bridgeToken, bridgeAmount, toToken, minToAmount, orderlyBridgeFee, dstExtSwapInfo, dstPerpAccountInfo);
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
        PerpAccountInfo memory dstPerpAccountInfo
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
            realToToken = toToken;
            realToAmount = depositAmount;
            if (depositAmount > type(uint128).max) {
                _transfer(toToken, receiver, depositAmount);
                ableToDeposit = false;
            } else {
                (
                    uint256 valueToDeposit,
                    IOrderlyPerpVault.VaultDepositFE memory vaultDepositFE
                ) = _prepareDepositToPerpVault(toToken, depositAmount, orderlyBridgeFee, dstPerpAccountInfo);
                IOrderlyPerpVault perpVault = IOrderlyPerpVault(perpVaults[sgInfo.sgEidLocal()]);
                _approve(toToken, address(perpVault), depositAmount);
                try perpVault.depositTo{value: valueToDeposit}(receiver, vaultDepositFE) {} catch {
                    _approve(toToken, address(perpVault), 0);
                    _transfer(toToken, receiver, depositAmount);
                    ableToDeposit = false;
                }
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

    function _prepareDepositToPerpVault(
        address toToken,
        uint256 toAmount,
        uint128 orderlyBridgeFee,
        PerpAccountInfo memory perpAccountInfo
    ) internal pure returns (uint256 valueToDeposit, IOrderlyPerpVault.VaultDepositFE memory vaultDepositFE) {
        valueToDeposit = toToken == ETH_PLACEHOLDER ? toAmount + orderlyBridgeFee : orderlyBridgeFee;
        vaultDepositFE = IOrderlyPerpVault.VaultDepositFE(
            perpAccountInfo.accountId,
            perpAccountInfo.brokerHash,
            perpAccountInfo.tokenHash,
            uint128(toAmount)
        );
    }

    /* ----- Owner Setter ----- */

    function setPerpVault(uint16 _chainId, address _perpVault) external onlyOwner {
        if (_perpVault == address(0)) revert Errors.InvalidPerpVault();
        perpVaults[_chainId] = _perpVault;
    }
}
