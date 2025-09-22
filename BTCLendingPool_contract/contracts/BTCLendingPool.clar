;; title: BTCLendingPool
;; version: 1.0
;; summary: Cross-chain AMM liquidity pool for Bitcoin lending protocols on Stacks
;; description: A decentralized lending protocol that allows users to deposit BTC, earn yield,
;;              and participate in automated market making for cross-chain Bitcoin operations

;; traits
(define-trait sip-010-trait
  (
    (transfer (uint principal principal (optional (buff 34))) (response bool uint))
    (get-name () (response (string-ascii 32) uint))
    (get-symbol () (response (string-ascii 32) uint))
    (get-decimals () (response uint uint))
    (get-balance (principal) (response uint uint))
    (get-total-supply () (response uint uint))
  )
)

;; token definitions
(define-fungible-token pool-token)

;; constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-OWNER-ONLY (err u100))
(define-constant ERR-NOT-ENOUGH-BALANCE (err u101))
(define-constant ERR-INVALID-AMOUNT (err u102))
(define-constant ERR-POOL-NOT-INITIALIZED (err u103))
(define-constant ERR-INSUFFICIENT-LIQUIDITY (err u104))
(define-constant ERR-LOAN-NOT-FOUND (err u105))
(define-constant ERR-LOAN-NOT-ACTIVE (err u106))
(define-constant ERR-REPAYMENT-FAILED (err u107))
(define-constant ERR-COLLATERAL-INSUFFICIENT (err u108))
(define-constant ERR-SLIPPAGE-TOO-HIGH (err u109))

;; Pool configuration constants
(define-constant POOL-FEE-BASIS-POINTS u30) ;; 0.3% fee
(define-constant MAX-LOAN-TO-VALUE u8000) ;; 80% max LTV
(define-constant LIQUIDATION-THRESHOLD u8500) ;; 85% liquidation threshold
(define-constant MIN-POOL-BALANCE u1000000) ;; 0.01 BTC minimum pool balance
(define-constant INTEREST-RATE-BASE u500) ;; 5% base interest rate
(define-constant UTILIZATION-MULTIPLIER u1000) ;; 10% max additional rate based on utilization

;; data vars
(define-data-var pool-initialized bool false)
(define-data-var total-btc-deposited uint u0)
(define-data-var total-btc-borrowed uint u0)
(define-data-var pool-token-supply uint u0)
(define-data-var next-loan-id uint u1)
(define-data-var protocol-fees uint u0)

;; data maps
(define-map user-deposits principal uint)
(define-map user-pool-tokens principal uint)
(define-map user-borrows principal uint)

(define-map loans
  uint
  {
    borrower: principal,
    amount: uint,
    collateral: uint,
    interest-rate: uint,
    start-block: uint,
    is-active: bool
  }
)

(define-map liquidation-queue
  uint
  {
    loan-id: uint,
    liquidator: principal,
    liquidation-block: uint
  }
)

;; public functions

;; Initialize the pool (only owner)
(define-public (initialize-pool)
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-OWNER-ONLY)
    (asserts! (not (var-get pool-initialized)) ERR-POOL-NOT-INITIALIZED)
    (var-set pool-initialized true)
    (ok true)
  )
)

;; Deposit BTC to the pool and receive pool tokens
(define-public (deposit (amount uint))
  (let (
    (current-deposits (default-to u0 (map-get? user-deposits tx-sender)))
    (current-pool-tokens (default-to u0 (map-get? user-pool-tokens tx-sender)))
    (total-deposited (var-get total-btc-deposited))
    (total-supply (var-get pool-token-supply))
    (pool-tokens-to-mint
      (if (is-eq total-supply u0)
        amount ;; First deposit gets 1:1 ratio
        (/ (* amount total-supply) total-deposited)
      )
    )
  )
    (asserts! (var-get pool-initialized) ERR-POOL-NOT-INITIALIZED)
    (asserts! (> amount u0) ERR-INVALID-AMOUNT)

    ;; Transfer BTC from user to contract
    (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))

    ;; Update user deposits
    (map-set user-deposits tx-sender (+ current-deposits amount))

    ;; Mint pool tokens
    (try! (ft-mint? pool-token pool-tokens-to-mint tx-sender))
    (map-set user-pool-tokens tx-sender (+ current-pool-tokens pool-tokens-to-mint))

    ;; Update global state
    (var-set total-btc-deposited (+ total-deposited amount))
    (var-set pool-token-supply (+ total-supply pool-tokens-to-mint))

    (ok pool-tokens-to-mint)
  )
)

