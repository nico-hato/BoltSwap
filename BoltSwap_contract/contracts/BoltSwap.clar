;; title: BoltSwap
;; version: 1.0.0
;; summary: Cross-chain AMM pool for Lightning Network to Stacks DeFi swaps
;; description: A decentralized AMM that enables instant synthetic swaps between
;;              Bitcoin Lightning Network liquidity and Stacks DeFi ecosystem tokens

;; traits
;;

;; token definitions
;; Synthetic BTC token representing Lightning Network liquidity
(define-fungible-token sBTC)
;; Liquidity Provider token for the AMM pool
(define-fungible-token bolt-lp)

;; constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-authorized (err u101))
(define-constant err-insufficient-balance (err u102))
(define-constant err-insufficient-liquidity (err u103))
(define-constant err-slippage-exceeded (err u104))
(define-constant err-zero-amount (err u105))
(define-constant err-pool-empty (err u106))
(define-constant err-invalid-oracle (err u107))
(define-constant err-swap-expired (err u108))
(define-constant err-invalid-hash (err u109))
(define-constant err-already-claimed (err u110))
(define-constant err-not-expired (err u111))

;; Fee constants (in basis points, 1 bp = 0.01%)
(define-constant swap-fee-bp u30) ;; 0.30% swap fee
(define-constant protocol-fee-bp u5) ;; 0.05% protocol fee
(define-constant bp-denominator u10000)

;; Time constants
(define-constant swap-timeout-blocks u144) ;; ~24 hours in blocks

;; data vars
(define-data-var pool-stx-balance uint u0)
(define-data-var pool-sbtc-balance uint u0)
(define-data-var total-lp-supply uint u0)
(define-data-var protocol-fee-balance-stx uint u0)
(define-data-var protocol-fee-balance-sbtc uint u0)
(define-data-var is-pool-active bool true)
(define-data-var oracle-address principal contract-owner)
(define-data-var next-swap-id uint u0)

;; data maps
;; Track liquidity provider positions
(define-map lp-positions principal uint)

;; Track pending Lightning swaps (HTLC-style)
(define-map pending-swaps
  uint
  {
    sender: principal,
    amount-in: uint,
    min-amount-out: uint,
    payment-hash: (buff 32),
    expiry-block: uint,
    is-stx-to-sbtc: bool,
    claimed: bool
  }
)

;; Track oracle-verified Lightning payments
(define-map verified-payments (buff 32) bool)

;; private functions (defined early for use by public functions)

;; Helper to get caller (for as-contract transfers)
(define-private (get-caller)
  tx-sender
)

;; Calculate price impact in basis points
(define-private (calculate-price-impact (amount uint) (reserve uint))
  (if (is-eq reserve u0)
    u0
    (/ (* amount bp-denominator) reserve)
  )
)

;; Note: Using built-in sqrti function for integer square root (LP token calculation)

;; public functions

;; Initialize the pool with initial liquidity
(define-public (initialize-pool (stx-amount uint) (sbtc-amount uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (> stx-amount u0) err-zero-amount)
    (asserts! (> sbtc-amount u0) err-zero-amount)
    (asserts! (is-eq (var-get total-lp-supply) u0) err-not-authorized)

    ;; Transfer STX to contract
    (try! (stx-transfer? stx-amount tx-sender (as-contract tx-sender)))

    ;; Mint sBTC to contract (in production, this would be bridged from Lightning)
    (try! (ft-mint? sBTC sbtc-amount (as-contract tx-sender)))

    ;; Calculate initial LP tokens (geometric mean)
    (let ((lp-tokens (sqrti (* stx-amount sbtc-amount))))
      ;; Update pool state
      (var-set pool-stx-balance stx-amount)
      (var-set pool-sbtc-balance sbtc-amount)
      (var-set total-lp-supply lp-tokens)

      ;; Mint LP tokens to provider
      (try! (ft-mint? bolt-lp lp-tokens tx-sender))
      (map-set lp-positions tx-sender lp-tokens)

      (ok lp-tokens)
    )
  )
)

