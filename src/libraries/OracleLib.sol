// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "chainlink-evm/contracts/src/v0.8/shared/interfaces/AggregatorV3Interface.sol";

library OracleLib {
    uint256 private constant CHAINLINK_TIMEOUT = 3 hours;
    uint256 private constant MAX_DEVIATION     = 0.1e18; // 10%

    struct Feed {
        AggregatorV3Interface agg;
        uint8 decimals;
    }

    error StalePrice();
    error NegativePrice();

    function getPrice(Feed memory feed) internal view returns (uint256) {
        (
            uint80 roundId,
            int256 answer,
            ,
            uint256 updatedAt,
            uint80 answeredInRound
        ) = feed.agg.latestRoundData();

        if (answer <= 0) revert NegativePrice();
        if (updatedAt == 0 || block.timestamp - updatedAt > CHAINLINK_TIMEOUT)
            revert StalePrice();
        if (answeredInRound < roundId) revert StalePrice();

        return uint256(answer) * 1e10; // 统一 18 位
    }

    function circuitBreaker(uint256 clPrice, uint256 refPrice)
        internal
        pure
    {
        uint256 diff = clPrice > refPrice ? clPrice - refPrice : refPrice - clPrice;
        if (diff * 1e18 / refPrice > MAX_DEVIATION) revert StalePrice();
    }
}