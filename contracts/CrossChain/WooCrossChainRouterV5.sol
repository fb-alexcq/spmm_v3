// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {Pausable} from "@openzeppelin/contracts/utils/Pausable.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";

import {IWETH} from "../interfaces/IWETH.sol";
import {IWooCrossChainRouterV5} from "../interfaces/CrossChain/IWooCrossChainRouterV4.sol";
import {IWooRouterV2} from "../interfaces/IWooRouterV2.sol";
import {ISgInfo} from "../interfaces/CrossChain/ISgInfo.sol";

import {TransferHelper} from "@uniswap/v3-periphery/contracts/libraries/TransferHelper.sol";


/// @title Cross chain router implementation, version 5.
/// @notice V5: Stargate V2 and support both Odos and 1inch
contract WooCrossChainRouterV5 is Ownable, Pausable, ReentrancyGuard {

    /* ----- Constants ----- */

    address public constant ETH_PLACEHOLDER_ADDR = 0xEeeeeEeeeEeEeeEeEeEeeEEEeeeeEeeeeeeeEEeE;

    // TODO

    constructor(
        address _weth,
        address _wooRouter,
        address _sgInfo,
        address _owner
    ) Ownable(_owner) {
    }

    /* ----- Owner & Admin Functions ----- */

    function pause() external onlyOwner {
        _pause();
    }

    function unpause() external onlyOwner {
        _unpause();
    }

    function inCaseTokenGotStuck(address stuckToken) external onlyOwner {
        if (stuckToken == ETH_PLACEHOLDER_ADDR) {
            TransferHelper.safeTransferETH(msg.sender, address(this).balance);
        } else {
            uint256 amount = IERC20(stuckToken).balanceOf(address(this));
            TransferHelper.safeTransfer(stuckToken, msg.sender, amount);
        }
    }
}
