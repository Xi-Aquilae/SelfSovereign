;; SelfSovereign
;; A synthetic asset contract for decentralized identity sector exposure.
;; Users can mint synthetic DID-sector tokens by depositing STX as collateral,
;; track collateral ratios, and redeem/liquidate positions.

;; ============================================================
;; Constants
;; ============================================================

(define-constant CONTRACT-OWNER tx-sender)

(define-constant ERR-NOT-OWNER             (err u100))
(define-constant ERR-NOT-AUTHORIZED        (err u101))
(define-constant ERR-ZERO-AMOUNT           (err u102))
(define-constant ERR-INSUFFICIENT-BALANCE  (err u103))
(define-constant ERR-VAULT-NOT-FOUND       (err u104))
(define-constant ERR-VAULT-EXISTS          (err u105))
(define-constant ERR-UNDER-COLLATERALIZED  (err u106))
(define-constant ERR-OVER-COLLATERALIZED   (err u107))
(define-constant ERR-LIQUIDATION-NOT-VALID (err u108))
(define-constant ERR-CONTRACT-PAUSED       (err u109))
(define-constant ERR-INVALID-PRICE         (err u110))
(define-constant ERR-ORACLE-STALE          (err u111))
(define-constant ERR-EXCEEDS-SUPPLY-CAP    (err u112))
(define-constant ERR-BURN-EXCEEDS-DEBT     (err u113))

;; Collateral ratio thresholds (in basis points, 10000 = 100%)
;; Minimum collateral ratio to open/maintain a vault: 150%
(define-constant MIN-COLLATERAL-RATIO u15000)
;; Collateral ratio below which a vault can be liquidated: 120%
(define-constant LIQUIDATION-RATIO u12000)
;; Liquidation penalty bonus paid to liquidator: 10%
(define-constant LIQUIDATION-BONUS u1000)
;; Stability fee in basis points per year (5%)
(define-constant STABILITY-FEE-RATE u500)
;; Blocks per year approximation (Stacks ~10 min blocks)
(define-constant BLOCKS-PER-YEAR u52560)
;; Oracle staleness threshold: price must be updated within 100 blocks
(define-constant ORACLE-STALENESS-LIMIT u100)
;; Maximum total supply of synthetic tokens (100 million, 6 decimals)
(define-constant SUPPLY-CAP u100000000000000)
;; Token decimals
(define-constant TOKEN-DECIMALS u6)
(define-constant PRECISION u1000000)

;; ============================================================
;; Fungible Token Definition
;; ============================================================

(define-fungible-token self-sovereign-synth)

;; ============================================================
;; Data Variables
;; ============================================================

(define-data-var contract-paused bool false)
(define-data-var total-supply uint u0)
(define-data-var total-collateral uint u0)
;; Price of the synthetic DID-sector index in micro-STX per 1 synthetic token
(define-data-var did-index-price uint u1000000) ;; default 1 STX per synth
(define-data-var price-last-updated uint u0)
;; Authorized oracle principal
(define-data-var oracle-address principal CONTRACT-OWNER)
;; Next vault ID
(define-data-var next-vault-id uint u1)
;; Accumulated protocol fees (in synthetic token units)
(define-data-var protocol-fees-collected uint u0)

;; ============================================================
;; Data Maps
;; ============================================================

;; Vaults: each vault is identified by a uint vault-id
(define-map vaults
  { vault-id: uint }
  {
    owner: principal,
    collateral: uint,       ;; micro-STX deposited
    debt: uint,             ;; synthetic tokens minted (6 decimal units)
    last-fee-block: uint    ;; block at which fee was last accrued
  }
)

;; Owner vault index: track vault IDs per owner (up to 20)
(define-map owner-vault-ids
  { owner: principal }
  { vault-ids: (list 20 uint) }
)

;; Whitelist of operators allowed to call admin functions
(define-map authorized-operators
  { operator: principal }
  { active: bool }
)

;; ============================================================
;; Private Helper Functions
;; ============================================================

;; Return error if contract is paused
(define-private (assert-not-paused)
  (if (var-get contract-paused)
    ERR-CONTRACT-PAUSED
    (ok true)
  )
)

;; Return error if caller is not contract owner
(define-private (assert-owner)
  (if (is-eq tx-sender CONTRACT-OWNER)
    (ok true)
    ERR-NOT-OWNER
  )
)

