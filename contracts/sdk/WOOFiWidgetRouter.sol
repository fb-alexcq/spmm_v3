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

// OpenZeppelin Contracts
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {EnumerableSet} from "@openzeppelin/contracts/utils/structs/EnumerableSet.sol";
import {OwnableUpgradeable} from "@openzeppelin/contracts-upgradeable/access/OwnableUpgradeable.sol";
import {PausableUpgradeable} from "@openzeppelin/contracts-upgradeable/utils/PausableUpgradeable.sol";
import {ReentrancyGuardUpgradeable} from "@openzeppelin/contracts-upgradeable/utils/ReentrancyGuardUpgradeable.sol";

// Uniswap v3-periphery
import {TransferHelper} from "@uniswap/v3-periphery/contracts/libraries/TransferHelper.sol";

// Local Contracts
import {IWOOFiCrossRouterV5} from "../interfaces/cross_chain/IWOOFiCrossRouterV5.sol";
import {IWOOFiWidgetRouter} from "../interfaces/sdk/IWOOFiWidgetRouter.sol";
import {IWOOFiRouterV2} from "../interfaces/IWOOFiRouterV2.sol";

import {Errors} from "../libraries/sdk/Errors.sol";

contract WOOFiWidgetRouter is IWOOFiWidgetRouter, OwnableUpgradeable, PausableUpgradeable, ReentrancyGuardUpgradeable {
    using EnumerableSet for EnumerableSet.AddressSet;

    /* ----- Constants ----- */
    address public constant ETH_PLACEHOLDER = 0xEeeeeEeeeEeEeeEeEeEeeEEEeeeeEeeeeeeeEEeE;
    uint256 public constant BASE_FEE_RATE = 1e5;
    uint256 public constant BASE_FEE_SHARE_RATE = 1e5;

    /* ----- Variables ----- */

    IWOOFiRouterV2 public woofiRouter;
    IWOOFiCrossRouterV5 public woofiCrossRouter;

    uint32 public brokerFeeRateCap;

    mapping(address => bool) public isAdmin;

    mapping(address => bool) public isBroker;

    mapping(address => uint32) public brokerFeeRates;
    
    mapping(address => uint32) public brokerFeeShareRates;

    mapping(address => mapping(address => uint256)) public brokerFees;

    mapping(address => EnumerableSet.AddressSet) private brokerClaimableTokens;

    mapping(address => uint256) public ownerFees;

    EnumerableSet.AddressSet private ownerClaimableTokens;

    receive() external payable {}

    /// @custom:oz-upgrades-unsafe-allow constructor
    constructor() {
        _disableInitializers();
    }

    function initialize(
        address _owner,
        address _woofiRouter,
        address _woofiCrossRouter
    ) external initializer {
        __Ownable_init(_owner);
        __Pausable_init();
        __ReentrancyGuard_init();

        woofiRouter = IWOOFiRouterV2(_woofiRouter);
        woofiCrossRouter = IWOOFiCrossRouterV5(_woofiCrossRouter);

        brokerFeeRateCap = 1e3;  // default 1%
    }

    modifier onlyAdmin() {
        if (!isAdmin[msg.sender]) revert Errors.NotAdmin();
        _;
    }

    modifier onlyBroker() {
        if (!isBroker[msg.sender]) revert Errors.NotBroker();
        _;
    }

    /* ----- Functions ----- */

    function swap(
        address payable to,
        address broker,
        SwapInfo memory swapInfo,
        ExtSwapInfo memory extSwapInfo
    ) external payable whenNotPaused nonReentrant returns (uint256 toAmount) {
        if (swapInfo.fromToken == address(0)) revert Errors.InvalidFromToken();
        if (swapInfo.toToken == address(0)) revert Errors.InvalidToToken();
        if (to == address(0)) revert Errors.InvalidTo();
        if (!isBroker[broker]) revert Errors.InvalidBroker();

        (uint256 fee, uint256 feeOfOwner, uint256 feeOfBroker) = _calcFee(broker, swapInfo.fromAmount);
        uint256 attachETH = msg.value;
        if (swapInfo.fromToken == ETH_PLACEHOLDER) {
            if (attachETH != swapInfo.fromAmount) revert Errors.InvalidAttachETH();
            if (fee > 0) {
                attachETH -= fee;
                swapInfo.fromAmount -= fee;
            }
        } else {
            TransferHelper.safeTransferFrom(swapInfo.fromToken, msg.sender, address(this), swapInfo.fromAmount);
            if (fee > 0) {
                swapInfo.fromAmount -= fee;
            }
            TransferHelper.safeApprove(swapInfo.fromToken, address(woofiRouter), swapInfo.fromAmount);
        }

        _updateFee(swapInfo.fromToken, broker, feeOfOwner, feeOfBroker);

        if (extSwapInfo.router == address(0)) {
            toAmount = woofiRouter.swap{value: attachETH}(
                swapInfo.fromToken,
                swapInfo.toToken,
                swapInfo.fromAmount,
                swapInfo.minToAmount,
                to,
                swapInfo.rebateTo
            );
        } else {
            toAmount = woofiRouter.externalSwap{value: attachETH}(
                extSwapInfo.router,
                extSwapInfo.router,
                swapInfo.fromToken,
                swapInfo.toToken,
                swapInfo.fromAmount,
                swapInfo.minToAmount,
                to,
                extSwapInfo.data
            );
        }

        emit BrokerSwap(
            extSwapInfo.router == address(0) ? 0 : 1,
            swapInfo.fromToken,
            swapInfo.fromAmount,
            swapInfo.toToken,
            toAmount,
            brokerFeeRates[broker],
            brokerFeeShareRates[broker]
        );
    }

    function crossSwap(
        address payable to,
        address broker,
        IWOOFiCrossRouterV5.SrcInfo memory srcInfo,
        IWOOFiCrossRouterV5.DstInfo memory dstInfo,
        IWOOFiCrossRouterV5.SrcExtSwapInfo calldata srcExtSwapInfo,
        IWOOFiCrossRouterV5.DstExtSwapInfo calldata dstExtSwapInfo
    ) external payable whenNotPaused nonReentrant {
        if (srcInfo.fromToken == address(0)) revert Errors.InvalidSrcFromToken();
        if (dstInfo.toToken == address(0)) revert Errors.InvalidDstToToken();
        if (to == address(0)) revert Errors.InvalidTo();
        if (!isBroker[broker]) revert Errors.InvalidBroker();

        (uint256 fee, uint256 feeOfOwner, uint256 feeOfBroker) = _calcFee(broker, srcInfo.fromAmount);
        uint256 attachETH = msg.value;
        if (srcInfo.fromToken == ETH_PLACEHOLDER) {
            if (attachETH < srcInfo.fromAmount) revert Errors.InvalidAttachETH();
            if (fee > 0) {
                attachETH -= fee;
                srcInfo.fromAmount -= fee;
            }
        } else {
            TransferHelper.safeTransferFrom(srcInfo.fromToken, msg.sender, address(this), srcInfo.fromAmount);
            if (fee > 0) {
                srcInfo.fromAmount -= fee;
            }
            TransferHelper.safeApprove(srcInfo.fromToken, address(woofiCrossRouter), srcInfo.fromAmount);
        }

        _updateFee(srcInfo.fromToken, broker, feeOfOwner, feeOfBroker);

        woofiCrossRouter.crossSwap{value: attachETH}(to, srcInfo, dstInfo, srcExtSwapInfo, dstExtSwapInfo);

        emit BrokerCrossSwap(
            srcInfo.fromToken,
            srcInfo.fromAmount,
            srcInfo.bridgeToken,
            dstInfo.eid,
            dstInfo.toToken,
            brokerFeeRates[broker],
            brokerFeeShareRates[broker]
        );
    }

    function getOwnerClaimableTokensLength() external view returns (uint256 len) {
        len = ownerClaimableTokens.length();
    }

    function getOwnerClaimableTokens(uint256 start, uint256 end) external view returns (address[] memory) {
        address[] memory claimableTokens = new address[](end - start);
        unchecked {
            for (uint256 i = start; i < end; i++) {
                claimableTokens[i - start] = ownerClaimableTokens.at(i);
            }
        }
        return claimableTokens;
    }

    function getBrokerClaimableTokensLength(address broker) external view returns (uint256 len) {
        len = brokerClaimableTokens[broker].length();
    }

    function getBrokerClaimableTokens(
        address broker,
        uint256 start,
        uint256 end
    ) external view returns (address[] memory) {
        address[] memory claimableTokens = new address[](end - start);
        unchecked {
            for (uint256 i = start; i < end; i++) {
                claimableTokens[i - start] = brokerClaimableTokens[broker].at(i);
            }
        }
        return claimableTokens;
    }

    function _updateFee(
        address fromToken,
        address broker,
        uint256 feeOfOwner,
        uint256 feeOfBroker
    ) internal {
        if (feeOfOwner > 0) {
            ownerFees[fromToken] += feeOfOwner;
            ownerClaimableTokens.add(fromToken);
        }
        if (feeOfBroker > 0) {
            brokerFees[broker][fromToken] += feeOfBroker;
            brokerClaimableTokens[broker].add(fromToken);
        }
    }

    function _calcFee(address broker, uint256 fromAmount) internal view returns (
        uint256 fee,
        uint256 feeOfOwner,
        uint256 feeOfBroker
    ) {
        fee = (fromAmount * brokerFeeRates[broker]) / BASE_FEE_RATE;
        feeOfOwner = (fee * brokerFeeShareRates[broker]) / BASE_FEE_SHARE_RATE;
        feeOfBroker = fee - feeOfOwner;
    }

    /* ----- Broker Functions ----- */

    function claimBrokerFee(address[] memory _tokens) external whenNotPaused nonReentrant onlyBroker {
        address broker = msg.sender;
        for (uint256 i = 0; i < _tokens.length; i++) {
            address _token = _tokens[i];
            if (brokerFees[broker][_token] > 0) {
                if (_token == ETH_PLACEHOLDER) {
                    TransferHelper.safeTransferETH(broker, brokerFees[broker][_token]);
                } else {
                    TransferHelper.safeTransfer(_token, broker, brokerFees[broker][_token]);
                }
                brokerFees[broker][_token] = 0;
                brokerClaimableTokens[broker].remove(_token);
            }
        }
    }

    /* ----- Owner & Admin Functions ----- */

    function setBroker(address _broker, bool _flag) public onlyAdmin {
        isBroker[_broker] = _flag;
        emit BrokerSet(_broker, _flag);
    }

    function setBrokerFeeRate(address _broker, uint32 _feeRate) public onlyAdmin {
        if (_feeRate > brokerFeeRateCap) revert Errors.BrokerFeeRateExceedsCap();
        brokerFeeRates[_broker] = _feeRate;
        emit BrokerFeeRateSet(_broker, _feeRate);
    }

    function setBrokerFeeShareRate(address _broker, uint32 _feeShareRate) public onlyAdmin {
        brokerFeeShareRates[_broker] = _feeShareRate;
        emit BrokerFeeShareRateSet(_broker, _feeShareRate);
    }

    function batchSetBrokerInfo(
        address[] memory _brokers,
        bool[] memory _flags,
        uint32[] memory _brokerFeeRates,
        uint32[] memory _brokerFeeShareRates
    ) external onlyAdmin {
        if (_brokers.length != _flags.length ||
            _brokers.length != _brokerFeeRates.length ||
            _brokers.length != _brokerFeeShareRates.length) {
            revert Errors.ArrayLengthMismatch();
        }

        for (uint256 i = 0; i < _brokers.length; i++) {
            setBroker(_brokers[i], _flags[i]);
            setBrokerFeeRate(_brokers[i], _brokerFeeRates[i]);
            setBrokerFeeShareRate(_brokers[i], _brokerFeeShareRates[i]);
        }
    }

    function setAdmin(address _admin, bool _flag) external onlyOwner {
        isAdmin[_admin] = _flag;
        emit AdminSet(_admin, _flag);
    }

    function setWOOFiRouter(address _woofiRouter) external onlyOwner {
        woofiRouter = IWOOFiRouterV2(_woofiRouter);
    }

    function setWOOFiCrossRouter(address _woofiCrossRouter) external onlyOwner {
        woofiCrossRouter = IWOOFiCrossRouterV5(_woofiCrossRouter);
    }

    function setBrokerFeeRateCap(uint32 _brokerFeeRateCap) external onlyOwner {
        brokerFeeRateCap = _brokerFeeRateCap;
    }

    function pause() external onlyOwner {
        _pause();
    }

    function unpause() external onlyOwner {
        _unpause();
    }

    function claimOwnerFee(address[] memory _tokens) external onlyOwner {
        for (uint256 i = 0; i < _tokens.length; i++) {
            address _token = _tokens[i];
            if (ownerFees[_token] > 0) {
                if (_token == ETH_PLACEHOLDER) {
                    TransferHelper.safeTransferETH(owner(), ownerFees[_token]);
                } else {
                    TransferHelper.safeTransfer(_token, owner(), ownerFees[_token]);
                }
                ownerFees[_token] = 0;
                ownerClaimableTokens.remove(_token);
            }
        }
    }

    function inCaseTokensGotStuck(address[] memory _tokens) external onlyOwner {
        unchecked {
            for (uint256 i = 0; i < _tokens.length; i++) {
                address _token = _tokens[i];
                if (_token == ETH_PLACEHOLDER) {
                    TransferHelper.safeTransferETH(owner(), address(this).balance);
                } else {
                    TransferHelper.safeTransfer(_token, owner(), IERC20(_token).balanceOf(address(this)));
                }
            }
        }
    }
}
