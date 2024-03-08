markdown
DUSDEngine Protocol

License: [MIT](https://opensource.org/licenses/MIT)
Solidity Docs: [v0.8.20](https://docs.soliditylang.org/en/v0.8.20/)
Decentralized over-collateralized stablecoin engine
Built with AccessControl + UUPS upgradability, multi-collateral support, off-chain price feeds and guarded liquidations.

🧩 Core Features

Goal Status
------ --------
Remove single-owner risk ✅ AccessControl with role separation
Upgradable & controlled ✅ UUPS + _authorizeUpgrade guard
Oracle Single-source Chainlink with timeout / negative-price / round-rollback checks
Liquidation incentive Fixed 10% bonus + liquidator health-factor ≥ 1.05
Precision handling Auto-convert IERC20Metadata.decimals to internal 18 dp
Debt ceiling Global + per-token ceiling enforced on mint
Collateral Any ERC20-compliant token (ERC777 not yet blocked)

🚀 Quick Start
1. Requirements
Foundry

bash
PRIVATE_KEY=0x...
RPC_URL=https://bsc-dataseed.binance.org
ETHERSCAN_API_KEY=...
2. Install
bash
forge install
3. Test
bash
forge test -vvv
4. Deploy (BSC example)
bash
forge script script/Deploy.s.sol --rpc-url $RPC_URL --private-key $PRIVATE_KEY --verify --etherscan-api-key $ETHERSCAN_API_KEY

🔐 Roles

Role Capability
------ -----------
DEFAULT_ADMIN_ROLE Grant/revoke any role
ADMIN_ROLE Manage collateral, ceilings, feeds
PAUSER_ROLE Pause/un-pause protocol
UPGRADER_ROLE Upgrade contracts via UUPS
MINTER_ROLE Mint new DUSD

📊 Key Parameters

Parameter Value Description
--------- ------- -------------
LIQUIDATION_THRESHOLD 150% Minimum collateral ratio
LIQUIDATION_BONUS 10% Flat liquidation reward
MIN_HEALTH_FACTOR 1.05 Account health guard
PRECISION 1e18 Internal fixed-point decimals

🛠 User Functions

Function Description
-------- -------------
depositCollateral(token, amount) Lock collateral
mintDsc(amount) Borrow DUSD (respects ceilings & health factor)
burnDsc(amount) Repay DUSD debt
redeemCollateral(token, amount) Withdraw collateral (post health check)
liquidate(user, token, debtToCover) Liquidate unhealthy position

📈 View Helpers

Function Returns
-------- ---------
getHealthFactor(user) User's current health factor
getAccountCollateralValue(user) Total collateral USD value
getUsdValue(token, amount) USD value of any token amount

⚠️ Known Limitations
Single Chainlink feed — no TWAP or multi-oracle aggregation yet.
Liquidation bonus is hard-coded 10%, not dynamic.
Collateral whitelisting does not reject ERC777 or fee-on-transfer tokens.
Upgrade path lacks TimelockController — governance upgrade can be executed immediately.

🤝 Contributing

Issues & PRs are welcome!
Please follow the Foundry style guide and include tests.

📄 License

MIT License — see [LICENSE](LICENSE)
