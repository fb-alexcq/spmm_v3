// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

library Errors {
    error NotAdmin();
    error InsufficientUSDC();
    error InsufficientAmountOut();
    error InvalidReceiver();
    error InvalidSrcFromToken();
    error InvalidDstToToken();
    error InvalidSrcBridgeToken();
    error InvalidWOOFiRouter();
    error InvalidBridgeSlippage();
    error InvalidDepositor();
    error InvalidSrcFromAmount();
    error InvalidBridgeAmount();
    error BridgeTokenNotEnough();
    error InvalidCaller();
    error FromNotPair();
    error InvalidPerpVault();
    error InvalidToken();
    error DepositAmountExceed();
    error DstDepositorNotSet();
    error StrategyVaultNotApproved();
    error InvalidStrategyVault();
}
