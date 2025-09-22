# BTCLendingPool

BTCLendingPool is a cross-chain AMM liquidity pool for Bitcoin lending protocols on Stacks. This decentralized lending protocol allows users to deposit BTC, earn yield through lending, and participate in automated market making for cross-chain Bitcoin operations.

## Features

- **Liquidity Pool Management**: Deposit BTC to earn yield and receive pool tokens representing your share
- **Collateralized Lending**: Borrow BTC against collateral with dynamic interest rates
- **Automated Market Making**: Swap functionality using constant product formula (x*y=k)
- **Dynamic Interest Rates**: Interest rates adjust based on pool utilization
- **Liquidation System**: Automatic liquidation of undercollateralized positions
- **Pool Token System**: ERC-20 compatible pool tokens with standard transfer functionality
- **Protocol Fee Collection**: Fee mechanism for sustainable protocol operations
- **Cross-chain Compatibility**: Built for Bitcoin operations on the Stacks blockchain

## Technical Specifications

- **Blockchain**: Stacks
- **Smart Contract Language**: Clarity
- **Clarity Version**: 2
- **Epoch**: 2.5
- **Token Standard**: SIP-010 compliant fungible tokens

### Key Parameters

- **Pool Fee**: 0.3% (30 basis points)
- **Maximum Loan-to-Value (LTV)**: 80%
- **Liquidation Threshold**: 85%
- **Base Interest Rate**: 5%
- **Maximum Additional Rate**: 10% (based on utilization)
- **Minimum Pool Balance**: 0.01 BTC
- **Liquidation Bonus**: 5%

## Installation

### Prerequisites