;; Compute collateral ratio in basis points
;; ratio = (collateral / debt-value) * 10000
;; debt-value = debt * price / PRECISION
(define-private (compute-collateral-ratio (collateral uint) (debt uint) (price uint))
  (if (is-eq debt u0)
    u999999999
    (let (
      (debt-value (/ (* debt price) PRECISION))
    )
      (if (is-eq debt-value u0)
        u999999999
        (/ (* collateral u10000) debt-value)
      )
    )
  )
)

;; Compute accrued stability fee (in synthetic token units)
;; fee = debt * fee-rate * blocks-elapsed / (BLOCKS-PER-YEAR * 10000)
(define-private (compute-accrued-fee (debt uint) (last-fee-block uint))
  (let (
    (blocks-elapsed (- stacks-block-height last-fee-block))
  )
    (/ (* (* debt STABILITY-FEE-RATE) blocks-elapsed) (* BLOCKS-PER-YEAR u10000))
  )
)

;; Append vault-id to owner's list
(define-private (add-vault-to-owner (owner principal) (vault-id uint))
  (let (
    (current (default-to { vault-ids: (list) } (map-get? owner-vault-ids { owner: owner })))
    (updated-list (unwrap-panic (as-max-len? (append (get vault-ids current) vault-id) u20)))
  )
    (map-set owner-vault-ids { owner: owner } { vault-ids: updated-list })
  )
)

;; ============================================================
;; Read-Only Functions
;; ============================================================

(define-read-only (get-name)
  (ok "SelfSovereign Synth")
)

(define-read-only (get-symbol)
  (ok "SVGN")
)

(define-read-only (get-decimals)
  (ok TOKEN-DECIMALS)
)

(define-read-only (get-total-supply)
  (ok (var-get total-supply))
)

(define-read-only (get-balance (account principal))
  (ok (ft-get-balance self-sovereign-synth account))
)

(define-read-only (get-price)
  (ok (var-get did-index-price))
)

(define-read-only (get-price-last-updated)
  (ok (var-get price-last-updated))
)

(define-read-only (get-oracle)
  (ok (var-get oracle-address))
)

(define-read-only (get-vault (vault-id uint))
  (map-get? vaults { vault-id: vault-id })
)

(define-read-only (get-vault-collateral-ratio (vault-id uint))
  (match (map-get? vaults { vault-id: vault-id })
    vault
      (ok (compute-collateral-ratio
            (get collateral vault)
            (get debt vault)
            (var-get did-index-price)))
    ERR-VAULT-NOT-FOUND
  )
)

(define-read-only (get-vault-accrued-fee (vault-id uint))
  (match (map-get? vaults { vault-id: vault-id })
    vault (ok (compute-accrued-fee (get debt vault) (get last-fee-block vault)))
    ERR-VAULT-NOT-FOUND
  )
)

(define-read-only (get-owner-vaults (owner principal))
  (default-to { vault-ids: (list) } (map-get? owner-vault-ids { owner: owner }))
)

(define-read-only (get-total-collateral)
  (ok (var-get total-collateral))
)

(define-read-only (get-protocol-fees)
  (ok (var-get protocol-fees-collected))
)

(define-read-only (is-operator (address principal))
  (default-to false (get active (map-get? authorized-operators { operator: address })))
)

(define-read-only (is-paused)
  (ok (var-get contract-paused))
)

(define-read-only (is-price-fresh)
  (ok (<= (- stacks-block-height (var-get price-last-updated)) ORACLE-STALENESS-LIMIT))
)

;; ============================================================
;; Oracle Functions
;; ============================================================

;; Update DID sector index price - callable by oracle, owner, or operator
(define-public (update-price (new-price uint))
  (begin
    (asserts! (> new-price u0) ERR-INVALID-PRICE)
    (asserts!
      (or
        (is-eq tx-sender (var-get oracle-address))
        (is-eq tx-sender CONTRACT-OWNER)
        (is-operator tx-sender))
      ERR-NOT-AUTHORIZED)
    (var-set did-index-price new-price)
    (var-set price-last-updated stacks-block-height)
    (print { event: "price-updated", price: new-price, block: stacks-block-height })
    (ok true)
  )
)

;; Set oracle address - only owner
(define-public (set-oracle (new-oracle principal))
  (begin
    (try! (assert-owner))
    (var-set oracle-address new-oracle)
    (print { event: "oracle-updated", oracle: new-oracle })
    (ok true)
  )
)

;; ============================================================
;; Admin Functions
;; ============================================================

