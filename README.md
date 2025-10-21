# Tintinnabulation

A decentralized peer-to-peer lending marketplace on the Stacks blockchain with dynamic credit scoring, collateralization, and automated liquidation mechanisms.

## Overview

Tintinnabulation enables direct lending between users without intermediaries, featuring an on-chain credit scoring system that tracks borrower reputation and adjusts lending terms accordingly. The platform combines traditional lending principles with DeFi innovations to create a secure, transparent, and efficient lending ecosystem.

## Core Features

### Dynamic Credit Scoring System

The platform maintains on-chain credit scores for all users, ranging from 300.00 to 850.00 (stored as integers with 2 decimal precision: 30000-85000). Credit scores dynamically adjust based on user behavior:

- **Default Score**: New users start at 600.00
- **On-time Repayment**: +20.00 points
- **Late Repayment**: +5.00 points  
- **Default/Liquidation**: -100.00 points

Credit scores influence:
- Loan eligibility (minimum score: 300.00)
- Suggested interest rates
- Marketplace matching criteria
- Overall platform trustworthiness

### Collateralized Lending

All loans require collateral to protect lenders:

- **Minimum Collateral Ratio**: 150% of loan amount
- **Liquidation Threshold**: 120% of loan amount
- **Liquidation Bonus**: 5% reward for liquidators
- Borrowers can add additional collateral at any time
- Collateral automatically returned upon successful repayment

### Loan Lifecycle

**1. Request Loan**
- Borrower specifies amount, interest rate, and duration
- Deposits required collateral (minimum 150% of loan amount)
- Loan enters "requested" status awaiting funding

**2. Fund Loan**
- Lenders browse available loan requests
- Direct funding transfers STX to borrower (minus 1% platform fee)
- Loan status changes to "active"
- Repayment schedule begins

**3. Repayment**
- Full repayment returns all collateral immediately
- Partial payments supported for flexible repayment
- Interest calculated based on original loan duration
- On-time repayment boosts credit score

**4. Liquidation** (if necessary)
- Triggered when collateral ratio falls below 120%
- Triggered when loan becomes overdue
- Liquidator receives 5% bonus from collateral
- Remaining collateral goes to lender
- Borrower's credit score penalized

### Marketplace System

Lenders can create standing offers with specific criteria:

- Maximum loan amount
- Desired interest rate
- Maximum loan duration
- Minimum borrower credit score
- Minimum collateral ratio

Borrowers can accept offers that match their loan requests, enabling automated funding without manual lender intervention.

## Smart Contract Functions

### Public Functions - Lending Operations

#### `request-loan`
```clarity
(request-loan (amount uint) (collateral uint) (interest-rate uint) (duration uint))
```
Creates a new loan request. Returns loan ID.

**Parameters:**
- `amount`: Loan amount in micro-STX (minimum: 1,000,000 = 1 STX)
- `collateral`: Collateral amount in micro-STX
- `interest-rate`: Annual interest rate in basis points (e.g., 1500 = 15%)
- `duration`: Loan duration in blocks (maximum: 52,560 blocks ≈ 1 year)

**Requirements:**
- Collateral ratio ≥ 150%
- Interest rate ≤ 50% (5000 basis points)
- Credit score ≥ 300.00
- Contract not paused

#### `fund-loan`
```clarity
(fund-loan (loan-id uint))
```
Funds an existing loan request. Platform fee (1%) automatically deducted.

**Requirements:**
- Loan must be in "requested" status
- Caller cannot be the borrower
- Sufficient STX balance

#### `repay-loan`
```clarity
(repay-loan (loan-id uint))
```
Repays loan in full, returns collateral, and updates credit score.

**Requirements:**
- Caller must be the borrower
- Loan must be in "active" status
- Sufficient STX for total repayment (principal + interest)

#### `make-partial-payment`
```clarity
(make-partial-payment (loan-id uint) (amount uint))
```
Makes a partial payment toward outstanding loan balance. Automatically completes loan if payment covers remaining balance.

**Requirements:**
- Caller must be the borrower
- Amount must not exceed remaining balance
- Loan must be in "active" status

#### `liquidate-loan`
```clarity
(liquidate-loan (loan-id uint))
```
Liquidates an underwater or overdue loan. Caller receives 5% liquidation bonus.

**Requirements:**
- Collateral ratio < 120% OR loan is overdue
- Loan must be in "active" status

#### `add-collateral`
```clarity
(add-collateral (loan-id uint) (amount uint))
```
Adds additional collateral to an active loan to improve health ratio.

**Requirements:**
- Caller must be the borrower
- Loan must be in "active" status

### Public Functions - Marketplace

#### `create-loan-offer`
```clarity
(create-loan-offer (max-amount uint) (interest-rate uint) (max-duration uint) 
                   (min-credit-score uint) (min-collateral-ratio uint))
```
Creates a standing loan offer with specific lending criteria. Returns offer ID.

