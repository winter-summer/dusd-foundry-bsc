// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import "forge-std/Script.sol";

contract HelperConfig is Script {
    struct NetworkConfig {
        uint256 timelockDelay;
        address proposer;
        address executor;
        address admin;
        address[] collateralTokens;
        address[] priceFeeds;
        uint256[] debtCeilings; // 与 collateralTokens 顺序对应
    }

    NetworkConfig public activeConfig;

    constructor() {
        activeConfig = getConfig();
    }

    function getConfig() public view returns (NetworkConfig memory) {
        if (block.chainid == 31337) return anvilConfig();
        if (block.chainid == 97) return bscTestConfig();
        if (block.chainid == 5) return goerliConfig();
        revert("Unsupported chain");
    }

    function anvilConfig() internal pure returns (NetworkConfig memory) {
        address[] memory tokens = new address[](2);
        address[] memory feeds = new address[](2);
        uint256[] memory ceilings = new uint256[](2);
        tokens[0] = 0xae13d989daC2f0dEbFf460aC112a837C89BAa7cd; // WBNB
        feeds[0] = 0x2514895c72f50D8bd4B4F9b1110F0D6bD2c97526;
        ceilings[0] = 1_000_000e18;
        tokens[1] = 0x6ce8DA28e2f864420840Cf74474EFf5Fd80E9097; // BTCB
        feeds[1] = 0x5741306C21795fdcBB9B265eA0255F499DFe6c8B;
        ceilings[1] = 1_000_000e18;

        return NetworkConfig({
            timelockDelay: 48 hours,
            proposer: 0x70997970C51812dc3A010C7d01b50e0d17dc79C8, // anvil 地址2
            executor: 0x3C44CdDdB6a900fa2b585dd299e03d12FA4293BC, // anvil 地址3
            admin: 0xf39Fd6e51aad88F6F4ce6aB8827279cffFb92266,   // anvil 地址0
            collateralTokens: tokens,
            priceFeeds: feeds,
            debtCeilings: ceilings
        });
    }

    function bscTestConfig() internal pure returns (NetworkConfig memory) {
        // 同上，换成 BSC testnet 真实地址即可
    }

    function goerliConfig() internal pure returns (NetworkConfig memory) {
        // 同上，换成 Goerli 地址即可
    }
}