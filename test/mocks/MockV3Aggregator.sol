// SPDX-License-Identifier: MIT
pragma solidity 0.8.19;

import "@chainlink/contracts/src/v0.8/interfaces/AggregatorV3Interface.sol";

contract MockV3Aggregator is AggregatorV3Interface {
    uint8 public constant override decimals = 8;
    int256 public s_answer;
    uint256 public s_updatedAt;

    constructor(int256 _answer) {
        s_answer = _answer;
        s_updatedAt = block.timestamp;
    }

    function setAnswer(int256 _answer) external {
        s_answer = _answer;
        s_updatedAt = block.timestamp;
    }

    function latestRoundData()
        public
        view
        override
        returns (
            uint80,
            int256,
            uint256,
            uint256,
            uint80
        )
    {
        return (0, s_answer, 0, s_updatedAt, 0);
    }

    function description() external pure override returns (string memory) {
        return "MockV3Aggregator";
    }

    function version() external pure override returns (uint256) {
        return 1;
    }

    // 其余接口留空即可
    function getRoundData(uint80)
        external
        pure
        override
        returns (
            uint80,
            int256,
            uint256,
            uint256,
            uint80
        )
    {
        revert("not implemented");
    }
}