;; Add liquidity to the pool
(define-public (add-liquidity (stx-amount uint) (min-lp-tokens uint))
  (let (
    (current-stx (var-get pool-stx-balance))
    (current-sbtc (var-get pool-sbtc-balance))
    (current-lp (var-get total-lp-supply))
  )
    (asserts! (var-get is-pool-active) err-not-authorized)
    (asserts! (> stx-amount u0) err-zero-amount)
    (asserts! (> current-lp u0) err-pool-empty)

    ;; Calculate proportional sBTC amount needed
    (let (
      (sbtc-amount (/ (* stx-amount current-sbtc) current-stx))
      (lp-tokens (/ (* stx-amount current-lp) current-stx))
    )
      (asserts! (>= lp-tokens min-lp-tokens) err-slippage-exceeded)

      ;; Transfer STX
      (try! (stx-transfer? stx-amount tx-sender (as-contract tx-sender)))

      ;; Mint sBTC (representing Lightning deposit)
      (try! (ft-mint? sBTC sbtc-amount (as-contract tx-sender)))

      ;; Update pool state
      (var-set pool-stx-balance (+ current-stx stx-amount))
      (var-set pool-sbtc-balance (+ current-sbtc sbtc-amount))
      (var-set total-lp-supply (+ current-lp lp-tokens))

      ;; Mint LP tokens
      (try! (ft-mint? bolt-lp lp-tokens tx-sender))
      (map-set lp-positions tx-sender
        (+ (default-to u0 (map-get? lp-positions tx-sender)) lp-tokens))

      (ok { lp-tokens: lp-tokens, sbtc-deposited: sbtc-amount })
    )
  )
)

;; Remove liquidity from the pool
(define-public (remove-liquidity (lp-amount uint) (min-stx uint) (min-sbtc uint))
  (let (
    (current-stx (var-get pool-stx-balance))
    (current-sbtc (var-get pool-sbtc-balance))
    (current-lp (var-get total-lp-supply))
    (user-lp (default-to u0 (map-get? lp-positions tx-sender)))
  )
    (asserts! (> lp-amount u0) err-zero-amount)
    (asserts! (>= user-lp lp-amount) err-insufficient-balance)

    ;; Calculate proportional amounts to return
    (let (
      (stx-return (/ (* lp-amount current-stx) current-lp))
      (sbtc-return (/ (* lp-amount current-sbtc) current-lp))
    )
      (asserts! (>= stx-return min-stx) err-slippage-exceeded)
      (asserts! (>= sbtc-return min-sbtc) err-slippage-exceeded)

      ;; Burn LP tokens
      (try! (ft-burn? bolt-lp lp-amount tx-sender))

      ;; Transfer STX back
      (try! (as-contract (stx-transfer? stx-return tx-sender (get-caller))))

      ;; Burn sBTC (representing Lightning withdrawal)
      (try! (as-contract (ft-burn? sBTC sbtc-return tx-sender)))

      ;; Update pool state
      (var-set pool-stx-balance (- current-stx stx-return))
      (var-set pool-sbtc-balance (- current-sbtc sbtc-return))
      (var-set total-lp-supply (- current-lp lp-amount))

      ;; Update user position
      (map-set lp-positions tx-sender (- user-lp lp-amount))

      (ok { stx-returned: stx-return, sbtc-returned: sbtc-return })
    )
  )
)

;; Instant swap: STX to sBTC (synthetic Lightning BTC)
(define-public (swap-stx-to-sbtc (stx-amount uint) (min-sbtc-out uint))
  (let (
    (current-stx (var-get pool-stx-balance))
    (current-sbtc (var-get pool-sbtc-balance))
  )
    (asserts! (var-get is-pool-active) err-not-authorized)
    (asserts! (> stx-amount u0) err-zero-amount)
    (asserts! (> current-sbtc u0) err-insufficient-liquidity)

    ;; Calculate output using constant product formula with fees
    (let (
      (fee-amount (/ (* stx-amount swap-fee-bp) bp-denominator))
      (protocol-fee (/ (* stx-amount protocol-fee-bp) bp-denominator))
      (stx-in-after-fee (- stx-amount (+ fee-amount protocol-fee)))
      (sbtc-out (/ (* stx-in-after-fee current-sbtc) (+ current-stx stx-in-after-fee)))
    )
      (asserts! (>= sbtc-out min-sbtc-out) err-slippage-exceeded)
      (asserts! (<= sbtc-out current-sbtc) err-insufficient-liquidity)

      ;; Transfer STX to pool
      (try! (stx-transfer? stx-amount tx-sender (as-contract tx-sender)))

      ;; Transfer sBTC to user
      (try! (as-contract (ft-transfer? sBTC sbtc-out tx-sender (get-caller))))

      ;; Update pool state
      (var-set pool-stx-balance (+ current-stx stx-amount))
      (var-set pool-sbtc-balance (- current-sbtc sbtc-out))
      (var-set protocol-fee-balance-stx (+ (var-get protocol-fee-balance-stx) protocol-fee))

      (ok { sbtc-out: sbtc-out, fee-paid: fee-amount })
    )
  )
)