**Parameters:**
- `max-amount`: Maximum loan amount willing to fund
- `interest-rate`: Offered interest rate in basis points
- `max-duration`: Maximum acceptable loan duration
- `min-credit-score`: Minimum borrower credit score (e.g., 60000 = 600.00)
- `min-collateral-ratio`: Minimum acceptable collateral ratio in basis points (e.g., 15000 = 150%)

#### `cancel-loan-offer`
```clarity
(cancel-loan-offer (offer-id uint))
```
Cancels an active loan offer.

**Requirements:**
- Caller must be the offer creator
- Offer must be active

#### `accept-loan-offer`
```clarity
(accept-loan-offer (offer-id uint) (loan-id uint))
```
Matches a loan request with a standing offer and automatically funds the loan.

**Requirements:**
- Offer must be active
- Loan must be in "requested" status
- Loan parameters must meet all offer criteria

### Read-Only Functions

#### `get-loan`
```clarity
(get-loan (loan-id uint))
```
Returns complete loan details including borrower, lender, amounts, rates, and status.

#### `get-credit-score`
```clarity
(get-credit-score (user principal))
```
Returns user's credit score and complete lending history.

**Returns:**
- `score`: Current credit score (30000-85000)
- `loans-taken`: Total number of loans taken
- `loans-repaid`: Number of successfully repaid loans
- `loans-defaulted`: Number of defaulted/liquidated loans
- `total-borrowed`: Cumulative amount borrowed
- `total-repaid`: Cumulative amount repaid

#### `get-user-reputation`
```clarity
(get-user-reputation (user principal))
```
Returns lender reputation metrics.

**Returns:**
- `total-lent`: Total amount lent to borrowers
- `total-earned`: Total interest earned
- `active-loans`: Number of currently active loans

#### `calculate-loan-health`
```clarity
(calculate-loan-health (loan-id uint))
```
Calculates real-time health metrics for an active loan.

**Returns:**
- `collateral-ratio`: Current collateral-to-loan ratio in basis points
- `is-overdue`: Boolean indicating if loan is past due date
- `can-liquidate`: Boolean indicating if loan is eligible for liquidation
- `blocks-remaining`: Blocks until loan maturity (0 if overdue)

#### `estimate-repayment`
```clarity
(estimate-repayment (amount uint) (interest-rate uint) (duration uint))
```
Calculates total repayment amount for given loan parameters.

**Returns:**
- `principal`: Original loan amount
- `interest`: Total interest charges
- `total-repayment`: Principal + interest
- `effective-apr`: Effective annual percentage rate

#### `get-platform-stats`
```clarity
(get-platform-stats)
```
Returns protocol-wide statistics.

**Returns:**
- `total-volume`: Cumulative lending volume
- `total-defaults`: Total number of defaults/liquidations
- `treasury-balance`: Platform fee balance
- `next-loan-id`: Next available loan ID
- `next-offer-id`: Next available offer ID
- `is-paused`: Contract pause status

#### `suggest-interest-rate`
```clarity
(suggest-interest-rate (credit-score uint))
```
Provides interest rate suggestion based on credit score.

**Credit Score Tiers:**
- 750+ (Excellent): 5% APR
- 700-749 (Good): 8% APR
- 650-699 (Fair): 12% APR
- 600-649 (Poor): 18% APR
- Below 600 (Bad): 25% APR

#### `get-loan-offer`
```clarity
(get-loan-offer (offer-id uint))
```
Returns details of a specific loan offer.

### Administrative Functions

#### `toggle-pause`
```clarity
(toggle-pause)
```
Pauses or unpauses the contract. Only callable by contract owner.

#### `withdraw-treasury`
```clarity
(withdraw-treasury (amount uint) (recipient principal))
```
Withdraws accumulated platform fees. Only callable by contract owner.

## Constants and Configuration

### Fee Structure
- **Platform Fee**: 1% (100 basis points) deducted from funded loans
- **Liquidation Bonus**: 5% (500 basis points) paid to liquidators

### Loan Parameters
- **Minimum Loan Amount**: 1 STX (1,000,000 micro-STX)
- **Maximum Interest Rate**: 50% APR (5,000 basis points)
- **Maximum Duration**: ~1 year (52,560 blocks)
- **Minimum Collateral Ratio**: 150% (15,000 basis points)
- **Liquidation Threshold**: 120% (12,000 basis points)

### Credit Score Range
- **Minimum Score**: 300.00 (30,000)
- **Maximum Score**: 850.00 (85,000)
- **Default Score**: 600.00 (60,000)

### Loan Status Codes
- `1`: Requested (awaiting funding)
- `2`: Active (funded and ongoing)
- `3`: Repaid (successfully completed)
- `4`: Defaulted (marked as default)
- `5`: Liquidated (collateral seized)

## Use Cases

### For Borrowers

**Quick Liquidity Without Selling Assets**
Borrowers can access STX liquidity by collateralizing their existing STX holdings without selling them, allowing them to maintain long-term positions while accessing short-term capital.

**Credit Building**
Users can establish and improve on-chain credit scores through responsible borrowing and timely repayment, unlocking better rates and terms over time.

