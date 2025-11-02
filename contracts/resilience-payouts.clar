;; resilience-payouts.clar
;; Payouts to fund rapid response when indices exceed caps
;; Automated parametric insurance execution based on oracle data

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u300))
(define-constant err-policy-not-found (err u301))
(define-constant err-insufficient-funds (err u302))
(define-constant err-invalid-amount (err u303))
(define-constant err-not-authorized (err u304))
(define-constant err-policy-inactive (err u305))
(define-constant err-threshold-not-met (err u306))
(define-constant err-already-claimed (err u307))
(define-constant err-claim-expired (err u308))
(define-constant err-invalid-policy (err u309))

;; Data Variables
(define-data-var payout-administrator principal contract-owner)
(define-data-var total-policies-issued uint u0)
(define-data-var total-payouts-made uint u0)
(define-data-var total-payout-amount uint u0)
(define-data-var claim-window-blocks uint u1440) ;; ~10 days assuming 10 min blocks

;; Data Maps
;; Policy holders and their coverage details
(define-map coverage-policies
  { policy-id: uint }
  {
    policy-holder: principal,
    coverage-amount: uint,
    premium-paid: uint,
    outage-threshold-minutes: uint,
    storm-severity-threshold: uint,
    region-id: (string-ascii 64),
    feeder-id: (string-ascii 64),
    active: bool,
    start-block: uint,
    end-block: uint
  }
)

;; Track payout claims
(define-map payout-claims
  { policy-id: uint, claim-id: uint }
  {
    claim-amount: uint,
    outage-duration: uint,
    storm-severity: uint,
    claimed-at-block: uint,
    claimant: principal,
    processed: bool,
    approved: bool
  }
)

;; Counter for claims per policy
(define-map policy-claim-counter
  { policy-id: uint }
  { count: uint }
)

;; Track contract balance pool
(define-map balance-pool
  { pool-id: uint }
  { balance: uint }
)

;; Policy holder index for lookups
(define-map holder-policies
  { holder: principal }
  { policy-ids: (list 50 uint) }
)

;; Automatic trigger thresholds
(define-map auto-trigger-config
  { policy-id: uint }
  {
    auto-payout-enabled: bool,
    max-payout-per-event: uint,
    cooldown-blocks: uint,
    last-payout-block: uint
  }
)

;; Read-only functions

(define-read-only (get-policy (policy-id uint))
  (ok (map-get? coverage-policies { policy-id: policy-id }))
)

(define-read-only (get-claim (policy-id uint) (claim-id uint))
  (ok (map-get? payout-claims { policy-id: policy-id, claim-id: claim-id }))
)

(define-read-only (get-policy-claims-count (policy-id uint))
  (ok (default-to { count: u0 } (map-get? policy-claim-counter { policy-id: policy-id })))
)

(define-read-only (get-holder-policies (holder principal))
  (ok (map-get? holder-policies { holder: holder }))
)

(define-read-only (get-auto-trigger-config (policy-id uint))
  (ok (map-get? auto-trigger-config { policy-id: policy-id }))
)

(define-read-only (calculate-payout-amount (coverage-amount uint) (actual-duration uint) (threshold uint))
  (if (<= actual-duration threshold)
    (ok u0)
    (let
      (
        (excess-duration (- actual-duration threshold))
        (payout-ratio (/ (* excess-duration u100) threshold))
        (capped-ratio (if (> payout-ratio u100) u100 payout-ratio))
      )
      (ok (/ (* coverage-amount capped-ratio) u100))
    )
  )
)

(define-read-only (is-policy-active (policy-id uint))
  (match (map-get? coverage-policies { policy-id: policy-id })
    policy (ok (and (get active policy) 
                    (>= stacks-block-height (get start-block policy))
                    (<= stacks-block-height (get end-block policy))))
    (ok false)
  )
)

(define-read-only (get-contract-stats)
  (ok {
    total-policies: (var-get total-policies-issued),
    total-payouts: (var-get total-payouts-made),
    total-amount: (var-get total-payout-amount)
  })
)

;; Public functions

(define-public (create-policy
    (policy-holder principal)
    (coverage-amount uint)
    (premium-paid uint)
    (outage-threshold uint)
    (storm-threshold uint)
    (region-id (string-ascii 64))
    (feeder-id (string-ascii 64))
    (duration-blocks uint)
  )
  (let
    (
      (new-policy-id (+ (var-get total-policies-issued) u1))
      (current-policies (default-to { policy-ids: (list) } (map-get? holder-policies { holder: policy-holder })))
    )
    (asserts! (is-eq tx-sender (var-get payout-administrator)) err-not-authorized)
    (asserts! (> coverage-amount u0) err-invalid-amount)
    (asserts! (> premium-paid u0) err-invalid-amount)
    
    (map-set coverage-policies
      { policy-id: new-policy-id }
      {
        policy-holder: policy-holder,
        coverage-amount: coverage-amount,
        premium-paid: premium-paid,
        outage-threshold-minutes: outage-threshold,
        storm-severity-threshold: storm-threshold,
        region-id: region-id,
        feeder-id: feeder-id,
        active: true,
        start-block: stacks-block-height,
        end-block: (+ stacks-block-height duration-blocks)
      }
    )
    
    (map-set policy-claim-counter
      { policy-id: new-policy-id }
      { count: u0 }
    )
    
    (var-set total-policies-issued new-policy-id)
    
    (ok new-policy-id)
  )
)