;; Instant swap: sBTC to STX
(define-public (swap-sbtc-to-stx (sbtc-amount uint) (min-stx-out uint))
  (let (
    (current-stx (var-get pool-stx-balance))
    (current-sbtc (var-get pool-sbtc-balance))
  )
    (asserts! (var-get is-pool-active) err-not-authorized)
    (asserts! (> sbtc-amount u0) err-zero-amount)
    (asserts! (> current-stx u0) err-insufficient-liquidity)

    ;; Calculate output using constant product formula with fees
    (let (
      (fee-amount (/ (* sbtc-amount swap-fee-bp) bp-denominator))
      (protocol-fee (/ (* sbtc-amount protocol-fee-bp) bp-denominator))
      (sbtc-in-after-fee (- sbtc-amount (+ fee-amount protocol-fee)))
      (stx-out (/ (* sbtc-in-after-fee current-stx) (+ current-sbtc sbtc-in-after-fee)))
    )
      (asserts! (>= stx-out min-stx-out) err-slippage-exceeded)
      (asserts! (<= stx-out current-stx) err-insufficient-liquidity)

      ;; Transfer sBTC to pool
      (try! (ft-transfer? sBTC sbtc-amount tx-sender (as-contract tx-sender)))

      ;; Transfer STX to user
      (try! (as-contract (stx-transfer? stx-out tx-sender (get-caller))))

      ;; Update pool state
      (var-set pool-sbtc-balance (+ current-sbtc sbtc-amount))
      (var-set pool-stx-balance (- current-stx stx-out))
      (var-set protocol-fee-balance-sbtc (+ (var-get protocol-fee-balance-sbtc) protocol-fee))

      (ok { stx-out: stx-out, fee-paid: fee-amount })
    )
  )
)

;; Initiate a cross-chain swap (HTLC-style for Lightning integration)
(define-public (initiate-lightning-swap
  (amount-in uint)
  (min-amount-out uint)
  (payment-hash (buff 32))
  (is-stx-to-sbtc bool))
  (let (
    (swap-id (var-get next-swap-id))
    (expiry (+ stacks-block-height swap-timeout-blocks))
  )
    (asserts! (var-get is-pool-active) err-not-authorized)
    (asserts! (> amount-in u0) err-zero-amount)

    ;; Lock the input tokens
    (if is-stx-to-sbtc
      (try! (stx-transfer? amount-in tx-sender (as-contract tx-sender)))
      (try! (ft-transfer? sBTC amount-in tx-sender (as-contract tx-sender)))
    )

    ;; Store the pending swap
    (map-set pending-swaps swap-id {
      sender: tx-sender,
      amount-in: amount-in,
      min-amount-out: min-amount-out,
      payment-hash: payment-hash,
      expiry-block: expiry,
      is-stx-to-sbtc: is-stx-to-sbtc,
      claimed: false
    })

    ;; Increment swap ID
    (var-set next-swap-id (+ swap-id u1))

    (ok { swap-id: swap-id, expiry-block: expiry })
  )
)

