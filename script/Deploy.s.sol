// SPDX-License-Identifier: MIT
pragma solidity 0.8.19;

import "forge-std/Script.sol";
import "forge-std/console.sol";
import {DSCEngineUpgradable} from "../src/DSCEngineUpgradable.sol";
import {DecentralizedStableCoin} from "../src/DecentralizedStableCoin.sol";
import {ERC1967Proxy} from "@openzeppelin/contracts/proxy/ERC1967/ERC1967Proxy.sol";

contract DeployScript is Script {
    // BSC Testnet 预设（WBNB、BTCB + Chainlink 喂价）
    address constant WBNB  = 0xae13d989daC2f0dEbFf460aC112a837C89BAa7cd;
    address constant BTCB  = 0x6ce8dA28E2f864420840cF74474eFf5fD80E9097;
    address constant WBNB_USD = 0x2514895c72f50D8bd4B4F9b1110F0D6bD2c97526;
    address constant BTCB_USD = 0x5741306c21795FdCBb9b265Ea0255F499DFe6C8B;

    function run() external {
        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");
        vm.startBroadcast(deployerPrivateKey);
        DecentralizedStableCoin dsc = new DecentralizedStableCoin();
        console.log("DecentralizedStableCoin impl at:", address(dsc));
        DSCEngineUpgradable engineImpl = new DSCEngineUpgradable();
        console.log("DSCEngine impl at:", address(engineImpl));
        bytes memory initData = abi.encodeWithSelector(
            DSCEngineUpgradable.initialize.selector,
            address(dsc)
        );
        ERC1967Proxy proxy = new ERC1967Proxy(
            address(engineImpl),
            initData
        );
        console.log("DSCEngine proxy at:", address(proxy));

        dsc.transferOwnership(address(proxy));
        console.log("DSC owner => proxy");
        DSCEngineUpgradable engine = DSCEngineUpgradable(address(proxy));
        engine.addCollateral(WBNB, WBNB_USD);
        engine.addCollateral(BTCB, BTCB_USD);
        console.log("Collateral tokens added");
        vm.stopBroadcast();
    }
}
