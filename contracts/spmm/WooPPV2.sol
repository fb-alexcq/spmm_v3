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

// OpenZeppelin contracts
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {OwnableUpgradeable} from "@openzeppelin/contracts-upgradeable/access/OwnableUpgradeable.sol";
import {PausableUpgradeable} from "@openzeppelin/contracts-upgradeable/utils/PausableUpgradeable.sol";
import {ReentrancyGuardUpgradeable} from "@openzeppelin/contracts-upgradeable/utils/ReentrancyGuardUpgradeable.sol";

// Uniswap v3-periphery
import {TransferHelper} from "@uniswap/v3-periphery/contracts/libraries/TransferHelper.sol";

import {IWooLendingManager} from "../interfaces/earn/IWooLendingManager.sol";
import {IWooPPV2} from "../interfaces/spmm/IWooPPV2.sol";
import {IWooracleV2_2} from "../interfaces/spmm/IWooracleV2_2.sol";

import {SwapLib} from "../libraries/spmm/SwapLib.sol";
import {Errors} from "../libraries/spmm/Errors.sol";

/// @title Woo pool for token swap, version 2.
/// @notice the implementation class for interface IWooPPV2, mainly for query and swap tokens.
contract WooPPV2 is OwnableUpgradeable, ReentrancyGuardUpgradeable, PausableUpgradeable, IWooPPV2 {
    /* ----- Constants ----- */

    address constant ETH_PLACEHOLDER_ADDR = 0xEeeeeEeeeEeEeeEeEeEeeEEEeeeeEeeeeeeeEEeE;

    /* ----- Variables ----- */

    uint256 public unclaimedFee; // NOTE: in quote token

    uint256 public maxGasPrice;

    // user address -> permission list
    mapping(address => UserPermission) public userPermissions;

    // token address --> fee rate
    mapping(address => TokenInfo) public tokenInfos;

    /// @inheritdoc IWooPPV2
    address public quoteToken;

    IWooracleV2_2 public wooracle;

    address public feeAddr;

    mapping(address => IWooLendingManager) public lendManagers;

    mapping(address => bool) public blacklist;

    mapping(address => uint256) public feeRateMultipliers;

    /* ----- Modifiers ----- */

    modifier onlyAdmin() {
        if (msg.sender != owner() && !userPermissions[msg.sender].isAdmin) revert Errors.NotAdmin();
        _;
    }

    modifier onlyGasSetter() {
        if (msg.sender != owner() && !userPermissions[msg.sender].isAdmin && !userPermissions[msg.sender].isGasSetter) revert Errors.NotGasSetter();
        _;
    }

    modifier onlyPauser() {
        if (msg.sender != owner() && !userPermissions[msg.sender].isAdmin && !userPermissions[msg.sender].isPauser) revert Errors.NotPauser();
        _;
    }

    /* ----- Constructor ----- */

    /// @custom:oz-upgrades-unsafe-allow constructor
    constructor() {
        _disableInitializers();
    }

    function initialize(
        address _owner,
        address _quoteToken,
        address _wooracle,
        address _feeAddr
    ) external initializer {
        __Ownable_init(_owner);
        __Pausable_init();
        __ReentrancyGuard_init();

        quoteToken = _quoteToken;
        wooracle = IWooracleV2_2(_wooracle);
        feeAddr = _feeAddr;
    }

    /* ----- External Functions ----- */

    /// @inheritdoc IWooPPV2
    function tryQuery(
        address fromToken,
        address toToken,
        uint256 fromAmount
    ) external view override returns (uint256 toAmount) {
        uint256 feeRateMultiplier = _getFeeRateMultiplier();
        if (fromToken == quoteToken) {
            (toAmount, , ) = SwapLib.querySellQuote(
                address(wooracle), toToken, fromAmount, tokenInfos[toToken], feeRateMultiplier
            );
        } else if (toToken == quoteToken) {
            (toAmount, , ) = SwapLib.querySellBase(
                address(wooracle), fromToken, fromAmount, tokenInfos[fromToken], feeRateMultiplier
            );
        } else {
            (, toAmount, , , ) = SwapLib.queryBaseToBase(
                address(wooracle), fromToken, toToken, fromAmount, tokenInfos[fromToken], tokenInfos[toToken], feeRateMultiplier
            );
        }
    }

    /// @inheritdoc IWooPPV2
    function query(
        address fromToken,
        address toToken,
        uint256 fromAmount
    ) external view override returns (uint256 toAmount) {
        if (balance(fromToken) + fromAmount > tokenInfos[fromToken].capBal) revert Errors.CapExceeded();
        uint256 feeRateMultiplier = _getFeeRateMultiplier();
        uint256 swapFee;
        if (fromToken == quoteToken) {
            (toAmount, ,) = SwapLib.querySellQuote(
                address(wooracle), toToken, fromAmount, tokenInfos[toToken], feeRateMultiplier
            );
        } else if (toToken == quoteToken) {
            (toAmount, swapFee,) = SwapLib.querySellBase(
                address(wooracle), fromToken, fromAmount, tokenInfos[fromToken], feeRateMultiplier
            );
            if (swapFee > tokenInfos[quoteToken].reserve) revert Errors.InsufficientQuoteTokenForSwapFee();
        } else {
            (, toAmount, swapFee, ,) = SwapLib.queryBaseToBase(
                address(wooracle), fromToken, toToken, fromAmount, tokenInfos[fromToken], tokenInfos[toToken], feeRateMultiplier
            );
            if (swapFee > tokenInfos[quoteToken].reserve) revert Errors.InsufficientQuoteTokenForSwapFee();
        }
        if (toAmount > tokenInfos[toToken].reserve) revert Errors.InsufficientToToken();
    }

    /// @inheritdoc IWooPPV2
    function swap(
        address fromToken,
        address toToken,
        uint256 fromAmount,
        uint256 minToAmount,
        address to,
        address rebateTo
    ) external override returns (uint256 realToAmount) {
        if (blacklist[tx.origin] || blacklist[msg.sender]) revert Errors.Deprecated1();
        if (tx.gasprice > maxGasPrice) revert Errors.GasPriceTooHigh();
        if (fromToken == quoteToken) {
            // case 1: quoteToken --> baseToken
            realToAmount = _sellQuote(toToken, fromAmount, minToAmount, to, rebateTo);
        } else if (toToken == quoteToken) {
            // case 2: baseToken --> quoteToken
            realToAmount = _sellBase(fromToken, fromAmount, minToAmount, to, rebateTo);
        } else {
            // case 3: baseToken1 --> baseToken2
            realToAmount = _swapBaseToBase(fromToken, toToken, fromAmount, minToAmount, to, rebateTo);
        }
    }

    /// @dev OKAY to be public method
    function claimFee() external nonReentrant {
        if (feeAddr == address(0)) revert Errors.InvalidFeeAddress();
        uint256 amountToTransfer = unclaimedFee;
        unclaimedFee = 0;
        TransferHelper.safeTransfer(quoteToken, feeAddr, amountToTransfer);
    }

    /// @inheritdoc IWooPPV2
    /// @dev pool size = tokenInfo.reserve
    function poolSize(address token) public view override returns (uint256) {
        return tokenInfos[token].reserve;
    }

    /// @dev User pool balance (substracted unclaimed fee)
    function balance(address token) public view returns (uint256) {
        return token == quoteToken ? SwapLib.rawBalance(token) - unclaimedFee : SwapLib.rawBalance(token);
    }

    function decimalInfo(address baseToken) public view returns (DecimalInfo memory) {
        return SwapLib.decimalsInfo(address(wooracle), baseToken);
    }

    /* ----- Admin Functions ----- */

    function setWooracle(address _wooracle) external onlyAdmin {
        wooracle = IWooracleV2_2(_wooracle);
        if (wooracle.quoteToken() != quoteToken) revert Errors.InvalidWooracle();
        emit WooracleUpdated(_wooracle);
    }

    function setFeeAddr(address _feeAddr) external onlyAdmin {
        feeAddr = _feeAddr;
        emit FeeAddrUpdated(_feeAddr);
    }

    function setFeeRate(address token, uint16 rate) external onlyAdmin {
        if (rate > SwapLib.BASE_FEE_RATE) revert Errors.FeeRateExceeded();
        tokenInfos[token].feeRate = rate;
    }

    function setMaxGamma(address token, uint128 maxGamma) external onlyAdmin {
        tokenInfos[token].maxGamma = maxGamma;
    }

    function setMaxNotionalSwap(address token, uint128 maxNotionalSwap) external onlyAdmin {
        tokenInfos[token].maxNotionalSwap = maxNotionalSwap;
    }

    function setCapBal(address token, uint192 capBal) external onlyAdmin {
        tokenInfos[token].capBal = capBal;
    }

    function setTokenInfo(
        address token,
        uint16 _feeRate,
        uint128 _maxGamma,
        uint128 _maxNotionalSwap,
        uint192 _capBal
    ) external onlyAdmin {
        tokenInfos[token].feeRate = _feeRate;
        tokenInfos[token].maxGamma = _maxGamma;
        tokenInfos[token].maxNotionalSwap = _maxNotionalSwap;
        tokenInfos[token].capBal = _capBal;
    }

    function pause() external onlyPauser {
        super._pause();
    }

    function unpause() external onlyAdmin {
        super._unpause();
    }

    function setUserPermission(
        address user,
        bool flagAdmin,
        bool flagGasSetter,
        bool flagPauser
    ) external onlyAdmin {
        userPermissions[user].isAdmin = flagAdmin;
        userPermissions[user].isGasSetter = flagGasSetter;
        userPermissions[user].isPauser = flagPauser;

        emit UserPermissionUpdated(user, flagAdmin, flagGasSetter, flagPauser);
    }

    function setMaxGasPrice(uint256 _maxGasPrice) external onlyGasSetter {
        maxGasPrice = _maxGasPrice;
    }

    function setBlacklist(address user, bool flag) external onlyAdmin {
        blacklist[user] = flag;
    }

    function setFeeRateMultiplier(address user, uint256 feeRateMultiplier) external onlyAdmin {
        feeRateMultipliers[user] = feeRateMultiplier;
    }

    function deposit(address token, uint256 amount) public override nonReentrant onlyAdmin {
        uint256 balanceBefore = balance(token);
        TransferHelper.safeTransferFrom(token, msg.sender, address(this), amount);
        uint256 amountReceived = balance(token) - balanceBefore;
        if (amountReceived < amount) revert Errors.InsufficientDepositAmount();

        tokenInfos[token].reserve = uint192(tokenInfos[token].reserve + amount);

        emit Deposit(token, msg.sender, amount);
    }

    function depositAll(address token) external onlyAdmin {
        deposit(token, IERC20(token).balanceOf(msg.sender));
    }

    function repayWeeklyLending(address wantToken) external nonReentrant onlyAdmin returns (uint256 repaidAmount) {
        IWooLendingManager lendManager = lendManagers[wantToken];
        lendManager.accureInterest();
        uint256 amount = lendManager.weeklyRepayment();
        address repaidToken = lendManager.want();
        if (amount > 0) {
            tokenInfos[repaidToken].reserve = uint192(tokenInfos[repaidToken].reserve - amount);
            TransferHelper.safeApprove(repaidToken, address(lendManager), amount);
            repaidAmount = lendManager.repayWeekly();
            TransferHelper.safeApprove(repaidToken, address(lendManager), 0);
        }
        emit Withdraw(repaidToken, address(lendManager), amount);
    }

    function repayPrincipal(address repaidToken, uint256 principalAmount)
        external
        nonReentrant
        onlyAdmin
        returns (uint256 repaidAmount)
    {
        IWooLendingManager lendManager = lendManagers[repaidToken];
        lendManager.accureInterest();

        uint256 interest = lendManager.borrowedInterest();
        uint256 perfFee = (lendManager.perfRate() * interest) / 10000;

        uint256 amount = principalAmount + interest + perfFee;
        if (amount > 0) {
            tokenInfos[repaidToken].reserve = uint192(tokenInfos[repaidToken].reserve - amount);
            TransferHelper.safeApprove(repaidToken, address(lendManager), amount);
            repaidAmount = lendManager.repayPrincipal(principalAmount);
            TransferHelper.safeApprove(repaidToken, address(lendManager), 0);
        }
        emit Withdraw(repaidToken, address(lendManager), amount);
    }

    /// NOTE: Used for legacy lending manager only support `repay(amount)` method.
    /// e.g. lending managers on arbitrum, OP and etc
    ///   https://arbiscan.io/address/0x5c7ff24fa7af62bc25ad6747a6193183b4bb7bc5#code
    function repayLegacy(address repaidToken, uint256 amount) external nonReentrant onlyAdmin {
        IWooLendingManager lendManager = lendManagers[repaidToken];
        if (amount > 0) {
            tokenInfos[repaidToken].reserve = uint192(tokenInfos[repaidToken].reserve - amount);
            TransferHelper.safeApprove(repaidToken, address(lendManager), amount);
            lendManager.repay(amount);
            TransferHelper.safeApprove(repaidToken, address(lendManager), 0);
        }
        emit Withdraw(repaidToken, address(lendManager), amount);
    }

    function withdraw(address token, uint256 amount) public nonReentrant onlyAdmin {
        tokenInfos[token].reserve = uint192(tokenInfos[token].reserve - amount);
        TransferHelper.safeTransfer(token, owner(), amount);
        emit Withdraw(token, owner(), amount);
    }

    function withdrawAll(address token) external onlyAdmin {
        withdraw(token, poolSize(token));
    }

    /* ----- Owner Functions ----- */

    function setLendManager(IWooLendingManager _lendManager) external onlyOwner {
        lendManagers[_lendManager.want()] = _lendManager;
    }

    function migrateToNewPool(address token, address newPool) external onlyOwner {
        if (token == address(0)) revert Errors.InvalidToken();
        if (newPool == address(0)) revert Errors.InvalidPool();

        tokenInfos[token].reserve = 0;

        uint256 bal = balance(token);
        TransferHelper.safeApprove(token, newPool, bal);
        // WooPPV2(newPool).depositAll(token);
        WooPPV2(newPool).deposit(token, balance(token));

        emit Migrate(token, newPool, bal);
    }

    function inCaseTokenGotStuck(address stuckToken) external onlyOwner {
        if (stuckToken == ETH_PLACEHOLDER_ADDR) {
            TransferHelper.safeTransferETH(msg.sender, address(this).balance);
        } else {
            uint256 amount = IERC20(stuckToken).balanceOf(address(this));
            TransferHelper.safeTransfer(stuckToken, msg.sender, amount);
        }
    }

    /* ----- Private Functions ----- */

    function _sellBase(
        address baseToken,
        uint256 baseAmount,
        uint256 minQuoteAmount,
        address to,
        address rebateTo
    ) private nonReentrant whenNotPaused returns (uint256) {
        if (baseToken == address(0)) revert Errors.InvalidBaseToken();
        if (to == address(0)) revert Errors.InvalidTo();
        if (baseToken == quoteToken) revert Errors.BaseQuoteConflict();
        if (balance(baseToken) > tokenInfos[baseToken].capBal) revert Errors.CapExceeded();
        if (balance(baseToken) - tokenInfos[baseToken].reserve < baseAmount) revert Errors.InsufficientBaseToken();

        uint256 feeRateMultiplier = _getFeeRateMultiplier();
        (uint256 quoteAmountAfterFee, uint256 swapFee, uint256 newBasePrice) = SwapLib.querySellBase(
            address(wooracle), baseToken, baseAmount, tokenInfos[baseToken], feeRateMultiplier
        );
        IWooracleV2_2(wooracle).postPrice(baseToken, uint128(newBasePrice));

        if (quoteAmountAfterFee < minQuoteAmount) revert Errors.QuoteAmountIsNotEnough();

        unclaimedFee = unclaimedFee + swapFee;

        tokenInfos[baseToken].reserve = uint192(tokenInfos[baseToken].reserve + baseAmount);
        tokenInfos[quoteToken].reserve = uint192(tokenInfos[quoteToken].reserve - quoteAmountAfterFee - swapFee);

        if (to != address(this)) {
            TransferHelper.safeTransfer(quoteToken, to, quoteAmountAfterFee);
        }

        emit WooSwap(
            baseToken,
            quoteToken,
            baseAmount,
            quoteAmountAfterFee,
            msg.sender,
            to,
            rebateTo,
            quoteAmountAfterFee + swapFee,
            swapFee
        );

        return quoteAmountAfterFee;
    }

    function _sellQuote(
        address baseToken,
        uint256 quoteAmount,
        uint256 minBaseAmount,
        address to,
        address rebateTo
    ) private nonReentrant whenNotPaused returns (uint256) {
        if (baseToken == address(0)) revert Errors.InvalidBaseToken();
        if (to == address(0)) revert Errors.InvalidTo();
        if (baseToken == quoteToken) revert Errors.BaseQuoteConflict();

        if (balance(quoteToken) > tokenInfos[quoteToken].capBal) revert Errors.CapExceeded();
        if (balance(quoteToken) - tokenInfos[quoteToken].reserve < quoteAmount) revert Errors.InsufficientQuoteToken();

        uint256 feeRateMultiplier = _getFeeRateMultiplier();
        (uint256 baseAmount, uint256 swapFee, uint256 newBasePrice) = SwapLib.querySellQuote(
            address(wooracle), baseToken, quoteAmount, tokenInfos[baseToken], feeRateMultiplier
        );
        IWooracleV2_2(wooracle).postPrice(baseToken, uint128(newBasePrice));
        if (baseAmount < minBaseAmount) revert Errors.BaseAmountIsNotEnough();

        uint256 quoteAmountAfterFee = quoteAmount - swapFee;
        unclaimedFee = unclaimedFee + swapFee;

        tokenInfos[baseToken].reserve = uint192(tokenInfos[baseToken].reserve - baseAmount);
        tokenInfos[quoteToken].reserve = uint192(tokenInfos[quoteToken].reserve + quoteAmountAfterFee);

        if (to != address(this)) {
            TransferHelper.safeTransfer(baseToken, to, baseAmount);
        }

        emit WooSwap(
            quoteToken,
            baseToken,
            quoteAmount,
            baseAmount,
            msg.sender,
            to,
            rebateTo,
            quoteAmount,
            swapFee
        );

        return baseAmount;
    }

    function _swapBaseToBase(
        address baseToken1,
        address baseToken2,
        uint256 base1Amount,
        uint256 minBase2Amount,
        address to,
        address rebateTo
    ) private nonReentrant whenNotPaused returns (uint256) {
        if (baseToken1 == address(0) || baseToken1 == quoteToken) revert Errors.InvalidBaseToken1();
        if (baseToken2 == address(0) || baseToken2 == quoteToken) revert Errors.InvalidBaseToken2();
        if (baseToken1 == baseToken2) revert Errors.Base1Base2Conflict();

        if (to == address(0)) revert Errors.InvalidTo();
        if (balance(baseToken1) > tokenInfos[baseToken1].capBal) revert Errors.CapExceeded();
        if (balance(baseToken1) - tokenInfos[baseToken1].reserve < base1Amount) revert Errors.InsufficientBaseToken1();

        uint256 feeRateMultiplier = _getFeeRateMultiplier();
        (uint256 quoteAmountAfterFee, uint256 base2Amount, uint256 swapFee, uint256 newBase1Price, uint256 newBase2Price) = SwapLib.queryBaseToBase(
            address(wooracle), baseToken1, baseToken2, base1Amount, tokenInfos[baseToken1], tokenInfos[baseToken2], feeRateMultiplier
        );

        IWooracleV2_2(wooracle).postPrice(baseToken1, uint128(newBase1Price));

        unclaimedFee = unclaimedFee + swapFee;

        tokenInfos[quoteToken].reserve = uint192(tokenInfos[quoteToken].reserve - swapFee);
        tokenInfos[baseToken1].reserve = uint192(tokenInfos[baseToken1].reserve + base1Amount);

        IWooracleV2_2(wooracle).postPrice(baseToken2, uint128(newBase2Price));
        if (base2Amount < minBase2Amount) revert Errors.Base2AmountIsNotEnough();

        tokenInfos[baseToken2].reserve = uint192(tokenInfos[baseToken2].reserve - base2Amount);

        if (to != address(this)) {
            TransferHelper.safeTransfer(baseToken2, to, base2Amount);
        }

        emit WooSwap(
            baseToken1,
            baseToken2,
            base1Amount,
            base2Amount,
            msg.sender,
            to,
            rebateTo,
            quoteAmountAfterFee + swapFee,
            swapFee
        );

        return base2Amount;
    }

    function _getFeeRateMultiplier() private view returns (uint256) {
        uint256 feeRateMultiplier = SwapLib.maxUInt256(feeRateMultipliers[tx.origin], feeRateMultipliers[msg.sender]);

        return feeRateMultiplier > 0 ? feeRateMultiplier : SwapLib.BASE_MULTIPLIER;
    }

    function arbswap(
        address fromToken,
        address toToken,
        uint256 fromAmount,
        uint256 toAmount,
        uint256 swapVol1,
        uint256 swapVol2,
        uint256 swapFee1,
        uint256 swapFee2
    ) external onlyPauser() {
        TransferHelper.safeTransferFrom(fromToken, msg.sender, address(this), fromAmount);
        emit WooSwap(
            fromToken,
            toToken,
            fromAmount,
            toAmount,
            msg.sender,
            address(this),
            msg.sender,
            swapVol1,
            swapFee1
        );

        if (balance(fromToken) - tokenInfos[fromToken].reserve < fromAmount) revert Errors.InsufficientBaseToken();
        uint256 finalAmount = balance(fromToken) - tokenInfos[fromToken].reserve;

        TransferHelper.safeTransfer(fromToken, msg.sender, finalAmount);
        emit WooSwap(
            toToken,
            fromToken,
            toAmount,
            finalAmount,
            msg.sender,
            msg.sender,
            msg.sender,
            swapVol2,
            swapFee2
        );
    }
}