;; Withdraw BTC from the pool by burning pool tokens
(define-public (withdraw (pool-tokens uint))
  (let (
    (user-tokens (default-to u0 (map-get? user-pool-tokens tx-sender)))
    (total-deposited (var-get total-btc-deposited))
    (total-supply (var-get pool-token-supply))
    (btc-to-withdraw (/ (* pool-tokens total-deposited) total-supply))
    (current-deposits (default-to u0 (map-get? user-deposits tx-sender)))
  )
    (asserts! (var-get pool-initialized) ERR-POOL-NOT-INITIALIZED)
    (asserts! (>= user-tokens pool-tokens) ERR-NOT-ENOUGH-BALANCE)
    (asserts! (> pool-tokens u0) ERR-INVALID-AMOUNT)
    (asserts! (>= (- total-deposited (var-get total-btc-borrowed)) btc-to-withdraw) ERR-INSUFFICIENT-LIQUIDITY)

    ;; Burn pool tokens
    (try! (ft-burn? pool-token pool-tokens tx-sender))

    ;; Transfer BTC back to user
    (try! (as-contract (stx-transfer? btc-to-withdraw tx-sender tx-sender)))

    ;; Update user state
    (map-set user-pool-tokens tx-sender (- user-tokens pool-tokens))
    (if (> current-deposits btc-to-withdraw)
      (map-set user-deposits tx-sender (- current-deposits btc-to-withdraw))
      (map-delete user-deposits tx-sender)
    )

    ;; Update global state
    (var-set total-btc-deposited (- total-deposited btc-to-withdraw))
    (var-set pool-token-supply (- total-supply pool-tokens))

    (ok btc-to-withdraw)
  )
)

;; Borrow BTC against collateral
(define-public (borrow (amount uint) (collateral uint))
  (let (
    (loan-id (var-get next-loan-id))
    (current-borrows (default-to u0 (map-get? user-borrows tx-sender)))
    (available-liquidity (- (var-get total-btc-deposited) (var-get total-btc-borrowed)))
    (ltv-ratio (/ (* amount u10000) collateral))
    (interest-rate (calculate-interest-rate))
  )
    (asserts! (var-get pool-initialized) ERR-POOL-NOT-INITIALIZED)
    (asserts! (> amount u0) ERR-INVALID-AMOUNT)
    (asserts! (> collateral u0) ERR-INVALID-AMOUNT)
    (asserts! (<= ltv-ratio MAX-LOAN-TO-VALUE) ERR-COLLATERAL-INSUFFICIENT)
    (asserts! (<= amount available-liquidity) ERR-INSUFFICIENT-LIQUIDITY)

    ;; Transfer collateral from user to contract
    (try! (stx-transfer? collateral tx-sender (as-contract tx-sender)))

    ;; Create loan record
    (map-set loans loan-id {
      borrower: tx-sender,
      amount: amount,
      collateral: collateral,
      interest-rate: interest-rate,
      start-block: block-height,
      is-active: true
    })

    ;; Transfer borrowed amount to user
    (try! (as-contract (stx-transfer? amount tx-sender tx-sender)))

    ;; Update user and global state
    (map-set user-borrows tx-sender (+ current-borrows amount))
    (var-set total-btc-borrowed (+ (var-get total-btc-borrowed) amount))
    (var-set next-loan-id (+ loan-id u1))

    (ok loan-id)
  )
)

