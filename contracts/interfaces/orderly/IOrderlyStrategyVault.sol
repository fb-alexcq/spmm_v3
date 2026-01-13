// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

interface IOrderlyStrategyVault {

    /* ----- Enums ----- */
    
    enum PayloadType {
        LP_DEPOSIT,
        LP_WITHDRAW,
        SP_DEPOSIT,
        SP_WITHDRAW,
        ASSETS_DISTRIBUTION,
        UPDATE_USER_CLAIM
    }

    /* ----- Structs ----- */

    struct DepositParams {
        PayloadType payloadType;
        address receiver;
        address token;
        uint256 amount;
        bytes32 brokerHash;
    }

    /* ----- Functions ----- */

    // https://arbiscan.io/address/0x70fe7d65ac7c1a1732f64d2e6fc0e33622d0c991#writeProxyContract
    function deposit(DepositParams memory depositParams) external payable;
}
