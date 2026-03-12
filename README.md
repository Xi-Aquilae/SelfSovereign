# SelfSovereign

A synthetic asset protocol on the Stacks blockchain that provides decentralized identity (DID) sector exposure. Users deposit STX as collateral to mint `SVGN` — a synthetic token tracking a DID-sector index — and can manage, redeem, or have their positions liquidated based on collateral health.

---

## Features

- **Collateralized vault system** — Open vaults by locking STX to mint synthetic SVGN tokens
- **SIP-010 compatible fungible token** — SVGN is transferable and fully on-chain
- **Collateral ratio enforcement** — Minimum 150% collateralization required to open or maintain a vault
- **Stability fee accrual** — 5% annualized fee accrues per block against outstanding debt
- **Liquidation mechanism** — Undercollateralized vaults (below 120%) can be liquidated by any caller who earns a 10% bonus
- **Oracle price feed** — Authorized oracle updates the DID-sector index price; stale prices (beyond 100 blocks) block sensitive operations
- **Supply cap** — Total SVGN supply is hard-capped at 100,000,000 tokens (6 decimal precision)
- **Emergency pause** — Owner or operators can halt all state-changing operations
- **Protocol fee collection** — Accrued stability fees are held in contract and withdrawable by the owner

---

## Token

| Property | Value |
|---|---|
| Name | SelfSovereign Synth |
| Symbol | SVGN |
| Decimals | 6 |
| Supply Cap | 100,000,000 SVGN |
| Standard | SIP-010 (fungible token) |

---

## Parameters

| Constant | Value | Description |
|---|---|---|
| `MIN-COLLATERAL-RATIO` | 15000 (150%) | Minimum ratio to open or maintain a vault |
| `LIQUIDATION-RATIO` | 12000 (120%) | Ratio below which a vault is liquidatable |
| `LIQUIDATION-BONUS` | 1000 (10%) | Bonus paid to liquidator on seized collateral |
| `STABILITY-FEE-RATE` | 500 (5%) | Annual stability fee in basis points |
| `BLOCKS-PER-YEAR` | 52560 | Approximate Stacks blocks per year (~10 min blocks) |
| `ORACLE-STALENESS-LIMIT` | 100 blocks | Maximum age of a valid price update |

---

## Contract Functions

### Read-Only

#### `get-name`
Returns the token name `"SelfSovereign Synth"`.

#### `get-symbol`
Returns the token ticker `"SVGN"`.

#### `get-decimals`
Returns the token decimal precision (`6`).

#### `get-total-supply`
Returns current circulating supply of SVGN.

#### `get-balance (account principal)`
Returns the SVGN balance of the given principal.

#### `get-price`
Returns the current DID-sector index price in micro-STX per 1 SVGN.

#### `get-price-last-updated`
Returns the block height at which the price was last set.

#### `get-oracle`
Returns the principal authorized to update the price feed.

#### `get-vault (vault-id uint)`
Returns full vault data (owner, collateral, debt, last-fee-block) for the given vault ID, or `none` if not found.

#### `get-vault-collateral-ratio (vault-id uint)`
Returns the current collateral ratio (in basis points) for a vault. Returns `ERR-VAULT-NOT-FOUND` if the vault does not exist.

#### `get-vault-accrued-fee (vault-id uint)`
Returns the pending stability fee (in SVGN units) accrued since the vault's last fee settlement block.

#### `get-owner-vaults (owner principal)`
Returns the list of vault IDs (up to 20) owned by the given principal.

#### `get-total-collateral`
Returns total micro-STX locked across all vaults.

#### `get-protocol-fees`
Returns accumulated protocol fees (in SVGN units) not yet withdrawn.

#### `is-operator (address principal)`
Returns `true` if the given principal has active operator privileges.

#### `is-paused`
Returns `true` if the contract is currently paused.

#### `is-price-fresh`
Returns `true` if the oracle price was updated within the staleness limit.