;; Complete a Lightning swap (called by oracle after Lightning payment is verified)
(define-public (complete-lightning-swap (swap-id uint) (preimage (buff 32)))
  (let (
    (swap (unwrap! (map-get? pending-swaps swap-id) err-invalid-hash))
    (payment-hash (get payment-hash swap))
    (computed-hash (sha256 preimage))
  )
    (asserts! (is-eq computed-hash payment-hash) err-invalid-hash)
    (asserts! (not (get claimed swap)) err-already-claimed)
    (asserts! (<= stacks-block-height (get expiry-block swap)) err-swap-expired)

    ;; Execute the swap
    (if (get is-stx-to-sbtc swap)
      (let (
        (result (try! (execute-stx-to-sbtc-internal
          (get amount-in swap)
          (get min-amount-out swap)
          (get sender swap))))
      )
        ;; Mark as claimed
        (map-set pending-swaps swap-id (merge swap { claimed: true }))
        (map-set verified-payments payment-hash true)
        (ok result)
      )
      (let (
        (result (try! (execute-sbtc-to-stx-internal
          (get amount-in swap)
          (get min-amount-out swap)
          (get sender swap))))
      )
        ;; Mark as claimed
        (map-set pending-swaps swap-id (merge swap { claimed: true }))
        (map-set verified-payments payment-hash true)
        (ok result)
      )
    )
  )
)

;; Refund an expired Lightning swap
(define-public (refund-expired-swap (swap-id uint))
  (let (
    (swap (unwrap! (map-get? pending-swaps swap-id) err-invalid-hash))
  )
    (asserts! (not (get claimed swap)) err-already-claimed)
    (asserts! (> stacks-block-height (get expiry-block swap)) err-not-expired)

    ;; Refund the tokens
    (if (get is-stx-to-sbtc swap)
      (try! (as-contract (stx-transfer? (get amount-in swap) tx-sender (get sender swap))))
      (try! (as-contract (ft-transfer? sBTC (get amount-in swap) tx-sender (get sender swap))))
    )

    ;; Mark as claimed (refunded)
    (map-set pending-swaps swap-id (merge swap { claimed: true }))

    (ok true)
  )
)

;; Admin: Set oracle address
(define-public (set-oracle (new-oracle principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (var-set oracle-address new-oracle)
    (ok true)
  )
)

;; Admin: Toggle pool active status
(define-public (toggle-pool-active)
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (var-set is-pool-active (not (var-get is-pool-active)))
    (ok (var-get is-pool-active))
  )
)

;; Admin: Withdraw protocol fees
(define-public (withdraw-protocol-fees)
  (let (
    (stx-fees (var-get protocol-fee-balance-stx))
    (sbtc-fees (var-get protocol-fee-balance-sbtc))
  )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)

    ;; Transfer STX fees
    (if (> stx-fees u0)
      (begin
        (try! (as-contract (stx-transfer? stx-fees tx-sender contract-owner)))
        (var-set protocol-fee-balance-stx u0)
      )
      true
    )

    ;; Transfer sBTC fees
    (if (> sbtc-fees u0)
      (begin
        (try! (as-contract (ft-transfer? sBTC sbtc-fees tx-sender contract-owner)))
        (var-set protocol-fee-balance-sbtc u0)
      )
      true
    )

    (ok { stx-withdrawn: stx-fees, sbtc-withdrawn: sbtc-fees })
  )
)

;; read only functions

;; Get current pool reserves
(define-read-only (get-pool-info)
  {
    stx-balance: (var-get pool-stx-balance),
    sbtc-balance: (var-get pool-sbtc-balance),
    total-lp-supply: (var-get total-lp-supply),
    is-active: (var-get is-pool-active)
  }
)

;; Get quote for STX to sBTC swap
(define-read-only (get-stx-to-sbtc-quote (stx-amount uint))
  (let (
    (current-stx (var-get pool-stx-balance))
    (current-sbtc (var-get pool-sbtc-balance))
    (fee-amount (/ (* stx-amount swap-fee-bp) bp-denominator))
    (protocol-fee (/ (* stx-amount protocol-fee-bp) bp-denominator))
    (stx-in-after-fee (- stx-amount (+ fee-amount protocol-fee)))
    (sbtc-out (/ (* stx-in-after-fee current-sbtc) (+ current-stx stx-in-after-fee)))
  )
    {
      sbtc-out: sbtc-out,
      fee: fee-amount,
      price-impact: (calculate-price-impact stx-amount current-stx)
    }
  )
)