;; Pause or unpause the contract
(define-public (set-paused (paused bool))
  (begin
    (asserts!
      (or (is-eq tx-sender CONTRACT-OWNER) (is-operator tx-sender))
      ERR-NOT-AUTHORIZED)
    (var-set contract-paused paused)
    (print { event: "pause-state-changed", paused: paused })
    (ok true)
  )
)

;; Grant or revoke operator privileges
(define-public (set-operator (operator principal) (active bool))
  (begin
    (try! (assert-owner))
    (map-set authorized-operators { operator: operator } { active: active })
    (print { event: "operator-updated", operator: operator, active: active })
    (ok true)
  )
)

;; Withdraw accumulated protocol fees (STX) to owner
(define-public (withdraw-fees (amount uint))
  (begin
    (try! (assert-owner))
    (asserts! (> amount u0) ERR-ZERO-AMOUNT)
    (asserts! (<= amount (var-get protocol-fees-collected)) ERR-INSUFFICIENT-BALANCE)
    (var-set protocol-fees-collected (- (var-get protocol-fees-collected) amount))
    (try! (as-contract (stx-transfer? amount tx-sender CONTRACT-OWNER)))
    (print { event: "fees-withdrawn", amount: amount, recipient: CONTRACT-OWNER })
    (ok true)
  )
)

;; ============================================================
;; Vault Management
;; ============================================================

;; Open a new vault: deposit STX collateral and mint synthetic tokens.
;; collateral-amount: micro-STX to lock
;; mint-amount: synthetic tokens to create (6 decimal precision)
(define-public (open-vault (collateral-amount uint) (mint-amount uint))
  (begin
    (try! (assert-not-paused))
    (asserts! (> collateral-amount u0) ERR-ZERO-AMOUNT)
    (asserts! (> mint-amount u0) ERR-ZERO-AMOUNT)
    (asserts!
      (<= (- stacks-block-height (var-get price-last-updated)) ORACLE-STALENESS-LIMIT)
      ERR-ORACLE-STALE)
    (asserts! (<= (+ (var-get total-supply) mint-amount) SUPPLY-CAP) ERR-EXCEEDS-SUPPLY-CAP)
    (let (
      (ratio (compute-collateral-ratio collateral-amount mint-amount (var-get did-index-price)))
    )
      (asserts! (>= ratio MIN-COLLATERAL-RATIO) ERR-UNDER-COLLATERALIZED)
      (try! (stx-transfer? collateral-amount tx-sender (as-contract tx-sender)))
      (try! (ft-mint? self-sovereign-synth mint-amount tx-sender))
      (let ((vault-id (var-get next-vault-id)))
        (map-set vaults
          { vault-id: vault-id }
          {
            owner: tx-sender,
            collateral: collateral-amount,
            debt: mint-amount,
            last-fee-block: stacks-block-height
          }
        )
        (add-vault-to-owner tx-sender vault-id)
        (var-set next-vault-id (+ vault-id u1))
        (var-set total-supply (+ (var-get total-supply) mint-amount))
        (var-set total-collateral (+ (var-get total-collateral) collateral-amount))
        (print {
          event: "vault-opened",
          vault-id: vault-id,
          owner: tx-sender,
          collateral: collateral-amount,
          debt: mint-amount,
          ratio: ratio
        })
        (ok vault-id)
      )
    )
  )
)

;; Deposit additional STX collateral into an existing vault
(define-public (deposit-collateral (vault-id uint) (amount uint))
  (begin
    (try! (assert-not-paused))
    (asserts! (> amount u0) ERR-ZERO-AMOUNT)
    (let (
      (vault (unwrap! (map-get? vaults { vault-id: vault-id }) ERR-VAULT-NOT-FOUND))
    )
      (asserts! (is-eq (get owner vault) tx-sender) ERR-NOT-AUTHORIZED)
      (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))
      (map-set vaults
        { vault-id: vault-id }
        (merge vault { collateral: (+ (get collateral vault) amount) })
      )
      (var-set total-collateral (+ (var-get total-collateral) amount))
      (print { event: "collateral-deposited", vault-id: vault-id, amount: amount })
      (ok true)
    )
  )
)