(define-public (submit-claim
    (policy-id uint)
    (outage-duration uint)
    (storm-severity uint)
  )
  (let
    (
      (policy (unwrap! (map-get? coverage-policies { policy-id: policy-id }) err-policy-not-found))
      (claim-counter (default-to { count: u0 } (map-get? policy-claim-counter { policy-id: policy-id })))
      (new-claim-id (+ (get count claim-counter) u1))
      (payout-amount (unwrap! (calculate-payout-amount 
                                (get coverage-amount policy)
                                outage-duration
                                (get outage-threshold-minutes policy)) 
                              err-invalid-amount))
    )
    (asserts! (is-eq tx-sender (get policy-holder policy)) err-not-authorized)
    (asserts! (get active policy) err-policy-inactive)
    (asserts! (>= stacks-block-height (get start-block policy)) err-claim-expired)
    (asserts! (<= stacks-block-height (+ (get end-block policy) (var-get claim-window-blocks))) err-claim-expired)
    (asserts! (>= outage-duration (get outage-threshold-minutes policy)) err-threshold-not-met)
    
    (map-set payout-claims
      { policy-id: policy-id, claim-id: new-claim-id }
      {
        claim-amount: payout-amount,
        outage-duration: outage-duration,
        storm-severity: storm-severity,
        claimed-at-block: stacks-block-height,
        claimant: tx-sender,
        processed: false,
        approved: false
      }
    )
    
    (map-set policy-claim-counter
      { policy-id: policy-id }
      { count: new-claim-id }
    )
    
    (ok new-claim-id)
  )
)

(define-public (process-claim (policy-id uint) (claim-id uint) (approve bool))
  (let
    (
      (claim (unwrap! (map-get? payout-claims { policy-id: policy-id, claim-id: claim-id }) err-policy-not-found))
      (policy (unwrap! (map-get? coverage-policies { policy-id: policy-id }) err-policy-not-found))
    )
    (asserts! (is-eq tx-sender (var-get payout-administrator)) err-not-authorized)
    (asserts! (not (get processed claim)) err-already-claimed)
    
    (map-set payout-claims
      { policy-id: policy-id, claim-id: claim-id }
      (merge claim {
        processed: true,
        approved: approve
      })
    )
    
    (if approve
      (begin
        (try! (execute-payout policy-id (get claimant claim) (get claim-amount claim)))
        (ok true)
      )
      (ok false)
    )
  )
)

(define-public (execute-payout (policy-id uint) (recipient principal) (amount uint))
  (let
    (
      (policy (unwrap! (map-get? coverage-policies { policy-id: policy-id }) err-policy-not-found))
    )
    (asserts! (is-eq tx-sender (var-get payout-administrator)) err-not-authorized)
    (asserts! (> amount u0) err-invalid-amount)
    
    ;; In production, this would transfer STX tokens
    ;; For now, we just update statistics
    (var-set total-payouts-made (+ (var-get total-payouts-made) u1))
    (var-set total-payout-amount (+ (var-get total-payout-amount) amount))
    
    (ok amount)
  )
)

(define-public (configure-auto-trigger
    (policy-id uint)
    (enabled bool)
    (max-payout uint)
    (cooldown uint)
  )
  (let
    (
      (policy (unwrap! (map-get? coverage-policies { policy-id: policy-id }) err-policy-not-found))
    )
    (asserts! (is-eq tx-sender (get policy-holder policy)) err-not-authorized)
    
    (map-set auto-trigger-config
      { policy-id: policy-id }
      {
        auto-payout-enabled: enabled,
        max-payout-per-event: max-payout,
        cooldown-blocks: cooldown,
        last-payout-block: u0
      }
    )
    
    (ok true)
  )
)

(define-public (deactivate-policy (policy-id uint))
  (let
    (
      (policy (unwrap! (map-get? coverage-policies { policy-id: policy-id }) err-policy-not-found))
    )
    (asserts! (or (is-eq tx-sender (get policy-holder policy))
                  (is-eq tx-sender contract-owner)) err-not-authorized)
    
    (map-set coverage-policies
      { policy-id: policy-id }
      (merge policy { active: false })
    )
    
    (ok true)
  )
)

(define-public (set-payout-administrator (new-admin principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (var-set payout-administrator new-admin)
    (ok true)
  )
)

(define-public (update-claim-window (new-window uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (var-set claim-window-blocks new-window)
    (ok true)
  )
)

;; title: resilience-payouts
;; version:
;; summary:
;; description:

;; traits
;;

;; token definitions
;;

;; constants
;;

;; data vars
;;

;; data maps
;;

;; public functions
;;

;; read only functions
;;

;; private functions
;;

