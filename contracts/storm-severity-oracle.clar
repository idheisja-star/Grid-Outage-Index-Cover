;; storm-severity-oracle.clar
;; Wind, ice accretion, and lightning composite index
;; Tracks severe weather metrics that impact grid infrastructure

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u200))
(define-constant err-invalid-region (err u201))
(define-constant err-invalid-value (err u202))
(define-constant err-not-authorized (err u203))
(define-constant err-region-not-found (err u204))
(define-constant err-composite-calc-failed (err u205))

;; Weather severity thresholds
(define-constant wind-threshold-mph u50) ;; 50 mph
(define-constant ice-threshold-inches u25) ;; 0.25 inches (stored as u25 for precision)
(define-constant lightning-threshold-strikes u10) ;; 10 strikes per sq mile

;; Data Variables
(define-data-var oracle-authorized principal contract-owner)
(define-data-var composite-weight-wind uint u40) ;; 40% weight
(define-data-var composite-weight-ice uint u35) ;; 35% weight
(define-data-var composite-weight-lightning uint u25) ;; 25% weight

;; Data Maps
;; Store wind speed data by region and timestamp
(define-map wind-speed-data
  { region-id: (string-ascii 64), timestamp: uint }
  {
    max-wind-speed-mph: uint,
    avg-wind-speed-mph: uint,
    gust-speed-mph: uint,
    duration-minutes: uint,
    severity-score: uint
  }
)

;; Store ice accretion data
(define-map ice-accretion-data
  { region-id: (string-ascii 64), timestamp: uint }
  {
    ice-thickness-hundredths: uint, ;; stored in hundredths of inch
    freezing-rain-duration: uint,
    temperature-fahrenheit: uint,
    severity-score: uint
  }
)

;; Store lightning activity data
(define-map lightning-activity-data
  { region-id: (string-ascii 64), timestamp: uint }
  {
    total-strikes: uint,
    cloud-to-ground-strikes: uint,
    strike-density-per-sqmi: uint,
    peak-current-ka: uint,
    severity-score: uint
  }
)

;; Composite storm severity index per region
(define-map storm-composite-index
  { region-id: (string-ascii 64), timestamp: uint }
  {
    wind-score: uint,
    ice-score: uint,
    lightning-score: uint,
    composite-score: uint,
    alert-level: uint,
    last-updated: uint
  }
)

;; Region configuration
(define-map region-config
  { region-id: (string-ascii 64) }
  {
    name: (string-ascii 128),
    active: bool,
    alert-threshold: uint,
    critical-threshold: uint
  }
)

;; Read-only functions

(define-read-only (get-wind-data (region-id (string-ascii 64)) (timestamp uint))
  (ok (map-get? wind-speed-data { region-id: region-id, timestamp: timestamp }))
)

(define-read-only (get-ice-data (region-id (string-ascii 64)) (timestamp uint))
  (ok (map-get? ice-accretion-data { region-id: region-id, timestamp: timestamp }))
)

(define-read-only (get-lightning-data (region-id (string-ascii 64)) (timestamp uint))
  (ok (map-get? lightning-activity-data { region-id: region-id, timestamp: timestamp }))
)

(define-read-only (get-composite-index (region-id (string-ascii 64)) (timestamp uint))
  (ok (map-get? storm-composite-index { region-id: region-id, timestamp: timestamp }))
)

(define-read-only (get-region-config (region-id (string-ascii 64)))
  (ok (map-get? region-config { region-id: region-id }))
)

(define-read-only (calculate-wind-severity (wind-speed uint))
  (if (<= wind-speed wind-threshold-mph)
    (ok u0)
    (ok (/ (* (- wind-speed wind-threshold-mph) u100) u50)) ;; scale: 0-100
  )
)

(define-read-only (calculate-ice-severity (ice-thickness uint))
  (if (<= ice-thickness ice-threshold-inches)
    (ok u0)
    (ok (/ (* (- ice-thickness ice-threshold-inches) u100) u50))
  )
)

(define-read-only (calculate-lightning-severity (strike-density uint))
  (if (<= strike-density lightning-threshold-strikes)
    (ok u0)
    (ok (/ (* (- strike-density lightning-threshold-strikes) u100) u20))
  )
)

(define-read-only (get-authorized-oracle)
  (ok (var-get oracle-authorized))
)

;; Public functions

(define-public (register-region 
    (region-id (string-ascii 64))
    (name (string-ascii 128))
    (alert-threshold uint)
    (critical-threshold uint)
  )
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (< alert-threshold critical-threshold) err-invalid-value)
    
    (map-set region-config
      { region-id: region-id }
      {
        name: name,
        active: true,
        alert-threshold: alert-threshold,
        critical-threshold: critical-threshold
      }
    )
    
    (ok true)
  )
)

