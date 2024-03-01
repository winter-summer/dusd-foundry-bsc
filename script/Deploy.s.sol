// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import "forge-std/Script.sol";
import "forge-std/console.sol";
import "@openzeppelin/contracts/proxy/ERC1967/ERC1967Proxy.sol";

import {DUSD} from "../src/tokens/DUSD.sol";
import {PriceOracle} from "../src/libraries/PriceOracle.sol";
import {DUSDEngine} from "../src/engine/DUSDEngine.sol";
import {MockV3Aggregator} from "../src/mocks/MockV3Aggregator.sol";

contract AnvilLocalDeploy is Script {
    // Anvil 默认 WBNB/BTCB 地址（测试网常用）
    address constant WBNB = 0xae13d989daC2f0dEbFf460aC112a837C89BAa7cd;
    address constant BTCB = 0x6ce8DA28e2f864420840Cf74474EFf5Fd80E9097;

    function run() external {
        uint256 deployerPrivateKey = 0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80;
        address deployer = vm.addr(deployerPrivateKey);

        vm.startBroadcast(deployerPrivateKey);

        /* 0. 部署 Mock 喂价（8 位小数） */
        address wbnbFeed = address(new MockV3Aggregator(8, 300 * 1e8));   // 300 USD
        address btcbFeed = address(new MockV3Aggregator(8, 25_000 * 1e8)); // 25 000 USD

        /* 1. 部署 DUSD 实现 + 代理 */
        address dusdImpl = address(new DUSD());
        ERC1967Proxy dusdProxy = new ERC1967Proxy(
            dusdImpl,
            abi.encodeWithSelector(DUSD.initialize.selector, deployer)
        );
        DUSD dusd = DUSD(address(dusdProxy));

        /* 2. 部署 PriceOracle 实现 + 代理 */
        address oracleImpl = address(new PriceOracle());
        ERC1967Proxy oracleProxy = new ERC1967Proxy(
            oracleImpl,
            abi.encodeWithSelector(
                PriceOracle.initialize.selector,
                deployer,
                wbnbFeed,
                btcbFeed
            )
        );
        PriceOracle oracle = PriceOracle(address(oracleProxy));

        /* 3. 部署 DUSDEngine 实现 + 代理 */
        address engineImpl = address(new DUSDEngine());
        ERC1967Proxy engineProxy = new ERC1967Proxy(
            engineImpl,
            abi.encodeWithSelector(
                DUSDEngine.initialize.selector,
                address(dusd),
                address(oracle),
                deployer
            )
        );
        DUSDEngine engine = DUSDEngine(address(engineProxy));

        /* 4. 系统参数配置 */
        engine.setGlobalDebtCeiling(10_000 * 1e18); // 10 k DUSD

        /* 5. 授权铸币 & 注册抵押品 */
        dusd.grantRole(dusd.MINTER_ROLE(), address(engine));

        engine.allowCollateral(WBNB, 1_000_000 * 1e18);
        engine.allowCollateral(BTCB, 1_000_000 * 1e18);

        vm.stopBroadcast();

        /* 6. 输出 JSON 记录 */
        string memory obj = "local";
        vm.serializeAddress(obj, "DUSD", address(dusd));
        vm.serializeAddress(obj, "PriceOracle", address(oracle));
        vm.serializeAddress(obj, "DUSDEngine", address(engine));
        vm.serializeAddress(obj, "WBNB", WBNB);
        vm.serializeAddress(obj, "BTCB", BTCB);
        vm.serializeAddress(obj, "WBNBFeed", wbnbFeed);
        vm.serializeAddress(obj, "BTCBFeed", btcbFeed);
        string memory json = vm.serializeAddress(obj, "Deployer", deployer);

        vm.writeFile("./anvil_deploy.json", json);

        /* 7. 打印 */
        console.log("=== Anvil local deploy done ===");
        console.log("DUSD        :", address(dusd));
        console.log("PriceOracle :", address(oracle));
        console.log("DUSDEngine  :", address(engine));
    }
}