---

### Oracle

#### `update-price (new-price uint)`
Updates the DID-sector index price. Callable by the oracle address, contract owner, or any authorized operator.

| Parameter | Type | Description |
|---|---|---|
| `new-price` | `uint` | New price in micro-STX per 1 SVGN (must be > 0) |

Errors: `ERR-INVALID-PRICE`, `ERR-NOT-AUTHORIZED`

#### `set-oracle (new-oracle principal)`
Sets the authorized oracle address. Owner only.

| Parameter | Type | Description |
|---|---|---|
| `new-oracle` | `principal` | Principal to designate as the price oracle |

Errors: `ERR-NOT-OWNER`

---

### Admin

#### `set-paused (paused bool)`
Pauses or unpauses all public vault and transfer operations. Callable by owner or operators.

| Parameter | Type | Description |
|---|---|---|
| `paused` | `bool` | `true` to pause, `false` to unpause |

Errors: `ERR-NOT-AUTHORIZED`

#### `set-operator (operator principal) (active bool)`
Grants or revokes operator privileges for a principal. Owner only.

| Parameter | Type | Description |
|---|---|---|
| `operator` | `principal` | Target principal |
| `active` | `bool` | `true` to grant, `false` to revoke |

Errors: `ERR-NOT-OWNER`

#### `withdraw-fees (amount uint)`
Transfers accumulated protocol fees in STX to the contract owner. Owner only.

| Parameter | Type | Description |
|---|---|---|
| `amount` | `uint` | Amount of STX to withdraw (must not exceed `protocol-fees-collected`) |

Errors: `ERR-NOT-OWNER`, `ERR-ZERO-AMOUNT`, `ERR-INSUFFICIENT-BALANCE`

---

### Vault Management

#### `open-vault (collateral-amount uint) (mint-amount uint)`
Opens a new vault. Transfers STX collateral to the contract and mints SVGN to the caller. The resulting collateral ratio must be at or above 150%. Price must be fresh.

| Parameter | Type | Description |
|---|---|---|
| `collateral-amount` | `uint` | micro-STX to lock as collateral |
| `mint-amount` | `uint` | SVGN tokens to mint (6 decimal units) |

Returns the new vault ID on success.

Errors: `ERR-CONTRACT-PAUSED`, `ERR-ZERO-AMOUNT`, `ERR-ORACLE-STALE`, `ERR-EXCEEDS-SUPPLY-CAP`, `ERR-UNDER-COLLATERALIZED`

#### `deposit-collateral (vault-id uint) (amount uint)`
Adds STX collateral to an existing vault. Caller must be the vault owner.

| Parameter | Type | Description |
|---|---|---|
| `vault-id` | `uint` | Target vault ID |
| `amount` | `uint` | micro-STX to deposit |

Errors: `ERR-CONTRACT-PAUSED`, `ERR-ZERO-AMOUNT`, `ERR-VAULT-NOT-FOUND`, `ERR-NOT-AUTHORIZED`

#### `withdraw-collateral (vault-id uint) (amount uint)`
Withdraws STX collateral from a vault. The vault must remain at or above 150% collateral ratio after withdrawal. Price must be fresh.

| Parameter | Type | Description |
|---|---|---|
| `vault-id` | `uint` | Target vault ID |
| `amount` | `uint` | micro-STX to withdraw |

Errors: `ERR-CONTRACT-PAUSED`, `ERR-ZERO-AMOUNT`, `ERR-ORACLE-STALE`, `ERR-VAULT-NOT-FOUND`, `ERR-NOT-AUTHORIZED`, `ERR-INSUFFICIENT-BALANCE`, `ERR-UNDER-COLLATERALIZED`

#### `mint-synth (vault-id uint) (amount uint)`
Mints additional SVGN against an existing vault. Accrued fees since the last settlement are recorded. The vault must remain at or above 150% after minting. Price must be fresh.

