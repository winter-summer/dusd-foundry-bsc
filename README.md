What it is
StableBNB is a minimal, over-collateralized, USD-pegged stable-coin system deployed on BNB Chain.
Exogenous collateral: WBNB, BTCB (can be extended by DAO/owner)
200 % over-collateralized (50 % liquidation threshold)
10 % liquidation bonus for keepers
Chainlink price feeds + stale-price guard
Upgradable (UUPS) & pausable for rapid iteration
No governance token, no fees – pure DeFi lego 🧩
Architecture
┌----------------------┐
| DecentralizedStableCoin (ERC-20 "DUSD")
└---------┬------------┘
          │ mint/burn only by
┌---------▼------------┐
| DSCEngineUpgradable (UUPS)
| · depositCollateral()
| · mintDsc()
| · liquidate()
└---------┬------------┘
          │ reads
┌---------▼------------┐
| Chainlink Price Feeds |
└----------------------┘