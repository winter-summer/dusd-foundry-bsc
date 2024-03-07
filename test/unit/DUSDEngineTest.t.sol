// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "forge-std/Test.sol";
import {DUSD} from "../../src/tokens/DUSD.sol";
import {PriceOracle} from "../../src/libraries/PriceOracle.sol";
import {DUSDEngine} from "../../src/engine/DUSDEngine.sol";
import {MockV3Aggregator} from "../../src/mocks/MockV3Aggregator.sol";
import {MockERC20} from "../mocks/MockERC20.sol";

contract DUSDEngineTest is Test {
    /* ---------------- 实例 ---------------- */
    DUSD public dusd;
    PriceOracle public oracle;
    DUSDEngine public engine;
    MockERC20 public wbnb;
    MockV3Aggregator public wbnbFeed;

    /* ---------------- 角色 ---------------- */
    address public user = makeAddr("user");
    address public liquidator = makeAddr("liquidator");

    /* ---------------- 常量 ---------------- */
    uint256 internal constant WBNB_AMT = 10 * 1e18;
    uint256 internal constant MINT_AMT = 1000 * 1e18;
    uint256 internal constant HF_MIN   = 1.05e18;

    /* ---------------- 初始化 ---------------- */
    function setUp() external {
        string memory root = vm.projectRoot();
        string memory json = vm.readFile(string.concat(root, "/anvil_deploy.json"));

        dusd     = DUSD(vm.parseJsonAddress(json, ".DUSD"));
        oracle   = PriceOracle(vm.parseJsonAddress(json, ".PriceOracle"));
        engine   = DUSDEngine(vm.parseJsonAddress(json, ".DUSDEngine"));
        wbnbFeed = MockV3Aggregator(payable(vm.parseJsonAddress(json, ".WBNBFeed")));

        wbnb = new MockERC20("MockWBNB", "mWBNB");

        uint256 pk = 0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80;
        vm.startBroadcast(pk);
        engine.allowCollateral(address(wbnb), 10_000_000 * 1e18);
        oracle.grantRole(oracle.ADMIN_ROLE(), address(this));
        vm.stopBroadcast();

        oracle.setFeed(address(wbnb), address(wbnbFeed));

        // 预存 DUSD 给清算人
        vm.prank(address(engine));
        dusd.mint(liquidator, 100_000_000 * 1e18);

        wbnb.mint(user, 100 * 1e18);
        wbnb.mint(liquidator, 100 * 1e18);
    }

    /* =================================================================
                           基础场景
       ================================================================= */
    function testDepositMint() external {
        vm.startPrank(user);
        wbnb.approve(address(engine), WBNB_AMT);
        engine.depositCollateral(address(wbnb), WBNB_AMT);
        engine.mintDsc(MINT_AMT);
        vm.stopPrank();

        assertEq(dusd.balanceOf(user), MINT_AMT);
        assertGe(engine.getHealthFactor(user), HF_MIN);
    }

    function testRedeemCollateral() external {
        _depositAndMint();
        uint256 beforeCollat = engine.collateralBalance(user, address(wbnb));

        vm.prank(user);
        engine.redeemCollateral(address(wbnb), 2 * 1e18);

        assertEq(engine.collateralBalance(user, address(wbnb)), beforeCollat - 2 * 1e18);
    }

    function testLiquidation() external {
        _depositAndMint();                    // 10 WBNB @ 300 USD，借 1000 DUSD
        wbnbFeed.updateAnswer(50 * 1e8);      // 50 USD，HF < 1.05

        vm.startPrank(liquidator);
        dusd.approve(address(engine), 1000 * 1e18);
        engine.liquidate(user, address(wbnb), 1000 * 1e18); // 全额清算，避免下溢
        vm.stopPrank();

        assertEq(engine.dscMinted(user), 0);
        assertGt(engine.collateralBalance(liquidator, address(wbnb)), 0);
    }

    /* =================================================================
                           事件检查
       ================================================================= */
    function testEmitCollateralDeposited() external {
        vm.prank(user);
        wbnb.approve(address(engine), WBNB_AMT);

        // 把 expect 放在 prank 之后，且数值一致
        vm.expectEmit(true, true, true, true);
        emit CollateralDeposited(user, address(wbnb), WBNB_AMT);

        vm.prank(user);
        engine.depositCollateral(address(wbnb), WBNB_AMT);
    }

    /* =================================================================
                           内部 helper
       ================================================================= */
    function _depositAndMint() internal {
        vm.startPrank(user);
        wbnb.approve(address(engine), WBNB_AMT);
        engine.depositCollateral(address(wbnb), WBNB_AMT);
        engine.mintDsc(MINT_AMT);
        vm.stopPrank();
    }

    /* =================================================================
                           事件定义
       ================================================================= */
    event CollateralDeposited(address indexed user, address indexed token, uint256 amount);
}