| Parameter | Type | Description |
|---|---|---|
| `vault-id` | `uint` | Target vault ID |
| `amount` | `uint` | Additional SVGN to mint |

Errors: `ERR-CONTRACT-PAUSED`, `ERR-ZERO-AMOUNT`, `ERR-ORACLE-STALE`, `ERR-EXCEEDS-SUPPLY-CAP`, `ERR-VAULT-NOT-FOUND`, `ERR-NOT-AUTHORIZED`, `ERR-UNDER-COLLATERALIZED`

#### `burn-synth (vault-id uint) (amount uint)`
Burns SVGN from the caller's balance to reduce vault debt. Accrued fees are recorded.

| Parameter | Type | Description |
|---|---|---|
| `vault-id` | `uint` | Target vault ID |
| `amount` | `uint` | SVGN to burn |

Errors: `ERR-CONTRACT-PAUSED`, `ERR-ZERO-AMOUNT`, `ERR-VAULT-NOT-FOUND`, `ERR-NOT-AUTHORIZED`, `ERR-BURN-EXCEEDS-DEBT`, `ERR-INSUFFICIENT-BALANCE`

#### `close-vault (vault-id uint)`
Burns all outstanding debt and returns the full STX collateral to the vault owner. Vault is deleted on success.

| Parameter | Type | Description |
|---|---|---|
| `vault-id` | `uint` | Vault to close |

Errors: `ERR-CONTRACT-PAUSED`, `ERR-VAULT-NOT-FOUND`, `ERR-NOT-AUTHORIZED`, `ERR-INSUFFICIENT-BALANCE`

---

### Liquidation

#### `liquidate (vault-id uint)`
Liquidates a vault whose collateral ratio has fallen below 120%. The caller burns the vault's full debt and receives the vault's collateral plus a 10% bonus. Any leftover collateral is returned to the vault owner. Price must be fresh.

| Parameter | Type | Description |
|---|---|---|
| `vault-id` | `uint` | Vault to liquidate |

Errors: `ERR-CONTRACT-PAUSED`, `ERR-ORACLE-STALE`, `ERR-VAULT-NOT-FOUND`, `ERR-LIQUIDATION-NOT-VALID`, `ERR-INSUFFICIENT-BALANCE`

---

### Token Transfer

#### `transfer (amount uint) (sender principal) (recipient principal) (memo (optional (buff 34)))`
Transfers SVGN between principals. SIP-010 compatible. `tx-sender` must equal `sender`.

| Parameter | Type | Description |
|---|---|---|
| `amount` | `uint` | SVGN amount to transfer |
| `sender` | `principal` | Sending principal |
| `recipient` | `principal` | Receiving principal |
| `memo` | `(optional (buff 34))` | Optional transfer memo |

Errors: `ERR-CONTRACT-PAUSED`, `ERR-ZERO-AMOUNT`, `ERR-NOT-AUTHORIZED`

---

## Error Reference

| Code | Constant | Description |
|---|---|---|
| u100 | `ERR-NOT-OWNER` | Caller is not the contract owner |
| u101 | `ERR-NOT-AUTHORIZED` | Caller lacks permission |
| u102 | `ERR-ZERO-AMOUNT` | Amount must be greater than zero |
| u103 | `ERR-INSUFFICIENT-BALANCE` | Insufficient funds or collateral |
| u104 | `ERR-VAULT-NOT-FOUND` | No vault exists at the given ID |
| u105 | `ERR-VAULT-EXISTS` | Reserved for duplicate vault detection |
| u106 | `ERR-UNDER-COLLATERALIZED` | Ratio would fall below minimum |
| u107 | `ERR-OVER-COLLATERALIZED` | Reserved |
| u108 | `ERR-LIQUIDATION-NOT-VALID` | Vault is not eligible for liquidation |
| u109 | `ERR-CONTRACT-PAUSED` | Contract is paused |
| u110 | `ERR-INVALID-PRICE` | Price must be greater than zero |
| u111 | `ERR-ORACLE-STALE` | Price feed has not been updated recently enough |
| u112 | `ERR-EXCEEDS-SUPPLY-CAP` | Mint would exceed maximum supply |
| u113 | `ERR-BURN-EXCEEDS-DEBT` | Burn amount exceeds current vault debt |

