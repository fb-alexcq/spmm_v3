// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

interface IORDERBuyback {
    event Buyback(
        uint256 amountInUSDC,
        uint256 amountOutWETH,
        uint256 amountOutORDER,
        address recipient
    );

    event UniversalRouterUpdated(address universalRouter);

    event Permit2Updated(address permit2);

    event FeeUSDCWETHUpdated(uint24 feeUSDCWETH);

    event FeeORDERWETHUpdated(uint24 feeORDERWETH);

    event RecipientUpdated(address recipient);

    event AdminSet(address admin, bool flag);
}
