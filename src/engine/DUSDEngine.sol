// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "@openzeppelin/contracts-upgradeable/utils/ReentrancyGuardUpgradeable.sol";
import "@openzeppelin/contracts-upgradeable/utils/PausableUpgradeable.sol";
import "@openzeppelin/contracts-upgradeable/access/AccessControlUpgradeable.sol";
import "@openzeppelin/contracts-upgradeable/proxy/utils/UUPSUpgradeable.sol";
import "@openzeppelin/contracts/token/ERC20/extensions/IERC20Metadata.sol";
import "../tokens/DUSD.sol";
import "../libraries/PriceOracle.sol";
import "./PrecisionMath.sol";

contract DUSDEngine is
    Initializable,
    ReentrancyGuardUpgradeable,
    PausableUpgradeable,
    AccessControlUpgradeable,
    UUPSUpgradeable
{
    using PrecisionMath for uint8;

    /* -------------------------------------------------------
       角色
       ------------------------------------------------------- */
    bytes32 public constant PAUSER_ROLE    = keccak256("PAUSER_ROLE");
    bytes32 public constant UPGRADER_ROLE  = keccak256("UPGRADER_ROLE");
    bytes32 public constant ADMIN_ROLE     = keccak256("ADMIN_ROLE");

    /* -------------------------------------------------------
       常量
       ------------------------------------------------------- */
    uint256 private constant LIQUIDATION_THRESHOLD = 150;      // 150%
    uint256 private constant LIQUIDATION_BONUS     = 10;       // 10%
    uint256 private constant PRECISION             = 1e18;
    uint256 private constant MIN_HEALTH_FACTOR     = 1.05e18;  // 1.05

    /* -------------------------------------------------------
       状态
       ------------------------------------------------------- */
    DUSD public dusd;
    PriceOracle public oracle;

    mapping(address => bool) public allowedCollateral;
    mapping(address => uint256) public debtCeiling;
    uint256 public globalDebtCeiling;
    uint256 public totalDscMinted;

    mapping(address => mapping(address => uint256)) public collateralBalance;
    mapping(address => uint256) public dscMinted;

    // 维护已启用抵押品列表
    address[] public collateralTokens;
    mapping(address => bool) private _existsInArray;

    /* -------------------------------------------------------
       事件
       ------------------------------------------------------- */
    event CollateralDeposited(address indexed user, address indexed token, uint256 amount);
    event CollateralRedeemed(address indexed user, address indexed token, uint256 amount);
    event DscMinted(address indexed user, uint256 amount);
    event DscBurned(address indexed user, uint256 amount);
    event Liquidated(address indexed liquidator, address indexed user, address indexed token,
                     uint256 debt, uint256 collateral);

    /// @custom:oz-upgrades-unsafe-allow constructor
    constructor() { _disableInitializers(); }

    function initialize(address _dusd, address _oracle, address admin)
        external
        initializer
    {
        __ReentrancyGuard_init();
        __Pausable_init();
        __AccessControl_init();
        __UUPSUpgradeable_init();

        dusd   = DUSD(_dusd);
        oracle = PriceOracle(_oracle);

        _grantRole(DEFAULT_ADMIN_ROLE, admin);
        _grantRole(ADMIN_ROLE, admin);
        _setRoleAdmin(UPGRADER_ROLE, ADMIN_ROLE);
        _setRoleAdmin(PAUSER_ROLE, ADMIN_ROLE);
    }

    /* =======================================================
       管理接口
       ======================================================= */
    function allowCollateral(address token, uint256 maxDebt)
        external
        onlyRole(ADMIN_ROLE)
    {
        require(!allowedCollateral[token], "Already allowed");

        allowedCollateral[token] = true;
        debtCeiling[token] = maxDebt;

        if (!_existsInArray[token]) {
            _existsInArray[token] = true;
            collateralTokens.push(token);
        }
    }

    function setGlobalDebtCeiling(uint256 max)
        external
        onlyRole(ADMIN_ROLE)
    {
        globalDebtCeiling = max;
    }

    function pause() external onlyRole(PAUSER_ROLE) {
        _pause();
    }

    function unpause() external onlyRole(PAUSER_ROLE) {
        _unpause();
    }

    /* =======================================================
       用户接口
       ======================================================= */
    function depositCollateral(address token, uint256 amount)
        external
        nonReentrant
        whenNotPaused
    {
        require(allowedCollateral[token], "Unsupported");
        uint8 dec = IERC20Metadata(token).decimals();
        uint256 scaled = PrecisionMath.scaleToWei(amount, uint8(dec));

        collateralBalance[msg.sender][token] += scaled;
        emit CollateralDeposited(msg.sender, token, scaled);

        bool ok = IERC20(token).transferFrom(msg.sender, address(this), amount);
        require(ok, "Transfer fail");
    }

    function mintDsc(uint256 amount)
        external
        nonReentrant
        whenNotPaused
    {
        require(totalDscMinted + amount <= globalDebtCeiling, "Global ceiling");
        dscMinted[msg.sender] += amount;
        totalDscMinted += amount;
        _requireHealthy(msg.sender);
        dusd.mint(msg.sender, amount);
        emit DscMinted(msg.sender, amount);
    }

    function burnDsc(uint256 amount) external {
        _burnDsc(msg.sender, amount);
        emit DscBurned(msg.sender, amount);
    }

    function redeemCollateral(address token, uint256 amount)
        external
        nonReentrant
        whenNotPaused
    {
        uint8 dec = IERC20Metadata(token).decimals();
        uint256 scaled = PrecisionMath.scaleToWei(amount, uint8(dec));
        collateralBalance[msg.sender][token] -= scaled;
        _requireHealthy(msg.sender);
        emit CollateralRedeemed(msg.sender, token, scaled);
        bool ok = IERC20(token).transfer(msg.sender, amount);
        require(ok, "Transfer fail");
    }

    /* =======================================================
       清算
       ======================================================= */
    function liquidate(address user, address token, uint256 debtToCover)
        external
        nonReentrant
        whenNotPaused
    {
        require(allowedCollateral[token], "Unsupported");
        uint256 hf = _healthFactor(user);
        require(hf < MIN_HEALTH_FACTOR, "HF ok");

        uint256 tokenPrice = oracle.getPrice(token);
        // 计算需扣押的抵押品（18 位）
        uint256 collateralToSeize = (debtToCover * PRECISION * LIQUIDATION_THRESHOLD)
                                    / (tokenPrice * (LIQUIDATION_THRESHOLD - LIQUIDATION_BONUS));

        _burnDsc(user, debtToCover);
        collateralBalance[user][token] -= collateralToSeize;
        collateralBalance[msg.sender][token] += collateralToSeize;

        _requireHealthy(msg.sender); // 保护清算人
        emit Liquidated(msg.sender, user, token, debtToCover, collateralToSeize);
    }

    /* =======================================================
       内部
       ======================================================= */
    function _burnDsc(address onBehalf, uint256 amount) private {
        dscMinted[onBehalf] -= amount;
        totalDscMinted -= amount;
        bool ok = dusd.transferFrom(msg.sender, address(this), amount);
        require(ok, "Transfer fail");
        dusd.burn(amount);
    }

    function _usdValue(address token, uint256 scaledAmount)
        private
        view
        returns (uint256)
    {
        uint256 price = oracle.getPrice(token);
        return scaledAmount * price / PRECISION;
    }

    function _totalCollateralUsd(address user)
        private
        view
        returns (uint256 total)
    {
        uint256 len = collateralTokens.length;
        for (uint256 i = 0; i < len; ++i) {
            address token = collateralTokens[i];
            uint256 bal = collateralBalance[user][token];
            if (bal == 0) continue;
            total += _usdValue(token, bal);
        }
    }

    function _healthFactor(address user)
        private
        view
        returns (uint256)
    {
        uint256 collateral = _totalCollateralUsd(user);
        uint256 debt = dscMinted[user];
        if (debt == 0) return type(uint256).max;
        return collateral * LIQUIDATION_THRESHOLD * PRECISION / (debt * 100);
    }

    function _requireHealthy(address user) private view {
        require(_healthFactor(user) >= MIN_HEALTH_FACTOR, "Unhealthy");
    }
    function _getUsdValue(address token, uint256 amount) internal view returns (uint256) {
        uint256 price = oracle.getPrice(token);
        return (amount * price) / PRECISION;
    }

    /* =======================================================
       UUPS
       ======================================================= */
    function _authorizeUpgrade(address)
        internal
        override
        onlyRole(UPGRADER_ROLE)
    {}
    function getAccountCollateralValue(address user) external view returns (uint256) {
        return _totalCollateralUsd(user);
    }
    function getHealthFactor(address user) external view returns (uint256) {
        return _healthFactor(user);
    }
    function getUsdValue(address token, uint256 amount) external view returns (uint256) {
        return _getUsdValue(token, amount);
    }
}