(define-public (record-wind-event
    (region-id (string-ascii 64))
    (timestamp uint)
    (max-wind-speed uint)
    (avg-wind-speed uint)
    (gust-speed uint)
    (duration uint)
  )
  (let
    (
      (severity (unwrap! (calculate-wind-severity max-wind-speed) err-composite-calc-failed))
    )
    (asserts! (is-eq tx-sender (var-get oracle-authorized)) err-not-authorized)
    (asserts! (> max-wind-speed u0) err-invalid-value)
    
    (map-set wind-speed-data
      { region-id: region-id, timestamp: timestamp }
      {
        max-wind-speed-mph: max-wind-speed,
        avg-wind-speed-mph: avg-wind-speed,
        gust-speed-mph: gust-speed,
        duration-minutes: duration,
        severity-score: severity
      }
    )
    
    (ok severity)
  )
)

(define-public (record-ice-event
    (region-id (string-ascii 64))
    (timestamp uint)
    (ice-thickness uint)
    (duration uint)
    (temperature uint)
  )
  (let
    (
      (severity (unwrap! (calculate-ice-severity ice-thickness) err-composite-calc-failed))
    )
    (asserts! (is-eq tx-sender (var-get oracle-authorized)) err-not-authorized)
    (asserts! (> ice-thickness u0) err-invalid-value)
    
    (map-set ice-accretion-data
      { region-id: region-id, timestamp: timestamp }
      {
        ice-thickness-hundredths: ice-thickness,
        freezing-rain-duration: duration,
        temperature-fahrenheit: temperature,
        severity-score: severity
      }
    )
    
    (ok severity)
  )
)

(define-public (record-lightning-event
    (region-id (string-ascii 64))
    (timestamp uint)
    (total-strikes uint)
    (cg-strikes uint)
    (strike-density uint)
    (peak-current uint)
  )
  (let
    (
      (severity (unwrap! (calculate-lightning-severity strike-density) err-composite-calc-failed))
    )
    (asserts! (is-eq tx-sender (var-get oracle-authorized)) err-not-authorized)
    (asserts! (> total-strikes u0) err-invalid-value)
    
    (map-set lightning-activity-data
      { region-id: region-id, timestamp: timestamp }
      {
        total-strikes: total-strikes,
        cloud-to-ground-strikes: cg-strikes,
        strike-density-per-sqmi: strike-density,
        peak-current-ka: peak-current,
        severity-score: severity
      }
    )
    
    (ok severity)
  )
)

(define-public (calculate-composite-index
    (region-id (string-ascii 64))
    (timestamp uint)
    (wind-score uint)
    (ice-score uint)
    (lightning-score uint)
  )
  (let
    (
      (weighted-wind (/ (* wind-score (var-get composite-weight-wind)) u100))
      (weighted-ice (/ (* ice-score (var-get composite-weight-ice)) u100))
      (weighted-lightning (/ (* lightning-score (var-get composite-weight-lightning)) u100))
      (composite (+ (+ weighted-wind weighted-ice) weighted-lightning))
      (region-cfg (unwrap! (map-get? region-config { region-id: region-id }) err-region-not-found))
      (alert-level (if (>= composite (get critical-threshold region-cfg))
                      u3
                      (if (>= composite (get alert-threshold region-cfg))
                        u2
                        u1)))
    )
    (asserts! (is-eq tx-sender (var-get oracle-authorized)) err-not-authorized)
    
    (map-set storm-composite-index
      { region-id: region-id, timestamp: timestamp }
      {
        wind-score: wind-score,
        ice-score: ice-score,
        lightning-score: lightning-score,
        composite-score: composite,
        alert-level: alert-level,
        last-updated: stacks-block-height
      }
    )
    
    (ok composite)
  )
)

(define-public (set-region-status (region-id (string-ascii 64)) (active bool))
  (let
    (
      (region (unwrap! (map-get? region-config { region-id: region-id }) err-region-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    (map-set region-config
      { region-id: region-id }
      (merge region { active: active })
    )
    
    (ok true)
  )
)

(define-public (update-composite-weights (wind uint) (ice uint) (lightning uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (is-eq (+ (+ wind ice) lightning) u100) err-invalid-value)
    
    (var-set composite-weight-wind wind)
    (var-set composite-weight-ice ice)
    (var-set composite-weight-lightning lightning)
    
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

;; title: storm-severity-oracle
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