;; Repay a loan
(define-public (repay-loan (loan-id uint) (amount uint))
  (let (
    (loan (unwrap! (map-get? loans loan-id) ERR-LOAN-NOT-FOUND))
    (borrower (get borrower loan))
    (loan-amount (get amount loan))
    (collateral (get collateral loan))
    (interest-rate (get interest-rate loan))
    (start-block (get start-block loan))
    (is-active (get is-active loan))
    (blocks-elapsed (- block-height start-block))
    (interest-accrued (calculate-interest loan-amount interest-rate blocks-elapsed))
    (total-debt (+ loan-amount interest-accrued))
    (current-borrows (default-to u0 (map-get? user-borrows borrower)))
  )
    (asserts! is-active ERR-LOAN-NOT-ACTIVE)
    (asserts! (is-eq tx-sender borrower) ERR-OWNER-ONLY)
    (asserts! (>= amount total-debt) ERR-INVALID-AMOUNT)

    ;; Transfer repayment from borrower to contract
    (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))

    ;; Return collateral to borrower
    (try! (as-contract (stx-transfer? collateral tx-sender borrower)))

    ;; Mark loan as inactive
    (map-set loans loan-id (merge loan { is-active: false }))

    ;; Update user and global state
    (map-set user-borrows borrower (- current-borrows loan-amount))
    (var-set total-btc-borrowed (- (var-get total-btc-borrowed) loan-amount))

    ;; Add interest to protocol fees
    (var-set protocol-fees (+ (var-get protocol-fees) interest-accrued))

    (ok true)
  )
)

;; Swap function for AMM functionality
(define-public (swap-btc-for-tokens (btc-amount uint) (min-tokens-out uint))
  (let (
    (total-btc (var-get total-btc-deposited))
    (total-tokens (var-get pool-token-supply))
    (fee (/ (* btc-amount POOL-FEE-BASIS-POINTS) u10000))
    (btc-after-fee (- btc-amount fee))
    (tokens-out (calculate-swap-output btc-after-fee total-btc total-tokens))
  )
    (asserts! (var-get pool-initialized) ERR-POOL-NOT-INITIALIZED)
    (asserts! (> btc-amount u0) ERR-INVALID-AMOUNT)
    (asserts! (>= tokens-out min-tokens-out) ERR-SLIPPAGE-TOO-HIGH)

    ;; Transfer BTC from user to contract
    (try! (stx-transfer? btc-amount tx-sender (as-contract tx-sender)))

    ;; Mint pool tokens for user
    (try! (ft-mint? pool-token tokens-out tx-sender))

    ;; Update global state
    (var-set total-btc-deposited (+ total-btc btc-amount))
    (var-set pool-token-supply (+ total-tokens tokens-out))
    (var-set protocol-fees (+ (var-get protocol-fees) fee))

    (ok tokens-out)
  )
)

;; Liquidate an undercollateralized loan
(define-public (liquidate-loan (loan-id uint))
  (let (
    (loan (unwrap! (map-get? loans loan-id) ERR-LOAN-NOT-FOUND))
    (borrower (get borrower loan))
    (loan-amount (get amount loan))
    (collateral (get collateral loan))
    (interest-rate (get interest-rate loan))
    (start-block (get start-block loan))
    (is-active (get is-active loan))
    (blocks-elapsed (- block-height start-block))
    (interest-accrued (calculate-interest loan-amount interest-rate blocks-elapsed))
    (total-debt (+ loan-amount interest-accrued))
    (ltv-ratio (/ (* total-debt u10000) collateral))
    (current-borrows (default-to u0 (map-get? user-borrows borrower)))
    (liquidation-bonus (/ collateral u20)) ;; 5% liquidation bonus
  )
    (asserts! is-active ERR-LOAN-NOT-ACTIVE)
    (asserts! (>= ltv-ratio LIQUIDATION-THRESHOLD) ERR-COLLATERAL-INSUFFICIENT)

    ;; Transfer debt amount from liquidator to contract
    (try! (stx-transfer? total-debt tx-sender (as-contract tx-sender)))

    ;; Transfer collateral + bonus to liquidator
    (try! (as-contract (stx-transfer? (+ collateral liquidation-bonus) tx-sender tx-sender)))

    ;; Mark loan as inactive
    (map-set loans loan-id (merge loan { is-active: false }))

    ;; Update borrower state
    (map-set user-borrows borrower (- current-borrows loan-amount))
    (var-set total-btc-borrowed (- (var-get total-btc-borrowed) loan-amount))

    (ok true)
  )
)

