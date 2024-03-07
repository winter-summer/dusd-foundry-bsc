// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "../BaseTest.sol";

contract DUSDEngineFuzzTest is BaseTest {
    address public constant DEPLOYER = 0xf39Fd6e51aad88F6F4ce6aB8827279cffFb92266;
    uint256 public constant GLOBAL_CEILING = 1_000_000 * 1e18;

    function setUp() public virtual override {
        super.setUp();
        uint256 pk = 0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80;
        vm.startBroadcast(pk);
        oracle.grantRole(oracle.ADMIN_ROLE(), address(this));
        vm.stopBroadcast();
        oracle.setFeed(address(wbnb), address(wbnbFeed));
        vm.prank(address(engine));
        dusd.mint(liquidator, 100_000_000 * 1e18);
    }

    /* -----------------------------------------------------------
                       随机健康因子
       ----------------------------------------------------------- */
    function testFuzzHealthFactor(
        uint96 collateralAmt,
        uint32 priceFeed,
        uint96 mintAmt
    ) external {
        collateralAmt = uint96(bound(collateralAmt, 1e18, 1000 * 1e18));
        priceFeed = uint32(bound(priceFeed, 50 * 1e8, 5000 * 1e8));

        vm.prank(DEPLOYER);
        wbnbFeed.updateAnswer(int256(uint256(priceFeed)));

        uint256 price = uint256(priceFeed) * 1e10;
        uint256 collateralUsd = (uint256(collateralAmt) * price) / 1e18;
        uint256 maxDebt = (collateralUsd * 150) / (100 * 105 / 100);   // HF ≥ 1.05
        if (maxDebt < 100 * 1e18) return;
        mintAmt = uint96(bound(mintAmt, 100 * 1e18, maxDebt));

        wbnb.mint(user, 2000 * 1e18);
        _depositAndMint(collateralAmt, mintAmt);
        assertGe(_healthFactor(user), HF_MIN);
    }

    /* -----------------------------------------------------------
                       随机清算
       ----------------------------------------------------------- */
    function testFuzzLiquidation(
        uint96 collateralAmt,
        uint96 mintAmt,
        uint96 liqAmt
    ) external {
        collateralAmt = uint96(bound(collateralAmt, 1e18, 100 * 1e18));
        mintAmt = uint96(bound(mintAmt, 100 * 1e18, 10_000 * 1e18));
        liqAmt = uint96(bound(liqAmt, 100 * 1e18, mintAmt));

        // 初始价格 300 USD
        vm.prank(DEPLOYER);
        wbnbFeed.updateAnswer(300 * 1e8);

        wbnb.mint(user, 200 * 1e18);
        _depositAndMint(collateralAmt, mintAmt);

        // 打到 < 0.7 * 300 即可保证 HF < 1.05
        vm.prank(DEPLOYER);
        wbnbFeed.updateAnswer(200 * 1e8);   // 200 < 209

        vm.startPrank(liquidator);
        dusd.approve(address(engine), liqAmt);
        engine.liquidate(user, address(wbnb), liqAmt);
        vm.stopPrank();

        assertEq(engine.dscMinted(user), mintAmt - liqAmt);
        assertGt(engine.collateralBalance(liquidator, address(wbnb)), 0);
    }
}