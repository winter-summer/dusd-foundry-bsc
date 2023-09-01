// SPDX-License-Identifier: MIT
pragma solidity 0.8.19;

import "@openzeppelin/contracts-upgradeable/security/ReentrancyGuardUpgradeable.sol";
import "@openzeppelin/contracts-upgradeable/security/PausableUpgradeable.sol";
import "@openzeppelin/contracts-upgradeable/access/OwnableUpgradeable.sol";
import "@openzeppelin/contracts-upgradeable/proxy/utils/UUPSUpgradeable.sol";
import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import "@chainlink/contracts/src/v0.8/interfaces/AggregatorV3Interface.sol";
import "./libraries/OracleLib.sol";
import "./DecentralizedStableCoin.sol";

contract EngineUpgradable is
    ReentrancyGuardUpgradeable,
    PausableUpgradeable,
    OwnableUpgradeable,
    UUPSUpgradeable
{
    /*//////////////////////////////////////////////////////////////
                                 ERRORS
    //////////////////////////////////////////////////////////////*/
    error InvalidLength();
    error ZeroAmount();
    error TokenNotAllowed();
    error TransferFailed();
    error BreaksHealthFactor(uint256 hf);
    event MintFailed();
    error HealthFactorOk();
    error HealthFactorNotImproved();

    /*//////////////////////////////////////////////////////////////
                               LIBRARIES
    //////////////////////////////////////////////////////////////*/
    using OracleLib for AggregatorV3Interface;

    /*//////////////////////////////////////////////////////////////
                             IMMUTABLES / CONST
    //////////////////////////////////////////////////////////////*/
    DecentralizedStableCoin public DSC;

    uint256 public constant LIQUIDATION_THRESHOLD = 50; // 200 % over-collateralized
    uint256 public constant LIQUIDATION_BONUS = 10;
    uint256 public constant LIQUIDATION_PRECISION = 100;
    uint256 public constant MIN_HEALTH_FACTOR = 1e18;
    uint256 public constant PRECISION = 1e18;
    uint256 public constant FEED_PRECISION = 1e8;
    uint256 public constant ADDITIONAL_FEED_PRECISION = 1e10;

    /*//////////////////////////////////////////////////////////////
                               STATE
    //////////////////////////////////////////////////////////////*/
    mapping(address token => address priceFeed) public priceFeeds;
    mapping(address user => mapping(address token => uint256)) public collateralDeposited;
    mapping(address user => uint256) public dscMinted;
    address[] public collateralTokens;

    /*//////////////////////////////////////////////////////////////
                                 EVENTS
    //////////////////////////////////////////////////////////////*/
    event CollateralDeposited(address indexed user, address indexed token, uint256 amount);
    event CollateralRedeemed(
        address indexed from, address indexed to, address token, uint256 amount
    );
    event DscMinted(address indexed user, uint256 amount);
    event DscBurned(address indexed user, uint256 amount);
    event LiquidationOccurred(
        address indexed liquidator,
        address indexed user,
        address indexed collateral,
        uint256 debtCovered,
        uint256 collateralSeized
    );
    event CollateralAdded(address token, address priceFeed);

    /*//////////////////////////////////////////////////////////////
                              INITIALIZER
    //////////////////////////////////////////////////////////////*/
    /// @custom:oz-upgrades-unsafe-allow constructor
    constructor() {
        _disableInitializers();
    }

    function initialize(address dscAddress) public initializer {
        __ReentrancyGuard_init();
        __Pausable_init();
        __Ownable_init();
        __UUPSUpgradeable_init();
        DSC = DecentralizedStableCoin(dscAddress);

        // BSC Testnet defaults
        if (block.chainid == 97) {
            _addCollateral(
                0xae13d989daC2f0dEbFf460aC112a837C89BAa7cd, // WBNB
                0x2514895c72f50D8bd4B4F9b1110F0D6bD2c97526  // WBNB/USD
            );
            _addCollateral(
                0x6ce8dA28E2f864420840cF74474eFf5fD80E9097, // BTCB
                0x5741306c21795FdCBb9b265Ea0255F499DFe6C8B  // BTCB/USD
            );
        }
    }

    /*//////////////////////////////////////////////////////////////
                          OWNER ONLY (CONFIG)
    //////////////////////////////////////////////////////////////*/
    function addCollateral(address token, address priceFeed) external onlyOwner {
        _addCollateral(token, priceFeed);
    }

    function _addCollateral(address token, address priceFeed) private {
        if (priceFeed == address(0)) revert TokenNotAllowed();
        priceFeeds[token] = priceFeed;
        collateralTokens.push(token);
        emit CollateralAdded(token, priceFeed);
    }

    function pause() external onlyOwner {
        _pause();
    }

    function unpause() external onlyOwner {
        _unpause();
    }

    /*//////////////////////////////////////////////////////////////
                           USER INTERACTIONS
    //////////////////////////////////////////////////////////////*/
    function depositCollateralAndMintDsc(
        address token,
        uint256 collateralAmount,
        uint256 dscAmount
    ) external whenNotPaused {
        depositCollateral(token, collateralAmount);
        mintDsc(dscAmount);
    }

    function depositCollateral(address token, uint256 amount)
        public
        nonReentrant
        whenNotPaused
        moreThanZero(amount)
        isAllowedToken(token)
    {
        collateralDeposited[msg.sender][token] += amount;
        emit CollateralDeposited(msg.sender, token, amount);
        bool success = IERC20(token).transferFrom(msg.sender, address(this), amount);
        if (!success) revert TransferFailed();
    }

    function mintDsc(uint256 amount)
        public
        nonReentrant
        whenNotPaused
        moreThanZero(amount)
    {
        dscMinted[msg.sender] += amount;
        _revertIfHealthFactorBroken(msg.sender);
        DSC.mint(msg.sender, amount);
        emit DscMinted(msg.sender, amount);
    }

    function burnDsc(uint256 amount) external moreThanZero(amount) {
        _burnDsc(amount, msg.sender, msg.sender);
        // no need check hf, user improves position
        emit DscBurned(msg.sender, amount);
    }

    function redeemCollateral(address token, uint256 amount)
        external
        nonReentrant
        whenNotPaused
        moreThanZero(amount)
        isAllowedToken(token)
    {
        _redeemCollateral(token, amount, msg.sender, msg.sender);
        _revertIfHealthFactorBroken(msg.sender);
    }

    function redeemCollateralForDsc(
        address token,
        uint256 collateralAmount,
        uint256 dscToBurn
    ) external whenNotPaused {
        burnDsc(dscToBurn);
        redeemCollateral(token, collateralAmount);
    }

    function liquidate(address token, address user, uint256 debtToCover)
        external
        nonReentrant
        whenNotPaused
        moreThanZero(debtToCover)
        isAllowedToken(token)
    {
        uint256 startHF = _healthFactor(user);
        if (startHF >= MIN_HEALTH_FACTOR) revert HealthFactorOk();

        uint256 tokenAmountFromDebt = getTokenAmountFromUsd(token, debtToCover);
        uint256 bonus = (tokenAmountFromDebt * LIQUIDATION_BONUS) / LIQUIDATION_PRECISION;
        uint256 totalCollateralToSeize = tokenAmountFromDebt + bonus;

        _burnDsc(debtToCover, user, msg.sender);
        _redeemCollateral(token, totalCollateralToSeize, user, msg.sender);

        uint256 endHF = _healthFactor(user);
        if (endHF <= startHF) revert HealthFactorNotImproved();
        _revertIfHealthFactorBroken(msg.sender);

        emit LiquidationOccurred(msg.sender, user, token, debtToCover, totalCollateralToSeize);
    }

    /*//////////////////////////////////////////////////////////////
                           INTERNAL LOGIC
    //////////////////////////////////////////////////////////////*/
    function _redeemCollateral(address token, uint256 amount, address from, address to) private {
        collateralDeposited[from][token] -= amount;
        emit CollateralRedeemed(from, to, token, amount);
        bool success = IERC20(token).transfer(to, amount);
        if (!success) revert TransferFailed();
    }

    function _burnDsc(uint256 amount, address onBehalf, address from) private {
        dscMinted[onBehalf] -= amount;
        bool success = DSC.transferFrom(from, address(this), amount);
        if (!success) revert TransferFailed();
        DSC.burn(amount);
    }

    function _getAccountInfo(address user)
        private
        view
        returns (uint256 totalDscMinted, uint256 collateralValueInUsd)
    {
        totalDscMinted = dscMinted[user];
        collateralValueInUsd = getAccountCollateralValue(user);
    }

    function _healthFactor(address user) private view returns (uint256) {
        (uint256 totalDscMinted, uint256 collateralValueInUsd) = _getAccountInfo(user);
        return _calculateHealthFactor(totalDscMinted, collateralValueInUsd);
    }

    function _calculateHealthFactor(uint256 totalDscMinted, uint256 collateralValueInUsd)
        internal
        pure
        returns (uint256)
    {
        if (totalDscMinted == 0) return type(uint256).max;
        uint256 adjusted = (collateralValueInUsd * LIQUIDATION_THRESHOLD) / LIQUIDATION_PRECISION;
        return (adjusted * PRECISION) / totalDscMinted;
    }

    function _revertIfHealthFactorBroken(address user) internal view {
        uint256 hf = _healthFactor(user);
        if (hf < MIN_HEALTH_FACTOR) revert BreaksHealthFactor(hf);
    }

    function getUsdValue(address token, uint256 amount) public view returns (uint256) {
        AggregatorV3Interface priceFeed = AggregatorV3Interface(priceFeeds[token]);
        (, int256 price,,,) = priceFeed.staleCheckLatestRoundData();
        return ((uint256(price) * ADDITIONAL_FEED_PRECISION) * amount) / PRECISION;
    }

    function getTokenAmountFromUsd(address token, uint256 usdAmountInWei)
        public
        view
        returns (uint256)
    {
        AggregatorV3Interface priceFeed = AggregatorV3Interface(priceFeeds[token]);
        (, int256 price,,,) = priceFeed.staleCheckLatestRoundData();
        return ((usdAmountInWei * PRECISION) / (uint256(price) * ADDITIONAL_FEED_PRECISION));
    }

    function getAccountCollateralValue(address user) public view returns (uint256 total) {
        for (uint256 i = 0; i < collateralTokens.length; i++) {
            address token = collateralTokens[i];
            uint256 amount = collateralDeposited[user][token];
            total += getUsdValue(token, amount);
        }
    }

    /*//////////////////////////////////////////////////////////////
                               MODIFIERS
    //////////////////////////////////////////////////////////////*/
    modifier moreThanZero(uint256 amount) {
        if (amount == 0) revert ZeroAmount();
        _;
    }

    modifier isAllowedToken(address token) {
        if (priceFeeds[token] == address(0)) revert TokenNotAllowed();
        _;
    }

    /*//////////////////////////////////////////////////////////////
                              UUPS REQUIRED
    //////////////////////////////////////////////////////////////*/
    function _authorizeUpgrade(address newImplementation) internal override onlyOwner {}
}