- [Clarinet](https://github.com/hirosystems/clarinet) - Stacks smart contract development tool
- [Node.js](https://nodejs.org/) (v16 or higher)
- [Stacks CLI](https://docs.stacks.co/docs/cli)

### Setup

1. Clone the repository:
```bash
git clone <repository-url>
cd BTCLendingPool
```

2. Install dependencies:
```bash
cd BTCLendingPool_contract
npm install
```

3. Verify contract syntax:
```bash
clarinet check
```

4. Run tests:
```bash
clarinet test
```

## Usage Examples

### Initialize the Pool

```clarity
;; Only contract owner can initialize
(contract-call? .BTCLendingPool initialize-pool)
```

### Deposit BTC and Receive Pool Tokens

```clarity
;; Deposit 1 BTC (1000000 microBTC) to the pool
(contract-call? .BTCLendingPool deposit u1000000)
```

### Withdraw BTC by Burning Pool Tokens

```clarity
;; Withdraw by burning 500000 pool tokens
(contract-call? .BTCLendingPool withdraw u500000)
```

### Borrow Against Collateral

```clarity
;; Borrow 0.5 BTC with 1 BTC collateral (50% LTV)
(contract-call? .BTCLendingPool borrow u500000 u1000000)
```

### Repay Loan

```clarity
;; Repay loan with ID 1 (amount includes principal + interest)
(contract-call? .BTCLendingPool repay-loan u1 u550000)
```

### Swap BTC for Pool Tokens

```clarity
;; Swap 0.1 BTC for pool tokens with minimum 95000 tokens expected
(contract-call? .BTCLendingPool swap-btc-for-tokens u100000 u95000)
```

### Liquidate Undercollateralized Loan

```clarity
;; Liquidate loan with ID 1
(contract-call? .BTCLendingPool liquidate-loan u1)
```

## Contract Functions Documentation

### Public Functions

#### Pool Management
- `initialize-pool()` - Initialize the lending pool (owner only)
- `deposit(amount)` - Deposit BTC and receive pool tokens
- `withdraw(pool-tokens)` - Burn pool tokens to withdraw BTC
- `withdraw-fees()` - Withdraw protocol fees (owner only)

#### Lending Operations
- `borrow(amount, collateral)` - Borrow BTC against collateral
- `repay-loan(loan-id, amount)` - Repay a loan with interest
- `liquidate-loan(loan-id)` - Liquidate undercollateralized loans

#### AMM Functions
- `swap-btc-for-tokens(btc-amount, min-tokens-out)` - Swap BTC for pool tokens

#### Token Functions (SIP-010 Standard)
- `transfer(amount, from, to, memo)` - Transfer pool tokens
- `get-name()` - Returns "BTC Lending Pool Token"
- `get-symbol()` - Returns "BTCLP"
- `get-decimals()` - Returns 6 decimals
- `get-balance(principal)` - Get token balance
- `get-total-supply()` - Get total token supply

### Read-Only Functions

#### User Information
- `get-user-deposits(user)` - Get user's BTC deposit balance
- `get-user-pool-tokens(user)` - Get user's pool token balance
- `get-user-borrows(user)` - Get user's borrow balance

#### Pool Information
- `get-pool-stats()` - Get comprehensive pool statistics
- `get-utilization-rate()` - Get current pool utilization rate
- `get-exchange-rate()` - Get BTC to pool token exchange rate
- `calculate-interest-rate()` - Get current borrowing interest rate

#### Loan Information
- `get-loan(loan-id)` - Get detailed loan information

## Deployment Guide

### Testnet Deployment

1. Configure testnet settings in `settings/Testnet.toml`
2. Deploy using Clarinet:
```bash
clarinet deploy --testnet
```

### Mainnet Deployment

1. Configure mainnet settings in `settings/Mainnet.toml`
2. Deploy using Clarinet:
```bash
clarinet deploy --mainnet
```

### Post-Deployment Steps

1. Initialize the pool:
```bash
clarinet call initialize-pool
```

2. Verify deployment by checking pool stats:
```bash
clarinet call get-pool-stats
```

## Security Notes

### Key Security Features

- **Owner-only Functions**: Critical functions like initialization and fee withdrawal are restricted to contract owner
- **Input Validation**: All functions validate inputs to prevent invalid operations
- **Collateral Requirements**: Strict LTV ratios prevent undercollateralized lending
- **Liquidation Mechanism**: Automatic liquidation protects lenders from bad debt
- **Slippage Protection**: AMM swaps include minimum output requirements

### Risk Considerations

- **Smart Contract Risk**: Code has not been audited; use at your own risk
- **Liquidation Risk**: Borrowers face liquidation if collateral value drops
- **Interest Rate Risk**: Variable interest rates may increase borrowing costs
- **Liquidity Risk**: Withdrawals may be limited during high utilization periods
- **Price Oracle Risk**: Current implementation uses internal pricing mechanisms

### Recommended Security Practices

1. **Code Audit**: Conduct thorough security audit before mainnet deployment
2. **Gradual Rollout**: Start with limited pool size and gradually increase
3. **Monitoring**: Implement real-time monitoring for liquidation events and pool health
4. **Emergency Procedures**: Establish procedures for handling emergency situations
5. **Insurance**: Consider insurance coverage for smart contract risks

### Error Codes

- `ERR-OWNER-ONLY (100)`: Function restricted to contract owner
- `ERR-NOT-ENOUGH-BALANCE (101)`: Insufficient balance for operation
- `ERR-INVALID-AMOUNT (102)`: Invalid amount specified
- `ERR-POOL-NOT-INITIALIZED (103)`: Pool must be initialized first
- `ERR-INSUFFICIENT-LIQUIDITY (104)`: Not enough liquidity available
- `ERR-LOAN-NOT-FOUND (105)`: Loan ID does not exist
- `ERR-LOAN-NOT-ACTIVE (106)`: Loan is not active
- `ERR-REPAYMENT-FAILED (107)`: Loan repayment failed
- `ERR-COLLATERAL-INSUFFICIENT (108)`: Insufficient collateral provided
- `ERR-SLIPPAGE-TOO-HIGH (109)`: Swap slippage exceeds maximum

## Contributing

1. Fork the repository
2. Create a feature branch
3. Make your changes
4. Add tests for new functionality
5. Ensure all tests pass
6. Submit a pull request

## License

This project is open source. Please review the license terms before use.

## Disclaimer

This software is provided "as is" without warranty of any kind. Use at your own risk. The developers are not responsible for any losses incurred through the use of this software.