// SPDX-License-Identifier: MIT
pragma solidity 0.8.19;

import "forge-std/Test.sol";
import "../mocks/MockERC20.sol";
import "../mocks/MockV3Aggregator.sol";
import "../../src/DSCEngineUpgradable.sol";
import "../../src/DecentralizedStableCoin.sol";
import {ERC1967Proxy} from "@openzeppelin/contracts/proxy/ERC1967/ERC1967Proxy.sol";

contract DSCEngineFuzzTest is Test {
    DSCEngineUpgradable engine;
    DecentralizedStableCoin dsc;
    MockERC20 collateral;
    MockV3Aggregator priceFeed;

    address USER = makeAddr("fuzzUser");

    function setUp() external {
        collateral = new MockERC20("COL", "COL", 18, type(uint256).max);
        priceFeed = new MockV3Aggregator(2000e8); // 2000 USD
        dsc = new DecentralizedStableCoin();

        DSCEngineUpgradable impl = new DSCEngineUpgradable();
        bytes memory init = abi.encodeWithSelector(DSCEngineUpgradable.initialize.selector, address(dsc));
        ERC1967Proxy proxy = new ERC1967Proxy(address(impl), init);
        engine = DSCEngineUpgradable(address(proxy));

        dsc.transferOwnership(address(engine));
        engine.addCollateral(address(collateral), address(priceFeed));

        collateral.transfer(USER, type(uint128).max);
    }

    // 随机抵押品数量 + 随机铸币数量，必须满足健康因子 ≥ 1e18
    function testFuzz_DepositAndMint(
        uint96 collateralSeed,
        uint96 mintSeed
    ) public {
        uint256 collateralAmount = collateralSeed + 1e18; // ≥ 1
        uint256 mintAmount = mintSeed + 1; // ≥ 1

        // 预估抵押品 USD 价值
        uint256 collateralUsd = (uint256(collateralAmount) * 2000 * 1e18) / 1e18;

        // 要求： collateralUsd * 50% / mintAmount ≥ 1e18
        uint256 minCollateralUsd = (mintAmount * engine.MIN_HEALTH_FACTOR() * 100) / engine.LIQUIDATION_THRESHOLD();
        if (collateralUsd * engine.LIQUIDATION_THRESHOLD() < mintAmount * engine.LIQUIDATION_PRECISION() * engine.PRECISION()) {
            vm.expectRevert();
        }

        vm.startPrank(USER);
        collateral.approve(address(engine), collateralAmount);
        engine.depositCollateralAndMintDsc(address(collateral), collateralAmount, mintAmount);
        vm.stopPrank();

        // 如果未 revert，则校验
        assertGe(engine.getHealthFactor(USER), engine.MIN_HEALTH_FACTOR());
    }

    // 随机价格暴跌，确保清算边界正确
    function testFuzz_LiquidationBoundary(
        uint128 collateralAmount,
        uint128 mintAmount
    ) public {
        collateralAmount = bound(collateralAmount, 1e18, type(uint64).max);
        mintAmount = bound(mintAmount, 1, type(uint32).max);

        vm.startPrank(USER);
        collateral.approve(address(engine), collateralAmount);
        engine.depositCollateralAndMintDsc(address(collateral), collateralAmount, mintAmount);
        vm.stopPrank();

        // 计算临界价格： collateralUsd * 0.5 == mintAmount * 1e18
        uint256 collateralUsd = (uint256(collateralAmount) * 2000 * 1e18) / 1e18;
        uint256 criticalPrice = (mintAmount * engine.PRECISION() * 100) / (uint256(collateralAmount) * engine.LIQUIDATION_THRESHOLD());

        // 把价格调到临界以下
        priceFeed.setAnswer(int256(criticalPrice - 1));
        assertLt(engine.getHealthFactor(USER), engine.MIN_HEALTH_FACTOR());
    }
}