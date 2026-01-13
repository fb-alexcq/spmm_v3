// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

interface IOrderlyPerpVault {

    /* ----- Structs ----- */
    
    struct VaultDepositFE {
        bytes32 accountId;
        bytes32 brokerHash;
        bytes32 tokenHash;
        uint128 tokenAmount;
    }

    /* ----- Functions ----- */

    // https://arbiscan.io/address/0x816f722424B49Cf1275cc86DA9840Fbd5a6167e9#writeProxyContract
    function depositTo(address receiver, VaultDepositFE calldata data) external payable;
}
