# BoltSwap

A cross-chain AMM pool connecting Bitcoin Lightning Network liquidity with the Stacks DeFi ecosystem for instant synthetic swaps.

## Overview

BoltSwap is a decentralized Automated Market Maker (AMM) protocol built on Stacks that enables instant synthetic swaps between Bitcoin Lightning Network liquidity and Stacks ecosystem tokens. The protocol uses HTLC-style (Hash Time-Locked Contracts) mechanisms to facilitate trustless cross-chain swaps with Lightning Network integration.

## Features

- **Cross-Chain Swaps**: Bridge Bitcoin Lightning Network liquidity to Stacks DeFi
- **Constant Product AMM**: Implements x*y=k formula for efficient price discovery
- **Synthetic BTC (sBTC)**: Native fungible token representing Lightning Network BTC
- **LP Token System**: bolt-lp tokens for liquidity providers to track their pool share
- **HTLC Lightning Integration**: Secure hash time-locked swaps for Lightning payments
- **Slippage Protection**: Built-in minimum output enforcement for all swaps
- **Fee Structure**: 0.30% swap fee + 0.05% protocol fee
- **Price Impact Calculation**: Real-time impact metrics for swap quotes
- **Emergency Controls**: Admin functions to pause/resume pool operations

## Technical Specifications

| Specification | Value |
|--------------|-------|
| Blockchain | Stacks |
| Language | Clarity 3 |
| Swap Fee | 0.30% (30 basis points) |
| Protocol Fee | 0.05% (5 basis points) |
| Swap Timeout | 144 blocks (~24 hours) |
| AMM Formula | Constant Product (x*y=k) |

### Token Definitions

- **sBTC**: Synthetic BTC fungible token representing Lightning Network liquidity
- **bolt-lp**: Liquidity Provider token representing pool ownership shares

### Error Codes

| Code | Constant | Description |
|------|----------|-------------|
| u100 | err-owner-only | Operation restricted to contract owner |
| u101 | err-not-authorized | Unauthorized operation or pool inactive |
| u102 | err-insufficient-balance | Insufficient user balance |
| u103 | err-insufficient-liquidity | Pool lacks sufficient liquidity |
| u104 | err-slippage-exceeded | Output below minimum acceptable |
| u105 | err-zero-amount | Zero amount not allowed |
| u106 | err-pool-empty | Pool not initialized |
| u107 | err-invalid-oracle | Invalid oracle address |
| u108 | err-swap-expired | Lightning swap has expired |
| u109 | err-invalid-hash | Invalid payment hash or preimage |
| u110 | err-already-claimed | Swap already claimed or refunded |
| u111 | err-not-expired | Swap not yet expired for refund |

## Installation

### Prerequisites

