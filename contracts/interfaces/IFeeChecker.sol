// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

/// @title Wrapped ETH.
interface IFeeChecker {
    function feeRateMultiplier(address trader) external view returns (uint256);
}
