// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

library PrecisionMath {
    function scaleToWei(uint256 amount, uint8 tokenDecimals)
        internal
        pure
        returns (uint256)
    {
        if (tokenDecimals == 18) return amount;
        return amount * 10 ** (18 - tokenDecimals);
    }

    function scaleFromWei(uint256 weiAmount, uint8 tokenDecimals)
        internal
        pure
        returns (uint256)
    {
        if (tokenDecimals == 18) return weiAmount;
        return weiAmount / 10 ** (18 - tokenDecimals);
    }
}