- [Clarinet](https://github.com/hirosystems/clarinet) v2.0+
- [Node.js](https://nodejs.org/) v16+ (for tooling)
- Stacks wallet for deployment

### Setup

1. Clone the repository:
```bash
git clone https://github.com/your-org/BoltSwap.git
cd BoltSwap
```

2. Install Clarinet (if not already installed):
```bash
# macOS
brew install clarinet

# Linux/Windows
# Download from https://github.com/hirosystems/clarinet/releases
```

3. Verify installation:
```bash
cd BoltSwap_contract
clarinet check
```

4. Run tests:
```bash
clarinet test
```

## Usage Examples

### Getting Swap Quotes

Before executing a swap, get a quote to understand the expected output and fees:

```clarity
;; Get quote for swapping 1000 STX to sBTC
(contract-call? .BoltSwap get-stx-to-sbtc-quote u1000000000)
;; Returns: { sbtc-out: uint, fee: uint, price-impact: uint }

;; Get quote for swapping sBTC to STX
(contract-call? .BoltSwap get-sbtc-to-stx-quote u50000000)
;; Returns: { stx-out: uint, fee: uint, price-impact: uint }
```

### Executing Instant Swaps

```clarity
;; Swap STX for sBTC with slippage protection
;; Parameters: (stx-amount uint) (min-sbtc-out uint)
(contract-call? .BoltSwap swap-stx-to-sbtc u1000000000 u45000000)

;; Swap sBTC for STX
;; Parameters: (sbtc-amount uint) (min-stx-out uint)
(contract-call? .BoltSwap swap-sbtc-to-stx u50000000 u900000000)
```

### Adding Liquidity

```clarity
;; Add liquidity with minimum LP token protection
;; Parameters: (stx-amount uint) (min-lp-tokens uint)
(contract-call? .BoltSwap add-liquidity u5000000000 u100000)
;; Returns: { lp-tokens: uint, sbtc-deposited: uint }
```

### Removing Liquidity

```clarity
;; Remove liquidity with minimum output protection
;; Parameters: (lp-amount uint) (min-stx uint) (min-sbtc uint)
(contract-call? .BoltSwap remove-liquidity u100000 u4500000000 u200000000)
;; Returns: { stx-returned: uint, sbtc-returned: uint }
```

### Lightning Network Swaps (HTLC)

```clarity
;; Step 1: Initiate a Lightning swap
;; Parameters: (amount-in uint) (min-amount-out uint) (payment-hash buff) (is-stx-to-sbtc bool)
(contract-call? .BoltSwap initiate-lightning-swap
  u1000000000
  u45000000
  0x1234567890abcdef1234567890abcdef1234567890abcdef1234567890abcdef
  true)
;; Returns: { swap-id: uint, expiry-block: uint }

;; Step 2: Complete swap with preimage (after Lightning payment verified)
;; Parameters: (swap-id uint) (preimage buff)
(contract-call? .BoltSwap complete-lightning-swap
  u0
  0xfedcba0987654321fedcba0987654321fedcba0987654321fedcba0987654321)

;; Alternative: Refund if swap expires
(contract-call? .BoltSwap refund-expired-swap u0)
```

### Checking Pool Status

```clarity
;; Get current pool information
(contract-call? .BoltSwap get-pool-info)
;; Returns: { stx-balance, sbtc-balance, total-lp-supply, is-active }

;; Check your LP position
(contract-call? .BoltSwap get-lp-position tx-sender)

;; Check pending swap status
(contract-call? .BoltSwap get-pending-swap u0)

;; Verify if a Lightning payment hash was processed
(contract-call? .BoltSwap is-payment-verified 0x1234...)
```

## Contract Functions Documentation

### Public Functions

#### Pool Management

| Function | Parameters | Description |
|----------|------------|-------------|
| `initialize-pool` | `(stx-amount uint) (sbtc-amount uint)` | Initialize pool with initial liquidity (owner only) |
| `add-liquidity` | `(stx-amount uint) (min-lp-tokens uint)` | Add liquidity and receive LP tokens |
| `remove-liquidity` | `(lp-amount uint) (min-stx uint) (min-sbtc uint)` | Burn LP tokens and withdraw assets |

#### Instant Swaps

| Function | Parameters | Description |
|----------|------------|-------------|
| `swap-stx-to-sbtc` | `(stx-amount uint) (min-sbtc-out uint)` | Swap STX for synthetic BTC |
| `swap-sbtc-to-stx` | `(sbtc-amount uint) (min-stx-out uint)` | Swap synthetic BTC for STX |

#### Lightning Network Integration

| Function | Parameters | Description |
|----------|------------|-------------|
| `initiate-lightning-swap` | `(amount-in uint) (min-amount-out uint) (payment-hash buff) (is-stx-to-sbtc bool)` | Create HTLC swap with payment hash |
| `complete-lightning-swap` | `(swap-id uint) (preimage buff)` | Complete swap by revealing preimage |
| `refund-expired-swap` | `(swap-id uint)` | Refund tokens after swap expiry |

#### Admin Functions

| Function | Parameters | Description |
|----------|------------|-------------|
| `set-oracle` | `(new-oracle principal)` | Set oracle address for Lightning verification |
| `toggle-pool-active` | - | Enable/disable pool operations |
| `withdraw-protocol-fees` | - | Withdraw accumulated protocol fees |

### Read-Only Functions

| Function | Parameters | Description |
|----------|------------|-------------|
| `get-pool-info` | - | Get current pool reserves and status |
| `get-stx-to-sbtc-quote` | `(stx-amount uint)` | Get swap quote with fees and price impact |
| `get-sbtc-to-stx-quote` | `(sbtc-amount uint)` | Get swap quote with fees and price impact |
| `get-lp-position` | `(user principal)` | Get user's LP token balance |
| `get-pending-swap` | `(swap-id uint)` | Get pending swap details |
| `get-protocol-fees` | - | Get accumulated protocol fee balances |
| `is-payment-verified` | `(payment-hash buff)` | Check if payment hash was verified |

## Deployment Guide

### Local Development (Devnet)

1. Start the local Devnet:
```bash
cd BoltSwap_contract
clarinet devnet start
```

2. Deploy the contract:
```bash
clarinet deployments apply --devnet
```

3. Initialize the pool (in Clarinet console):
```bash
clarinet console
```
```clarity
(contract-call? .BoltSwap initialize-pool u10000000000 u500000000)
```

### Testnet Deployment

1. Configure your deployer wallet in `settings/Testnet.toml`

2. Ensure you have testnet STX for deployment fees

3. Deploy to testnet:
```bash
clarinet deployments generate --testnet
clarinet deployments apply --testnet
```

4. Verify deployment on [Stacks Explorer (Testnet)](https://explorer.stacks.co/?chain=testnet)

### Mainnet Deployment

1. Configure your deployer wallet in `settings/Mainnet.toml`

2. Review all contract code and run full test suite:
```bash
clarinet check
clarinet test
```

3. Generate and review deployment plan:
```bash
clarinet deployments generate --mainnet
```

4. Deploy to mainnet:
```bash
clarinet deployments apply --mainnet
```

5. Initialize the pool with production liquidity

6. Verify on [Stacks Explorer (Mainnet)](https://explorer.stacks.co/)

### Post-Deployment Checklist

- [ ] Verify contract deployment on block explorer
- [ ] Initialize pool with appropriate liquidity ratios
- [ ] Configure oracle address for Lightning integration
- [ ] Test swap functionality with small amounts
- [ ] Monitor pool status and fee accumulation

## Security Notes

### Important Considerations

1. **Owner Privileges**: The contract owner has significant control:
   - Can initialize the pool
   - Can toggle pool active status (pause/unpause)
   - Can set the oracle address
   - Can withdraw protocol fees

2. **Slippage Protection**: Always set appropriate `min_amount_out` values to protect against:
   - Front-running attacks
   - Sudden price movements
   - Large price impact from your own trade

3. **Lightning Swap Timeouts**: HTLC swaps expire after 144 blocks (~24 hours). Ensure:
   - Complete swaps before expiry
   - Refund expired swaps to recover locked tokens

4. **Oracle Trust**: The Lightning payment verification relies on an oracle. Users should:
   - Verify the oracle address is trusted
   - Understand the trust assumptions involved

5. **Price Impact**: Large trades can significantly impact prices due to the constant product formula. Always check:
   - Price impact returned in quotes
   - Consider splitting large trades

### Auditing Recommendations

Before mainnet deployment:
- Conduct thorough smart contract audit
- Perform economic security review
- Test edge cases extensively
- Implement monitoring and alerting

### Known Limitations

- No flash loan protection implemented
- Single oracle point of trust for Lightning verification
- LP token transfers not restricted (consider vesting for initial LPs)
- No time-weighted average price (TWAP) oracle

## Project Structure

```
BoltSwap/
├── README.md
└── BoltSwap_contract/
    ├── Clarinet.toml
    ├── contracts/
    │   └── BoltSwap.clar
    └── settings/
        ├── Devnet.toml
        ├── Testnet.toml
        └── Mainnet.toml
```

## Contributing

1. Fork the repository
2. Create a feature branch
3. Run tests: `clarinet test`
4. Submit a pull request

## License

[MIT License](LICENSE)

## Contact

For questions or support, please open an issue in the repository.
