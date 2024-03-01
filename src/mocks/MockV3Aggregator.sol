// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "chainlink-evm/contracts/src/v0.8/shared/interfaces/AggregatorV3Interface.sol";

contract MockV3Aggregator is AggregatorV3Interface {
    uint8   public decimals;
    int256  public latestAnswer;
    uint256 public latestTimestamp;
    uint80  public latestRound;
    constructor(uint8 _decimals, int256 _initialAnswer) {
        decimals = _decimals;
        latestAnswer = _initialAnswer;
        latestTimestamp = block.timestamp;
        latestRound = 1;
    }

    function latestRoundData()
        external
        view
        override
        returns (uint80, int256, uint256, uint256, uint80)
    {
        return (uint80(latestRound),
                latestAnswer,
                block.timestamp - 1,
                latestTimestamp,
                uint80(latestRound));
    }

    function getRoundData(uint80)
        external
        pure
        override
        returns (uint80, int256, uint256, uint256, uint80)
    {
        revert("unused");
    }

    function description() external pure override returns (string memory) {
        return "MockV3Aggregator";
    }
    function version() external pure override returns (uint256) {
        return 1;
    }
    function updateAnswer(int256 _answer) external {
        require(_answer > 0, "Mock: non-positive price");
        latestAnswer = _answer;
        latestTimestamp = block.timestamp;
        latestRound++;
    }
    receive() external payable {}
    fallback() external payable {}
}