;; outage-duration-oracle.clar
;; Feeder-level SAIDI/SAIFI-style metrics from telemetry
;; Tracks power grid outage duration and frequency data

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-invalid-feeder (err u101))
(define-constant err-invalid-value (err u102))
(define-constant err-not-authorized (err u103))
(define-constant err-feeder-not-found (err u104))
(define-constant err-no-data (err u105))

;; Data Variables
(define-data-var oracle-authorized principal contract-owner)
(define-data-var min-outage-threshold uint u60) ;; minimum 60 minutes
(define-data-var max-outage-duration uint u43200) ;; max 30 days in minutes

;; Data Maps
;; Store SAIDI (System Average Interruption Duration Index) per feeder
(define-map feeder-saidi-metrics
  { feeder-id: (string-ascii 64) }
  {
    total-customer-minutes: uint,
    total-customers: uint,
    saidi-value: uint,
    last-updated: uint,
    active: bool
  }
)

;; Store SAIFI (System Average Interruption Frequency Index) per feeder
(define-map feeder-saifi-metrics
  { feeder-id: (string-ascii 64) }
  {
    total-interruptions: uint,
    total-customers: uint,
    saifi-value: uint,
    last-updated: uint,
    active: bool
  }
)

;; Track individual outage events
(define-map outage-events
  { feeder-id: (string-ascii 64), event-id: uint }
  {
    start-time: uint,
    end-time: uint,
    duration-minutes: uint,
    customers-affected: uint,
    cause-code: uint,
    severity-level: uint
  }
)

;; Counter for event IDs per feeder
(define-map feeder-event-counter
  { feeder-id: (string-ascii 64) }
  { count: uint }
)

;; Read-only functions

(define-read-only (get-saidi-metrics (feeder-id (string-ascii 64)))
  (ok (map-get? feeder-saidi-metrics { feeder-id: feeder-id }))
)

(define-read-only (get-saifi-metrics (feeder-id (string-ascii 64)))
  (ok (map-get? feeder-saifi-metrics { feeder-id: feeder-id }))
)

(define-read-only (get-outage-event (feeder-id (string-ascii 64)) (event-id uint))
  (ok (map-get? outage-events { feeder-id: feeder-id, event-id: event-id }))
)

(define-read-only (get-event-count (feeder-id (string-ascii 64)))
  (ok (default-to { count: u0 } (map-get? feeder-event-counter { feeder-id: feeder-id })))
)

(define-read-only (calculate-saidi (total-customer-minutes uint) (total-customers uint))
  (if (> total-customers u0)
    (ok (/ total-customer-minutes total-customers))
    (err err-invalid-value)
  )
)

(define-read-only (calculate-saifi (total-interruptions uint) (total-customers uint))
  (if (> total-customers u0)
    (ok (/ (* total-interruptions u1000) total-customers)) ;; multiply by 1000 for precision
    (err err-invalid-value)
  )
)

(define-read-only (get-authorized-oracle)
  (ok (var-get oracle-authorized))
)

(define-read-only (is-feeder-active (feeder-id (string-ascii 64)))
  (match (map-get? feeder-saidi-metrics { feeder-id: feeder-id })
    metrics (ok (get active metrics))
    (ok false)
  )
)

;; Public functions

(define-public (initialize-feeder (feeder-id (string-ascii 64)) (total-customers uint))
  (begin
    (asserts! (is-eq tx-sender (var-get oracle-authorized)) err-not-authorized)
    (asserts! (> total-customers u0) err-invalid-value)
    
    (map-set feeder-saidi-metrics
      { feeder-id: feeder-id }
      {
        total-customer-minutes: u0,
        total-customers: total-customers,
        saidi-value: u0,
        last-updated: stacks-block-height,
        active: true
      }
    )
    
    (map-set feeder-saifi-metrics
      { feeder-id: feeder-id }
      {
        total-interruptions: u0,
        total-customers: total-customers,
        saifi-value: u0,
        last-updated: stacks-block-height,
        active: true
      }
    )
    
    (map-set feeder-event-counter
      { feeder-id: feeder-id }
      { count: u0 }
    )
    
    (ok true)
  )
)

