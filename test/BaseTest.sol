// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "forge-std/Test.sol";
import {DUSD} from "../src/tokens/DUSD.sol";
import {PriceOracle} from "../src/libraries/PriceOracle.sol";
import {DUSDEngine} from "../src/engine/DUSDEngine.sol";
import {MockV3Aggregator} from "../src/mocks/MockV3Aggregator.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {MockERC20} from "./mocks/MockERC20.sol";

abstract contract BaseTest is Test {
    /* ---------------- 实例 ---------------- */
    DUSD public dusd;
    PriceOracle public oracle;
    DUSDEngine public engine;
    MockERC20 public wbnb;          // 测试用 Mock WBNB
    MockV3Aggregator public wbnbFeed;

    /* ---------------- 角色 ---------------- */
    address public user = makeAddr("user");
    address public liquidator = makeAddr("liquidator");

    /* ---------------- 常量 ---------------- */
    uint8 internal constant DEC = 18;
    uint256 internal constant HF_MIN = 1.05e18;

    /* ---------------- 统一 setUp ---------------- */
    function setUp() public virtual {
        // 1. 读 anvil_deploy.json
        string memory root = vm.projectRoot();
        string memory json = vm.readFile(string.concat(root, "/anvil_deploy.json"));

        dusd    = DUSD(vm.parseJsonAddress(json, ".DUSD"));
        oracle  = PriceOracle(vm.parseJsonAddress(json, ".PriceOracle"));
        engine  = DUSDEngine(vm.parseJsonAddress(json, ".DUSDEngine"));
        address payable feedPayable = payable(vm.parseJsonAddress(json, ".WBNBFeed"));
        wbnbFeed = MockV3Aggregator(feedPayable);

        // 2. 部署 MockERC20 作为 WBNB
        wbnb = new MockERC20("MockWBNB", "mWBNB");

        // 3. 注册到 Engine（需要 ADMIN_ROLE，用 anvil 默认私钥）
        uint256 deployerPrivateKey = 0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80;
        vm.startBroadcast(deployerPrivateKey);
        engine.allowCollateral(address(wbnb), 10_000_000 * 1e18);
        vm.stopBroadcast();

        // 4. 给用户 & 清算人发钱
        wbnb.mint(user, 100 * 1e18);
        wbnb.mint(liquidator, 100 * 1e18);
        vm.prank(address(engine));
        dusd.mint(liquidator, 100_000_000 * 1e18);
    }

    /* =================================================================
                           常用 helper
       ================================================================= */
    function _collateralUsd(address who) internal view returns (uint256 total) {
        // 只算单币种（MockWBNB）
        uint256 amt = engine.collateralBalance(who, address(wbnb));
        if (amt == 0) return 0;
        return engine.getUsdValue(address(wbnb), amt);
    }

    function _healthFactor(address who) internal view returns (uint256) {
        return engine.getHealthFactor(who);
    }

    /// 存 10 WBNB + 铸 1000 DUSD（默认数值）
    function _depositAndMint() internal {
        _depositAndMint(10 * 1e18, 1000 * 1e18);
    }

    /// 自定义数值
    function _depositAndMint(uint256 collateralAmt, uint256 mintAmt) internal {
        vm.startPrank(user);
        wbnb.approve(address(engine), collateralAmt);
        engine.depositCollateral(address(wbnb), collateralAmt);
        engine.mintDsc(mintAmt);
        vm.stopPrank();
    }
}