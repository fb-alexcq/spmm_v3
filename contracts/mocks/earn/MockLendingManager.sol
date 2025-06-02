// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

contract MockLendingManager {
    address public mockWant;

    uint256 public mockWeeklyRepayment;

    uint256 public mockRepaidAmount;

    constructor(address _mockWant, uint256 _mockWeeklyRepayment, uint256 _mockRepaidAmount) {
        mockWant = _mockWant;
        mockWeeklyRepayment = _mockWeeklyRepayment;
        mockRepaidAmount = _mockRepaidAmount;
    }
    
    function want() external view returns (address) {
        return mockWant;
    }

    function weeklyRepayment() external view returns (uint256) {
        return mockWeeklyRepayment;
    }

    function borrowedInterest() external pure returns (uint256) {
        return 0;
    }

    function perfRate() external pure returns (uint256) {
        return 0;
    }

    function repayWeekly() external returns (uint256) {
        accureInterest();
        return mockRepaidAmount;
    }

    function repayPrincipal(uint256) external returns (uint256) {
        accureInterest();
        return mockRepaidAmount;
    }

    function repay(uint256) external  {
        accureInterest();
    }

    function accureInterest() public {}
}
