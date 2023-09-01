// SPDX-License-Identifier: MIT
pragma solidity 0.8.19;

import "forge-std/Test.sol";
import "../mocks/MockERC20.sol";
import "../mocks/MockV3Aggregator.sol";
import "../../src/DSCEngineUpgradable.sol";
import "../../src/DecentralizedStableCoin.sol";
import {ERC1967Proxy} from "@openzeppelin/contracts/proxy/ERC1967/ERC1967Proxy.sol";

contract DSCEngineUnitTest is Test {
    DSCEngineUpgradable engine;
    DecentralizedStableCoin dsc;

    MockERC20 weth;
    MockERC20 wbtc;
    MockV3Aggregator ethUsd;
    MockV3Aggregator btcUsd;

    address USER = makeAddr("user");
    uint256 constant START_ERC20 = 1000e18;
    uint256 constant ETH_USD_PRICE = 2000e8; // 2000 USD
    uint256 constant BTC_USD_PRICE = 30000e8;

    function setUp() external {
        // 1. 部署 mock 代币 & 喂价
        weth = new MockERC20("Wrapped ETH", "WETH", 18, START_ERC20);
        wbtc = new MockERC20("Wrapped BTC", "WBTC", 8, START_ERC20);
        ethUsd = new MockV3Aggregator(int256(ETH_USD_PRICE));
        btcUsd = new MockV3Aggregator(int256(BTC_USD_PRICE));

        // 2. 部署稳定币
        dsc = new DecentralizedStableCoin();

        // 3. 部署引擎实现 + 代理
        DSCEngineUpgradable impl = new DSCEngineUpgradable();
        bytes memory init = abi.encodeWithSelector(DSCEngineUpgradable.initialize.selector, address(dsc));
        ERC1967Proxy proxy = new ERC1967Proxy(address(impl), init);
        engine = DSCEngineUpgradable(address(proxy));

        // 4. 把稳定币 owner 设成引擎
        dsc.transferOwnership(address(engine));

        // 5. 引擎添加抵押品
        engine.addCollateral(address(weth), address(ethUsd));
        engine.addCollateral(address(wbtc), address(btcUsd));

        // 6. 给用户转点代币
        weth.transfer(USER, START_ERC20);
        wbtc.transfer(USER, START_ERC20);
    }

    /*//////////////////////////////////////////////////////////////
                              HELPERS
    //////////////////////////////////////////////////////////////*/
    function _collateralAmountForUsd(uint256 usdAmount, uint256 price8, uint8 decimals) internal pure returns (uint256) {
        // usdAmount (1e18) * 10^decimals / (price8 * 1e10)
        return (usdAmount * (10 ** decimals)) / (uint256(price8) * 1e10);
    }

    /*//////////////////////////////////////////////////////////////
                              TESTS
    //////////////////////////////////////////////////////////////*/
    function test_CanDepositCollateralAndMintDsc() public {
        uint256 usdWanted = 1000e18; // 1000 USD
        uint256 collateral = _collateralAmountForUsd(usdWanted * 2, ETH_USD_PRICE, 18); // 200 %

        vm.startPrank(USER);
        weth.approve(address(engine), collateral);
        engine.depositCollateralAndMintDsc(address(weth), collateral, usdWanted);
        vm.stopPrank();

        assertEq(dsc.balanceOf(USER), usdWanted);
        assertEq(engine.getAccountCollateralValue(USER), usdWanted * 2);
        assertEq(engine.getHealthFactor(USER), engine.MIN_HEALTH_FACTOR()); // 刚好 1e18
    }

    function test_CannotMintUnderCollateralized() public {
        uint256 usdWanted = 1000e18;
        uint256 collateral = _collateralAmountForUsd(usdWanted, ETH_USD_PRICE, 18); // 仅 100 %

        vm.startPrank(USER);
        weth.approve(address(engine), collateral);
        vm.expectRevert(abi.encodeWithSelector(DSCEngineUpgradable.BreaksHealthFactor.selector, 0.5e18));
        engine.depositCollateralAndMintDsc(address(weth), collateral, usdWanted);
        vm.stopPrank();
    }

    function test_Liquidation() public {
        // 1. USER 铸造 1000 USD（200 % 抵押）
        uint256 usdMint = 1000e18;
        uint256 collateral = _collateralAmountForUsd(usdMint * 2, ETH_USD_PRICE, 18);
        vm.startPrank(USER);
        weth.approve(address(engine), collateral);
        engine.depositCollateralAndMintDsc(address(weth), collateral, usdMint);
        vm.stopPrank();

        // 2. 把 ETH 价格腰斩 -> 抵押价值 1000 USD，健康因子 < 1
        ethUsd.setAnswer(int256(ETH_USD_PRICE / 2));

        // 3. 清算者帮 USER 还 500 USD 债务
        address LIQUIDATOR = makeAddr("liquidator");
        deal(address(dsc), LIQUIDATOR, 500e18);
        uint256 debtToCover = 500e18;

        vm.startPrank(LIQUIDATOR);
        dsc.approve(address(engine), debtToCover);
        engine.liquidate(address(weth), USER, debtToCover);
        vm.stopPrank();

        // 4. 断言
        assertLt(engine.getHealthFactor(USER), engine.MIN_HEALTH_FACTOR()); // 仍 < 1，但已改善
        assertGt(dsc.balanceOf(LIQUIDATOR), 0); // 拿到折价 ETH
    }
}