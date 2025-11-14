// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {OwnableUpgradeable} from "@openzeppelin/contracts-upgradeable/access/OwnableUpgradeable.sol";

import {IUniversalRouter} from "@uniswap/universal-router/contracts/interfaces/IUniversalRouter.sol";
import {Commands} from "@uniswap/universal-router/contracts/libraries/Commands.sol";
import {TransferHelper} from "@uniswap/v3-periphery/contracts/libraries/TransferHelper.sol";
import {ActionConstants} from "@uniswap/v4-periphery/src/libraries/ActionConstants.sol";

import {IORDERBuyback} from "../interfaces/orderly/IORDERBuyback.sol";
import {IPermit2} from "../interfaces/IPermit2.sol";

import {Errors} from "../libraries/orderly/Errors.sol";

contract ORDERBuyback is IORDERBuyback, OwnableUpgradeable {
    address public ETH;
    address public WETH;
    address public USDC;
    address public ORDER;

    IUniversalRouter public universalRouter;
    IPermit2 public permit2;

    uint24 public feeUSDCWETH;
    uint24 public feeORDERWETH;

    address public recipient;

    mapping(address => bool) public isAdmin;

    receive() external payable {}

    /// @custom:oz-upgrades-unsafe-allow constructor
    constructor() {
        _disableInitializers();
    }

    function initialize(
        address _owner,
        address _weth,
        address _usdc,
        address _order,
        address _universalRouter,
        address _permit2,
        address _recipient
    ) external initializer {
        __Ownable_init(_owner);

        ETH = address(0);
        WETH = _weth;
        USDC = _usdc;
        ORDER = _order;

        universalRouter = IUniversalRouter(_universalRouter);
        permit2 = IPermit2(_permit2);

        feeUSDCWETH = 100;
        feeORDERWETH = 2500;

        recipient = _recipient;
    }

    modifier onlyAdmin() {
        if (!isAdmin[msg.sender]) revert Errors.NotAdmin();
        _;
    }

    function buyback(
        uint256 amountInUSDC,
        uint256 minAmountOutORDER
    ) external onlyAdmin returns (uint256 amountOutORDER) {
        if (IERC20(USDC).balanceOf(address(this)) < amountInUSDC) revert Errors.InsufficientUSDC();

        TransferHelper.safeApprove(USDC, address(permit2), amountInUSDC);
        permit2.approve(USDC, address(universalRouter), uint160(amountInUSDC), uint48(block.timestamp));
        uint256 amountOutWETH = _executeV3Swap(USDC, WETH, feeUSDCWETH, amountInUSDC, 0);
        TransferHelper.safeApprove(USDC, address(permit2), 0);

        TransferHelper.safeApprove(WETH, address(permit2), amountOutWETH);
        permit2.approve(WETH, address(universalRouter), uint160(amountOutWETH), uint48(block.timestamp));
        amountOutORDER = _executeV3Swap(WETH, ORDER, feeORDERWETH, amountOutWETH, minAmountOutORDER);
        TransferHelper.safeApprove(WETH, address(permit2), 0);

        if (amountOutORDER > 0) TransferHelper.safeTransfer(ORDER, recipient, amountOutORDER);

        emit Buyback(amountInUSDC, amountOutWETH, amountOutORDER, recipient);
    }

    function _executeV3Swap(
        address tokenIn,
        address tokenOut,
        uint24 fee,
        uint256 amountIn,
        uint256 minAmountOut
    ) internal returns (uint256 amountOut) {
        uint256 prevTokenOutBal = _getTokenBalance(tokenOut);

        bytes memory commands = abi.encodePacked(uint8(Commands.V3_SWAP_EXACT_IN));
        bytes[] memory inputs = new bytes[](1);
        address _recipient = ActionConstants.MSG_SENDER;
        bytes memory path = abi.encodePacked(tokenIn, fee, tokenOut);
        bool payerIsUser = true;
        inputs[0] = abi.encode(
            _recipient,
            amountIn,
            minAmountOut,
            path,
            payerIsUser
        );
        universalRouter.execute(commands, inputs, block.timestamp);

        uint256 curTokenOutBal = _getTokenBalance(tokenOut);
        amountOut = curTokenOutBal - prevTokenOutBal;
        if (amountOut < minAmountOut) revert Errors.InsufficientAmountOut();
    }

    function _getTokenBalance(address token) internal view returns (uint256) {
        if (token == ETH) {
            return address(this).balance;
        } else {
            return IERC20(token).balanceOf(address(this));
        }
    }

    function setUniversalRouter(address _universalRouter) external onlyOwner {
        universalRouter = IUniversalRouter(_universalRouter);
        emit UniversalRouterUpdated(_universalRouter);
    }
    
    function setPermit2(address _permit2) external onlyOwner {
        permit2 = IPermit2(_permit2);
        emit Permit2Updated(_permit2);
    }

    function setFeeUSDCWETH(uint24 _feeUSDCWETH) external onlyOwner {
        feeUSDCWETH = _feeUSDCWETH;
        emit FeeUSDCWETHUpdated(_feeUSDCWETH);
    }

    function setFeeORDERWETH(uint24 _feeORDERWETH) external onlyOwner {
        feeORDERWETH = _feeORDERWETH;
        emit FeeORDERWETHUpdated(_feeORDERWETH);
    }

    function setRecipient(address _recipient) external onlyOwner {
        recipient = _recipient;
        emit RecipientUpdated(_recipient);
    }

    function setAdmin(address _admin, bool _flag) external onlyOwner {
        isAdmin[_admin] = _flag;
        emit AdminSet(_admin, _flag);
    }

    function inCaseTokensGotStuck(address[] memory _tokens) external onlyOwner {
        unchecked {
            for (uint256 i = 0; i < _tokens.length; i++) {
                address _token = _tokens[i];
                uint256 bal = _getTokenBalance(_token);
                if (_token == ETH) {
                    TransferHelper.safeTransferETH(owner(), bal);
                } else {
                    TransferHelper.safeTransfer(_token, owner(), bal);
                }
            }
        }
    }
}
