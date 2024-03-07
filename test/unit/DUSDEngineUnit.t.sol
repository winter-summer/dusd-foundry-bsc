// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "../BaseTest.sol";

contract DUSDEngineUnitTest is BaseTest {
    /* -----------------------------------------------------------
                           生命周期
       ----------------------------------------------------------- */
    function setUp() public override {
        super.setUp();

        // 用部署者私钥重新绑定（确保 fork 状态下也有）
        uint256 pk = 0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80;
        vm.startBroadcast(pk);
        oracle.setFeed(address(wbnb), address(wbnbFeed));
        vm.stopBroadcast();
    }

    /* -----------------------------------------------------------
                           单元测试
       ----------------------------------------------------------- */
    function testDepositMint() external {
        _depositAndMint(10 * 1e18, 1000 * 1e18);
        assertEq(dusd.balanceOf(user), 1000 * 1e18);
        assertGe(_healthFactor(user), HF_MIN);
    }

    function testRedeem() external {
        _depositAndMint(10 * 1e18, 1000 * 1e18);
        uint256 beforeCollat = engine.collateralBalance(user, address(wbnb));

        vm.prank(user);
        engine.redeemCollateral(address(wbnb), 2 * 1e18);

        assertEq(engine.collateralBalance(user, address(wbnb)), beforeCollat - 2 * 1e18);
    }

    function testLiquidation() external {
        _depositAndMint(10 * 1e18, 1000 * 1e18);

        // 1. 价格打到 69 USD（HF < 1.05）
        wbnbFeed.updateAnswer(69 * 1e8);

        // 2. 偿还 500 DUSD（≤ 690 DUSD 上限，不会下溢）
        vm.startPrank(liquidator);
        deal(address(dusd), liquidator, 1000 * 1e18);
        dusd.approve(address(engine), 500 * 1e18);
        engine.liquidate(user, address(wbnb), 500 * 1e18);
        vm.stopPrank();

        // 3. 断言
        assertEq(engine.dscMinted(user), 500 * 1e18); // 剩余 500
        assertGt(engine.collateralBalance(liquidator, address(wbnb)), 0);
    }
    function testEmitCollateralDeposited() external {
        vm.prank(user);
        wbnb.approve(address(engine), 10 * 1e18);

        vm.expectEmit(true, true, true, true);
        emit CollateralDeposited(user, address(wbnb), 10 * 1e18);

        vm.prank(user);
        engine.depositCollateral(address(wbnb), 10 * 1e18);
    }

    /* -----------------------------------------------------------
                           事件定义
       ----------------------------------------------------------- */
    event CollateralDeposited(address indexed user, address indexed token, uint256 amount);
}