(define-public (record-outage-event 
    (feeder-id (string-ascii 64))
    (start-time uint)
    (end-time uint)
    (customers-affected uint)
    (cause-code uint)
    (severity-level uint)
  )
  (let
    (
      (duration (- end-time start-time))
      (event-counter (default-to { count: u0 } (map-get? feeder-event-counter { feeder-id: feeder-id })))
      (new-event-id (+ (get count event-counter) u1))
    )
    (asserts! (is-eq tx-sender (var-get oracle-authorized)) err-not-authorized)
    (asserts! (> end-time start-time) err-invalid-value)
    (asserts! (> customers-affected u0) err-invalid-value)
    (asserts! (>= duration (var-get min-outage-threshold)) err-invalid-value)
    
    ;; Record the event
    (map-set outage-events
      { feeder-id: feeder-id, event-id: new-event-id }
      {
        start-time: start-time,
        end-time: end-time,
        duration-minutes: duration,
        customers-affected: customers-affected,
        cause-code: cause-code,
        severity-level: severity-level
      }
    )
    
    ;; Update event counter
    (map-set feeder-event-counter
      { feeder-id: feeder-id }
      { count: new-event-id }
    )
    
    ;; Update metrics
    (try! (update-saidi-metrics feeder-id duration customers-affected))
    (try! (update-saifi-metrics feeder-id))
    
    (ok new-event-id)
  )
)

(define-public (update-saidi-metrics (feeder-id (string-ascii 64)) (duration uint) (customers-affected uint))
  (let
    (
      (current-metrics (unwrap! (map-get? feeder-saidi-metrics { feeder-id: feeder-id }) err-feeder-not-found))
      (customer-minutes (* duration customers-affected))
      (new-total-minutes (+ (get total-customer-minutes current-metrics) customer-minutes))
      (total-customers (get total-customers current-metrics))
      (new-saidi (/ new-total-minutes total-customers))
    )
    (asserts! (is-eq tx-sender (var-get oracle-authorized)) err-not-authorized)
    
    (map-set feeder-saidi-metrics
      { feeder-id: feeder-id }
      (merge current-metrics {
        total-customer-minutes: new-total-minutes,
        saidi-value: new-saidi,
        last-updated: stacks-block-height
      })
    )
    
    (ok new-saidi)
  )
)

(define-public (update-saifi-metrics (feeder-id (string-ascii 64)))
  (let
    (
      (current-metrics (unwrap! (map-get? feeder-saifi-metrics { feeder-id: feeder-id }) err-feeder-not-found))
      (new-interruptions (+ (get total-interruptions current-metrics) u1))
      (total-customers (get total-customers current-metrics))
      (new-saifi (/ (* new-interruptions u1000) total-customers))
    )
    (asserts! (is-eq tx-sender (var-get oracle-authorized)) err-not-authorized)
    
    (map-set feeder-saifi-metrics
      { feeder-id: feeder-id }
      (merge current-metrics {
        total-interruptions: new-interruptions,
        saifi-value: new-saifi,
        last-updated: stacks-block-height
      })
    )
    
    (ok new-saifi)
  )
)

(define-public (set-feeder-status (feeder-id (string-ascii 64)) (active bool))
  (let
    (
      (saidi-metrics (unwrap! (map-get? feeder-saidi-metrics { feeder-id: feeder-id }) err-feeder-not-found))
      (saifi-metrics (unwrap! (map-get? feeder-saifi-metrics { feeder-id: feeder-id }) err-feeder-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    (map-set feeder-saidi-metrics
      { feeder-id: feeder-id }
      (merge saidi-metrics { active: active })
    )
    
    (map-set feeder-saifi-metrics
      { feeder-id: feeder-id }
      (merge saifi-metrics { active: active })
    )
    
    (ok true)
  )
)

(define-public (set-authorized-oracle (new-oracle principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (var-set oracle-authorized new-oracle)
    (ok true)
  )
)

(define-public (update-thresholds (min-threshold uint) (max-duration uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (< min-threshold max-duration) err-invalid-value)
    (var-set min-outage-threshold min-threshold)
    (var-set max-outage-duration max-duration)
    (ok true)
  )
)

;; title: outage-duration-oracle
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