;; Withdraw STX collateral from a vault (must stay above MIN-COLLATERAL-RATIO)
(define-public (withdraw-collateral (vault-id uint) (amount uint))
  (begin
    (try! (assert-not-paused))
    (asserts! (> amount u0) ERR-ZERO-AMOUNT)
    (asserts!
      (<= (- stacks-block-height (var-get price-last-updated)) ORACLE-STALENESS-LIMIT)
      ERR-ORACLE-STALE)
    (let (
      (vault (unwrap! (map-get? vaults { vault-id: vault-id }) ERR-VAULT-NOT-FOUND))
    )
      (asserts! (is-eq (get owner vault) tx-sender) ERR-NOT-AUTHORIZED)
      (asserts! (>= (get collateral vault) amount) ERR-INSUFFICIENT-BALANCE)
      (let (
        (new-collateral (- (get collateral vault) amount))
        (ratio (compute-collateral-ratio new-collateral (get debt vault) (var-get did-index-price)))
      )
        (asserts! (>= ratio MIN-COLLATERAL-RATIO) ERR-UNDER-COLLATERALIZED)
        (map-set vaults
          { vault-id: vault-id }
          (merge vault { collateral: new-collateral })
        )
        (var-set total-collateral (- (var-get total-collateral) amount))
        (try! (as-contract (stx-transfer? amount tx-sender (get owner vault))))
        (print { event: "collateral-withdrawn", vault-id: vault-id, amount: amount })
        (ok true)
      )
    )
  )
)

;; Mint additional synthetic tokens against an existing vault
(define-public (mint-synth (vault-id uint) (amount uint))
  (begin
    (try! (assert-not-paused))
    (asserts! (> amount u0) ERR-ZERO-AMOUNT)
    (asserts!
      (<= (- stacks-block-height (var-get price-last-updated)) ORACLE-STALENESS-LIMIT)
      ERR-ORACLE-STALE)
    (asserts! (<= (+ (var-get total-supply) amount) SUPPLY-CAP) ERR-EXCEEDS-SUPPLY-CAP)
    (let (
      (vault (unwrap! (map-get? vaults { vault-id: vault-id }) ERR-VAULT-NOT-FOUND))
    )
      (asserts! (is-eq (get owner vault) tx-sender) ERR-NOT-AUTHORIZED)
      (let (
        (fee (compute-accrued-fee (get debt vault) (get last-fee-block vault)))
        (new-debt (+ (get debt vault) amount))
        (ratio (compute-collateral-ratio (get collateral vault) new-debt (var-get did-index-price)))
      )
        (asserts! (>= ratio MIN-COLLATERAL-RATIO) ERR-UNDER-COLLATERALIZED)
        (map-set vaults
          { vault-id: vault-id }
          (merge vault { debt: new-debt, last-fee-block: stacks-block-height })
        )
        (var-set protocol-fees-collected (+ (var-get protocol-fees-collected) fee))
        (var-set total-supply (+ (var-get total-supply) amount))
        (try! (ft-mint? self-sovereign-synth amount tx-sender))
        (print { event: "synth-minted", vault-id: vault-id, amount: amount, new-debt: new-debt })
        (ok true)
      )
    )
  )
)

;; Burn synthetic tokens to reduce vault debt
(define-public (burn-synth (vault-id uint) (amount uint))
  (begin
    (try! (assert-not-paused))
    (asserts! (> amount u0) ERR-ZERO-AMOUNT)
    (let (
      (vault (unwrap! (map-get? vaults { vault-id: vault-id }) ERR-VAULT-NOT-FOUND))
    )
      (asserts! (is-eq (get owner vault) tx-sender) ERR-NOT-AUTHORIZED)
      (asserts! (<= amount (get debt vault)) ERR-BURN-EXCEEDS-DEBT)
      (asserts! (>= (ft-get-balance self-sovereign-synth tx-sender) amount) ERR-INSUFFICIENT-BALANCE)
      (let (
        (fee (compute-accrued-fee (get debt vault) (get last-fee-block vault)))
        (new-debt (- (get debt vault) amount))
      )
        (map-set vaults
          { vault-id: vault-id }
          (merge vault { debt: new-debt, last-fee-block: stacks-block-height })
        )
        (var-set protocol-fees-collected (+ (var-get protocol-fees-collected) fee))
        (var-set total-supply (- (var-get total-supply) amount))
        (try! (ft-burn? self-sovereign-synth amount tx-sender))
        (print { event: "synth-burned", vault-id: vault-id, amount: amount, new-debt: new-debt })
        (ok true)
      )
    )
  )
)