---

## Installation

### Prerequisites

- [Node.js](https://nodejs.org/) v18 or later
- [Clarinet](https://github.com/hirosystems/clarinet) v2 or later

### Install Clarinet

```bash
brew install clarinet
```

Or via the install script:

```bash
curl -L https://install.deno.land | sh
deno install --allow-read --allow-write --allow-env --allow-net --allow-run --name clarinet https://deno.land/x/clarinet/index.ts
```

Verify installation:

```bash
clarinet --version
```

### Clone and Set Up the Project

```bash
git clone https://github.com/your-org/self-sovereign.git
cd self-sovereign
```

The contract file belongs at:

```
contracts/self-sovereign.clar
```

Your `Clarinet.toml` should declare the contract:

```toml
[contracts.self-sovereign]
path = "contracts/self-sovereign.clar"
```

### Run Tests

```bash
clarinet test
```

### Launch the Console

```bash
clarinet console
```

---

## Deployment

### Testnet

1. Configure your deployer account in `settings/Testnet.toml` with a funded STX address.

2. Deploy using Clarinet:

```bash
clarinet deployments generate --testnet
clarinet deployments apply --testnet
```

3. After deployment, initialize the oracle price by calling `update-price` from the owner account:

```bash
stx call update-price u1000000 --network testnet --contract ST...self-sovereign
```

### Mainnet

1. Ensure your deployer wallet has sufficient STX for the deployment transaction fee.

2. Configure `settings/Mainnet.toml` with the deployer principal.

3. Generate and review the deployment plan:

```bash
clarinet deployments generate --mainnet
```

4. Apply the deployment:

```bash
clarinet deployments apply --mainnet
```

5. Set the production oracle address immediately after deployment:

```bash
stx call set-oracle <oracle-principal> --network mainnet --contract SP...self-sovereign
```

6. Submit the first price update from the oracle address to allow vault operations:

```bash
stx call update-price <initial-price-in-micro-stx> --network mainnet --contract SP...self-sovereign
```

---

## Usage Example

Open a vault with 10 STX collateral and mint 5 SVGN:

```
collateral-amount = 10000000  (10 STX in micro-STX)
mint-amount       = 5000000   (5 SVGN with 6 decimals)
```

At a price of 1 STX per SVGN, this produces a collateral ratio of 200%, safely above the 150% minimum.

```clarity
(contract-call? .self-sovereign open-vault u10000000 u5000000)
```

Deposit more collateral to increase the ratio:

```clarity
(contract-call? .self-sovereign deposit-collateral u1 u2000000)
```

Burn SVGN to reduce debt:

```clarity
(contract-call? .self-sovereign burn-synth u1 u1000000)
```

Close the vault and reclaim all collateral:

```clarity
(contract-call? .self-sovereign close-vault u1)
```

---

## Security Considerations

- The collateral ratio is computed from an on-chain price variable. Accurate and timely oracle updates are critical to protocol solvency.
- The oracle staleness limit of 100 blocks (~16 hours) prevents operations from proceeding on outdated prices, but a compromised oracle can still post incorrect values. Use a trusted, decentralized price feed in production.
- Each owner can hold a maximum of 20 vaults. Plan vault management accordingly.
- The stability fee accumulates as an accounting entry; it does not automatically deduct from the vault's SVGN balance. Fee settlement occurs at the time of the next mint, burn, or close operation.
- The contract owner has the ability to pause all operations and withdraw protocol fees. Deployers should consider a multisig or governance contract as the owner in production.

---

## License

MIT