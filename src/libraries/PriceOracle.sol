// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "@openzeppelin/contracts-upgradeable/access/AccessControlUpgradeable.sol";
import "@openzeppelin/contracts-upgradeable/proxy/utils/UUPSUpgradeable.sol";
import "chainlink-evm/contracts/src/v0.8/shared/interfaces/AggregatorV3Interface.sol";
import "./OracleLib.sol";

contract PriceOracle is AccessControlUpgradeable, UUPSUpgradeable {
    bytes32 public constant ADMIN_ROLE = keccak256("ADMIN_ROLE");

    mapping(address => OracleLib.Feed) public feeds; // token → Feed

    address public wbnbFeed;
    address public btcbFeed;

    /// @custom:oz-upgrades-unsafe-allow constructor
    constructor() { _disableInitializers(); }

    // 合并初始化函数
    function initialize(address admin, address _wbnbFeed, address _btcbFeed) external initializer {
        __AccessControl_init();
        __UUPSUpgradeable_init();
        _grantRole(DEFAULT_ADMIN_ROLE, admin);
        _grantRole(ADMIN_ROLE, admin);

        require(_wbnbFeed != address(0), "Invalid WBNB feed");
        require(_btcbFeed != address(0), "Invalid BTCB feed");

        wbnbFeed = _wbnbFeed;
        btcbFeed = _btcbFeed;

        // 直接在 feeds 映射中设置价格预言机
        feeds[_wbnbFeed] = OracleLib.Feed({
            agg: AggregatorV3Interface(_wbnbFeed),
            decimals: AggregatorV3Interface(_wbnbFeed).decimals()
        });

        feeds[_btcbFeed] = OracleLib.Feed({
            agg: AggregatorV3Interface(_btcbFeed),
            decimals: AggregatorV3Interface(_btcbFeed).decimals()
        });
    }

    // setFeed 需要被声明为 external 或 public
    function setFeed(address token, address chainlinkAgg)
        external
        onlyRole(ADMIN_ROLE)
    {
        feeds[token] = OracleLib.Feed({
            agg: AggregatorV3Interface(chainlinkAgg),
            decimals: AggregatorV3Interface(chainlinkAgg).decimals()
        });
    }

    /// 返回 18 位精度的 USD 价格
    function getPrice(address token)
        external
        view
        returns (uint256)
    {
        return OracleLib.getPrice(feeds[token]);
    }

    function _authorizeUpgrade(address)
        internal
        override
        onlyRole(ADMIN_ROLE)
    {}
}