**Flexible Repayment**
Partial payment support allows borrowers to pay down loans gradually rather than requiring lump-sum repayment.

### For Lenders

**Passive Income**
Earn interest on idle STX holdings by lending to verified borrowers with appropriate collateral backing.

**Risk Management**
Set custom lending criteria through marketplace offers, including minimum credit scores and collateral ratios, to manage risk exposure.

**Automated Lending**
Create standing offers that automatically match and fund qualifying loan requests without manual intervention.

**Liquidation Opportunities**
Active participants can monitor loan health and liquidate underwater positions to earn liquidation bonuses.

### For the Ecosystem

**Decentralized Credit Infrastructure**
Provides foundational lending infrastructure that other DeFi protocols can build upon or integrate with.

**Capital Efficiency**
Enables STX holders to deploy capital productively while maintaining exposure to the underlying asset through collateralized positions.

**Transparent Risk Assessment**
On-chain credit scores and loan health metrics provide transparent risk assessment for all market participants.

## Security Considerations

### Collateral Protection
All loans are over-collateralized (minimum 150%) to provide a safety buffer for lenders. The liquidation threshold (120%) ensures lenders can recover capital even if collateral value decreases.

### Liquidation Mechanism
Automated liquidation prevents bad debt accumulation. The 5% liquidation bonus incentivizes timely liquidation by third parties, ensuring system health.

### Credit Score Impact
The credit scoring system creates strong incentives for borrower responsibility. Defaults significantly damage credit scores, reducing future borrowing capacity.

### Platform Fees
The 1% platform fee funds protocol development and creates a sustainability model without relying on external funding.

### Emergency Controls
The contract owner can pause the platform in case of critical issues, preventing new loans while allowing existing loans to be managed.

## Economic Model

### Interest Rate Discovery
The platform enables market-driven interest rate discovery through:
- Competitive loan requests from borrowers
- Standing offers from lenders with varied rate requirements
- Credit-score-based rate suggestions as reference points

### Fee Distribution
Platform fees accumulate in the treasury for:
- Protocol development and maintenance
- Security audits and upgrades
- Community incentives and governance (future)

### Liquidation Economics
The liquidation mechanism balances multiple interests:
- **Borrowers**: Incentivized to maintain adequate collateral ratios
- **Lenders**: Protected from losses through over-collateralization
- **Liquidators**: Rewarded with 5% bonus for maintaining system health
- **Platform**: Benefits from increased activity and healthy loan book

## Integration Examples

### Frontend Integration

**Checking Credit Score**
```javascript
const creditScore = await contract.callReadOnly('get-credit-score', {
  user: userAddress
});
console.log(`Credit Score: ${creditScore.score / 100}`);
```

**Requesting a Loan**
```javascript
const loanParams = {
  amount: 10000000, // 10 STX
  collateral: 15000000, // 15 STX (150%)
  interestRate: 1500, // 15% APR
  duration: 4320 // ~30 days
};

const result = await contract.call('request-loan', loanParams);
console.log(`Loan ID: ${result.value}`);
```

**Monitoring Loan Health**
```javascript
const health = await contract.callReadOnly('calculate-loan-health', {
  loanId: loanId
});

if (health.canLiquidate) {
  console.log('Loan eligible for liquidation!');
  await contract.call('liquidate-loan', { loanId });
}
```

### Bot Integration

**Liquidation Bot**
Monitor active loans and automatically liquidate underwater positions:

```javascript
async function monitorLoans() {
  const stats = await contract.callReadOnly('get-platform-stats');
  
  for (let i = 0; i < stats.nextLoanId; i++) {
    const loan = await contract.callReadOnly('get-loan', { loanId: i });
    
    if (loan.status === 2) { // Active loans only
      const health = await contract.callReadOnly('calculate-loan-health', { 
        loanId: i 
      });
      
      if (health.canLiquidate) {
        await contract.call('liquidate-loan', { loanId: i });
        console.log(`Liquidated loan ${i}, earned ${health.liquidationBonus} STX`);
      }
    }
  }
}
```

**Automated Lender**
Create offers based on market conditions:

```javascript
async function createAutoOffer(marketRate) {
  const offerParams = {
    maxAmount: 50000000, // 50 STX
    interestRate: marketRate + 200, // Market rate + 2%
    maxDuration: 8640, // ~60 days
    minCreditScore: 65000, // 650.00
    minCollateralRatio: 17500 // 175%
  };
  
  await contract.call('create-loan-offer', offerParams);
}
```

## Future Enhancements

### Governance Integration
- Community-driven parameter adjustments
- Fee distribution mechanisms
- Protocol upgrades through DAO voting

### Advanced Features
- Multi-asset collateral support
- Variable interest rates based on utilization
- Loan refinancing capabilities
- Credit delegation and co-signing
- Insurance pools for lender protection

### Cross-Chain Expansion
- Bridge integration for cross-chain collateral
- Multi-chain lending coordination
- Wrapped asset support

### Analytics and Tools
- Risk assessment dashboards
- Historical lending data and trends
- Portfolio management tools
- Automated rebalancing strategies