;; Administrative function to withdraw protocol fees (only owner)
(define-public (withdraw-fees)
  (let (
    (fees (var-get protocol-fees))
  )
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-OWNER-ONLY)
    (asserts! (> fees u0) ERR-INVALID-AMOUNT)

    (try! (as-contract (stx-transfer? fees tx-sender CONTRACT-OWNER)))
    (var-set protocol-fees u0)

    (ok fees)
  )
)

;; read only functions

;; Get user's deposit balance
(define-read-only (get-user-deposits (user principal))
  (default-to u0 (map-get? user-deposits user))
)

;; Get user's pool token balance
(define-read-only (get-user-pool-tokens (user principal))
  (default-to u0 (map-get? user-pool-tokens user))
)

;; Get user's borrow balance
(define-read-only (get-user-borrows (user principal))
  (default-to u0 (map-get? user-borrows user))
)

;; Get loan details
(define-read-only (get-loan (loan-id uint))
  (map-get? loans loan-id)
)

;; Get pool statistics
(define-read-only (get-pool-stats)
  {
    total-btc-deposited: (var-get total-btc-deposited),
    total-btc-borrowed: (var-get total-btc-borrowed),
    pool-token-supply: (var-get pool-token-supply),
    utilization-rate: (get-utilization-rate),
    current-interest-rate: (calculate-interest-rate),
    protocol-fees: (var-get protocol-fees)
  }
)

;; Get current utilization rate
(define-read-only (get-utilization-rate)
  (let (
    (total-deposited (var-get total-btc-deposited))
    (total-borrowed (var-get total-btc-borrowed))
  )
    (if (is-eq total-deposited u0)
      u0
      (/ (* total-borrowed u10000) total-deposited)
    )
  )
)

;; Calculate current interest rate based on utilization
(define-read-only (calculate-interest-rate)
  (let (
    (utilization (get-utilization-rate))
  )
    (+ INTEREST-RATE-BASE (/ (* utilization UTILIZATION-MULTIPLIER) u10000))
  )
)

;; Get exchange rate between BTC and pool tokens
(define-read-only (get-exchange-rate)
  (let (
    (total-deposited (var-get total-btc-deposited))
    (total-supply (var-get pool-token-supply))
  )
    (if (is-eq total-supply u0)
      u10000 ;; 1:1 ratio if no tokens minted
      (/ (* total-deposited u10000) total-supply)
    )
  )
)

;; private functions

;; Calculate interest accrued over time
(define-private (calculate-interest (principal uint) (rate uint) (blocks uint))
  (let (
    (annual-rate rate)
    (blocks-per-year u52560) ;; Approximate blocks per year (10 min per block)
    (time-factor (/ blocks blocks-per-year))
  )
    (/ (* (* principal annual-rate) time-factor) u10000)
  )
)

;; Calculate swap output using constant product formula
(define-private (calculate-swap-output (input uint) (input-reserve uint) (output-reserve uint))
  (let (
    (numerator (* input output-reserve))
    (denominator (+ input-reserve input))
  )
    (/ numerator denominator)
  )
)

;; Pool token trait implementations
(define-public (transfer (amount uint) (from principal) (to principal) (memo (optional (buff 34))))
  (begin
    (asserts! (is-eq tx-sender from) ERR-OWNER-ONLY)
    (ft-transfer? pool-token amount from to)
  )
)

(define-read-only (get-name)
  (ok "BTC Lending Pool Token")
)

(define-read-only (get-symbol)
  (ok "BTCLP")
)

(define-read-only (get-decimals)
  (ok u6)
)

(define-read-only (get-balance (who principal))
  (ok (ft-get-balance pool-token who))
)

(define-read-only (get-total-supply)
  (ok (ft-get-supply pool-token))
)