;; Close a vault: burn all remaining debt and reclaim full collateral
(define-public (close-vault (vault-id uint))
  (begin
    (try! (assert-not-paused))
    (let (
      (vault (unwrap! (map-get? vaults { vault-id: vault-id }) ERR-VAULT-NOT-FOUND))
    )
      (asserts! (is-eq (get owner vault) tx-sender) ERR-NOT-AUTHORIZED)
      (let (
        (debt (get debt vault))
        (collateral (get collateral vault))
        (fee (compute-accrued-fee debt (get last-fee-block vault)))
      )
        (asserts! (>= (ft-get-balance self-sovereign-synth tx-sender) debt) ERR-INSUFFICIENT-BALANCE)
        (try! (ft-burn? self-sovereign-synth debt tx-sender))
        (try! (as-contract (stx-transfer? collateral tx-sender (get owner vault))))
        (var-set total-supply (- (var-get total-supply) debt))
        (var-set total-collateral (- (var-get total-collateral) collateral))
        (var-set protocol-fees-collected (+ (var-get protocol-fees-collected) fee))
        (map-delete vaults { vault-id: vault-id })
        (print { event: "vault-closed", vault-id: vault-id, owner: tx-sender })
        (ok true)
      )
    )
  )
)

;; ============================================================
;; Liquidation
;; ============================================================

;; Liquidate an undercollateralized vault.
;; Caller burns the vault debt and receives collateral plus a bonus.
(define-public (liquidate (vault-id uint))
  (begin
    (try! (assert-not-paused))
    (asserts!
      (<= (- stacks-block-height (var-get price-last-updated)) ORACLE-STALENESS-LIMIT)
      ERR-ORACLE-STALE)
    (let (
      (vault (unwrap! (map-get? vaults { vault-id: vault-id }) ERR-VAULT-NOT-FOUND))
      (price (var-get did-index-price))
    )
      (let (
        (ratio (compute-collateral-ratio (get collateral vault) (get debt vault) price))
      )
        (asserts! (< ratio LIQUIDATION-RATIO) ERR-LIQUIDATION-NOT-VALID)
        (let (
          (debt       (get debt vault))
          (collateral (get collateral vault))
          (fee        (compute-accrued-fee debt (get last-fee-block vault)))
          ;; Bonus is 10% of collateral
          (bonus      (/ (* collateral LIQUIDATION-BONUS) u10000))
          ;; Total reward capped at available collateral
          (reward     (if (> (+ collateral bonus) collateral) collateral (+ collateral bonus)))
          (leftover   (if (> collateral reward) (- collateral reward) u0))
        )
          (asserts! (>= (ft-get-balance self-sovereign-synth tx-sender) debt) ERR-INSUFFICIENT-BALANCE)
          (try! (ft-burn? self-sovereign-synth debt tx-sender))
          (try! (as-contract (stx-transfer? reward tx-sender tx-sender)))
          (if (> leftover u0)
            (try! (as-contract (stx-transfer? leftover tx-sender (get owner vault))))
            true
          )
          (var-set total-supply (- (var-get total-supply) debt))
          (var-set total-collateral (- (var-get total-collateral) collateral))
          (var-set protocol-fees-collected (+ (var-get protocol-fees-collected) fee))
          (map-delete vaults { vault-id: vault-id })
          (print {
            event: "vault-liquidated",
            vault-id: vault-id,
            liquidator: tx-sender,
            vault-owner: (get owner vault),
            debt-burned: debt,
            collateral-seized: reward,
            ratio-at-liquidation: ratio
          })
          (ok true)
        )
      )
    )
  )
)

;; ============================================================
;; Token Transfer (SIP-010 compatible)
;; ============================================================

;; Transfer synthetic tokens between principals
(define-public (transfer
    (amount uint)
    (sender principal)
    (recipient principal)
    (memo (optional (buff 34))))
  (begin
    (try! (assert-not-paused))
    (asserts! (> amount u0) ERR-ZERO-AMOUNT)
    (asserts! (is-eq tx-sender sender) ERR-NOT-AUTHORIZED)
    (try! (ft-transfer? self-sovereign-synth amount sender recipient))
    (match memo m (begin (print m) true) true)
    (print { event: "transfer", sender: sender, recipient: recipient, amount: amount })
    (ok true)
  )
)

;; ============================================================
;; Initialization
;; ============================================================

(begin
  (var-set price-last-updated stacks-block-height)
  (print { event: "contract-initialized", owner: CONTRACT-OWNER, block: stacks-block-height })
)