;; Get quote for sBTC to STX swap
(define-read-only (get-sbtc-to-stx-quote (sbtc-amount uint))
  (let (
    (current-stx (var-get pool-stx-balance))
    (current-sbtc (var-get pool-sbtc-balance))
    (fee-amount (/ (* sbtc-amount swap-fee-bp) bp-denominator))
    (protocol-fee (/ (* sbtc-amount protocol-fee-bp) bp-denominator))
    (sbtc-in-after-fee (- sbtc-amount (+ fee-amount protocol-fee)))
    (stx-out (/ (* sbtc-in-after-fee current-stx) (+ current-sbtc sbtc-in-after-fee)))
  )
    {
      stx-out: stx-out,
      fee: fee-amount,
      price-impact: (calculate-price-impact sbtc-amount current-sbtc)
    }
  )
)

;; Get user's LP position
(define-read-only (get-lp-position (user principal))
  (default-to u0 (map-get? lp-positions user))
)

;; Get pending swap details
(define-read-only (get-pending-swap (swap-id uint))
  (map-get? pending-swaps swap-id)
)

;; Get protocol fee balances
(define-read-only (get-protocol-fees)
  {
    stx-fees: (var-get protocol-fee-balance-stx),
    sbtc-fees: (var-get protocol-fee-balance-sbtc)
  }
)

;; Check if payment hash has been verified
(define-read-only (is-payment-verified (payment-hash (buff 32)))
  (default-to false (map-get? verified-payments payment-hash))
)

;; Internal swap execution for Lightning swaps
(define-private (execute-stx-to-sbtc-internal (stx-amount uint) (min-sbtc-out uint) (recipient principal))
  (let (
    (current-stx (var-get pool-stx-balance))
    (current-sbtc (var-get pool-sbtc-balance))
    (fee-amount (/ (* stx-amount swap-fee-bp) bp-denominator))
    (protocol-fee (/ (* stx-amount protocol-fee-bp) bp-denominator))
    (stx-in-after-fee (- stx-amount (+ fee-amount protocol-fee)))
    (sbtc-out (/ (* stx-in-after-fee current-sbtc) (+ current-stx stx-in-after-fee)))
  )
    (asserts! (>= sbtc-out min-sbtc-out) err-slippage-exceeded)
    (asserts! (<= sbtc-out current-sbtc) err-insufficient-liquidity)

    ;; Transfer sBTC to recipient
    (try! (as-contract (ft-transfer? sBTC sbtc-out tx-sender recipient)))

    ;; Update pool state (STX already in contract from initiate)
    (var-set pool-stx-balance (+ current-stx stx-amount))
    (var-set pool-sbtc-balance (- current-sbtc sbtc-out))
    (var-set protocol-fee-balance-stx (+ (var-get protocol-fee-balance-stx) protocol-fee))

    (ok { amount-out: sbtc-out, fee-paid: fee-amount })
  )
)

(define-private (execute-sbtc-to-stx-internal (sbtc-amount uint) (min-stx-out uint) (recipient principal))
  (let (
    (current-stx (var-get pool-stx-balance))
    (current-sbtc (var-get pool-sbtc-balance))
    (fee-amount (/ (* sbtc-amount swap-fee-bp) bp-denominator))
    (protocol-fee (/ (* sbtc-amount protocol-fee-bp) bp-denominator))
    (sbtc-in-after-fee (- sbtc-amount (+ fee-amount protocol-fee)))
    (stx-out (/ (* sbtc-in-after-fee current-stx) (+ current-sbtc sbtc-in-after-fee)))
  )
    (asserts! (>= stx-out min-stx-out) err-slippage-exceeded)
    (asserts! (<= stx-out current-stx) err-insufficient-liquidity)

    ;; Transfer STX to recipient
    (try! (as-contract (stx-transfer? stx-out tx-sender recipient)))

    ;; Update pool state (sBTC already in contract from initiate)
    (var-set pool-sbtc-balance (+ current-sbtc sbtc-amount))
    (var-set pool-stx-balance (- current-stx stx-out))
    (var-set protocol-fee-balance-sbtc (+ (var-get protocol-fee-balance-sbtc) protocol-fee))

    (ok { amount-out: stx-out, fee-paid: fee-amount })
  )
)
