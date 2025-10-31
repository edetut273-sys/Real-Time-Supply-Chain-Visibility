;; eta-forecasting.clar
;; Deterministic ETA computation using simple baselines and multipliers.
;; No cross-contract calls or traits.

(define-data-var owner principal tx-sender)

(define-constant ERR_UNAUTHORIZED (err u100))
(define-constant ERR_INVALID (err u101))
(define-constant ERR_MISSING_BASELINE (err u102))

;; corridor-id => baseline speed (mps)
(define-map baselines { corridor-id: uint } { mps: uint })

;; shipment-id => override speed (mps)
(define-map overrides { shipment-id: uint } { mps: uint })

;; global multipliers, basis points (bps)
(define-data-var weather-bps uint u10000)     ;; 1.00x
(define-data-var exception-bps uint u10000)   ;; 1.00x

(define-private (is-owner (who principal)) (is-eq who (var-get owner)))
(define-private (assert-owner) (if (is-owner tx-sender) (ok true) ERR_UNAUTHORIZED))

(define-public (set-corridor-baseline (corridor-id uint) (mps uint))
  (begin
    (try! (assert-owner))
(asserts! (and (not (is-eq mps u0)) (<= mps u100000)) ERR_INVALID)
    (map-set baselines { corridor-id: corridor-id } { mps: mps })
    (ok true)
  )
)

(define-public (set-weather-mult (mult-bps uint))
  (begin
    (try! (assert-owner))
(asserts! (and (>= mult-bps u5000) (<= mult-bps u20000)) ERR_INVALID)
    (var-set weather-bps mult-bps)
    (ok true)
  )
)

(define-public (set-exception-mult (mult-bps uint))
  (begin
    (try! (assert-owner))
(asserts! (and (>= mult-bps u5000) (<= mult-bps u20000)) ERR_INVALID)
    (var-set exception-bps mult-bps)
    (ok true)
  )
)

(define-public (set-shipment-override (shipment-id uint) (mps uint))
  (begin
    (try! (assert-owner))
(asserts! (and (not (is-eq mps u0)) (<= mps u100000)) ERR_INVALID)
    (map-set overrides { shipment-id: shipment-id } { mps: mps })
    (ok true)
  )
)

(define-public (clear-shipment-override (shipment-id uint))
  (begin
    (try! (assert-owner))
    (map-delete overrides { shipment-id: shipment-id })
    (ok true)
  )
)

(define-read-only (get-baseline (corridor-id uint))
  (map-get? baselines { corridor-id: corridor-id })
)

(define-read-only (get-override (shipment-id uint))
  (map-get? overrides { shipment-id: shipment-id })
)

(define-read-only (get-multipliers)
  { weather-bps: (var-get weather-bps), exception-bps: (var-get exception-bps) }
)

;; Compute effective speed in mps after applying bps multipliers with floor rounding,
;; minimum of 1 mps if any baseline exists.
(define-read-only (effective-mps (base-mps uint))
  (let
    (
      (w (var-get weather-bps))
      (e (var-get exception-bps))
      (m1 (/ (* base-mps w) u10000))
      (m2 (/ (* m1 e) u10000))
    )
    (if (is-eq m2 u0) u1 m2)
  )
)

;; Estimate ETA in seconds for a given distance (meters), corridor id, and shipment id.
;; If a shipment override exists, it takes precedence; otherwise the corridor baseline is used.
(define-read-only (estimate-eta (distance-m uint) (corridor-id uint) (shipment-id uint))
  (let
    (
      (mps
        (match (map-get? overrides { shipment-id: shipment-id })
          ovr (get mps ovr)
          (match (map-get? baselines { corridor-id: corridor-id })
            bl (get mps bl)
            u0)))
    )
    (if (is-eq mps u0)
        u0
        (let ((eff (effective-mps mps)))
          ;; ceil(distance / eff) = (distance + eff - 1) / eff
          (/ (+ distance-m (- eff u1)) eff)
        )
    )
)
)
