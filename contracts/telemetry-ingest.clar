;; telemetry-ingest.clar
;; Shipment telemetry ingestion and querying without cross-contract calls.
;; Coordinates are fixed-point microdegrees (1e-6 deg) stored as int.
;; Speed is meters per second (uint). Heading is integer degrees (-180..180).

(define-data-var owner principal tx-sender)

(define-constant ERR_UNAUTHORIZED (err u100))
(define-constant ERR_NOT_FOUND (err u101))
(define-constant ERR_EXISTS (err u102))
(define-constant ERR_INVALID (err u103))

;; Device metadata
;; - submitter: principal allowed to push telemetry (besides owner)
;; - max-events: max items retained per device (u0 means unlimited)
;; - count: number of retained events (capped at max-events if > 0)
;; - next-seq: next sequence number to assign
(define-map devices
  { device-id: uint }
  { submitter: principal, max-events: uint, count: uint, next-seq: uint }
)

;; Telemetry events keyed by (device-id, seq)
(define-map events
  { device-id: uint, seq: uint }
  { lat: int, lon: int, speed: uint, heading: int, ts: uint }
)

;; Helpers
(define-private (is-owner (who principal))
  (is-eq who (var-get owner))
)

(define-private (assert-owner)
  (if (is-owner tx-sender)
      (ok true)
      ERR_UNAUTHORIZED))


;; Admin: register a device with an authorized submitter and retention cap.
(define-public (register-device (device-id uint) (submitter principal))
  (begin
    (try! (assert-owner))
    (asserts! (is-none (map-get? devices { device-id: device-id })) ERR_EXISTS)
    (map-set devices { device-id: device-id }
      {
        submitter: submitter,
        max-events: u1000,   ;; sensible default cap
        count: u0,
        next-seq: u0
      })
    (ok true)
  )
)

;; Admin: revoke a device (prevent new submissions). Keeps existing events.
(define-public (revoke-device (device-id uint))
  (begin
    (try! (assert-owner))
(match (map-get? devices { device-id: device-id })
      meta (begin (map-delete devices { device-id: device-id }) (ok true))
      ERR_NOT_FOUND
    )
  )
)

;; Admin: set per-device retention cap (0 = unlimited). Max 10_000 to bound costs.
(define-public (set-retention (device-id uint) (max-events uint))
  (begin
    (try! (assert-owner))
    (asserts! (<= max-events u10000) ERR_INVALID)
(match (map-get? devices { device-id: device-id })
      meta
        (let
          (
            (submitter (get submitter meta))
            (count (get count meta))
            (next-seq (get next-seq meta))
            (new-count (if (and (> max-events u0) (> count max-events)) max-events count))
          )
          (begin
            (map-set devices { device-id: device-id }
              { submitter: submitter, max-events: max-events, count: new-count, next-seq: next-seq })
            (ok true)
          )
        )
      ERR_NOT_FOUND
    )
  )
)

;; Submit a telemetry event. Authorized for owner or device submitter.
;; Trimming strategy: if max-events > 0 and count >= max, delete event at seq = next-seq - max
(define-public (submit-event
  (device-id uint)
  (lat int)
  (lon int)
  (speed uint)
  (heading int)
  (ts uint)
)
  (let
    (
      (meta (default-to { submitter: tx-sender, max-events: u0, count: u0, next-seq: u0 } (map-get? devices { device-id: device-id })))
    )
    (begin
      ;; require device exists
      (asserts! (is-some (map-get? devices { device-id: device-id })) ERR_NOT_FOUND)
      ;; auth check
      (asserts! (or (is-owner tx-sender) (is-eq tx-sender (get submitter meta))) ERR_UNAUTHORIZED)
      ;; basic validation
      (asserts! (and (>= lat -90000000) (<= lat 90000000)) ERR_INVALID)
      (asserts! (and (>= lon -180000000) (<= lon 180000000)) ERR_INVALID)
      (asserts! (and (>= heading -180) (<= heading 180)) ERR_INVALID)

      (let
        (
          (seq (get next-seq meta))
          (max (get max-events meta))
          (count (get count meta))
        )
        (begin
          ;; write event
          (map-set events { device-id: device-id, seq: seq }
            { lat: lat, lon: lon, speed: speed, heading: heading, ts: ts })

          ;; trim if needed (delete the oldest one beyond cap)
(if (and (> max u0) (>= count max))
            (let ((old-seq (- (+ seq u1) max)))
              (map-delete events { device-id: device-id, seq: old-seq })
            )
            true
          )

          ;; update device counters
          (let
            (
              (new-count (if (and (> max u0) (>= count max)) max (+ count u1)))
              (new-next (+ seq u1))
            )
            (begin
              (map-set devices { device-id: device-id }
                {
                  submitter: (get submitter meta),
                  max-events: max,
                  count: new-count,
                  next-seq: new-next
                })
              (ok seq)
            )
          )
        )
      )
    )
  )
)

;; Read-only helpers
(define-read-only (get-device (device-id uint))
  (map-get? devices { device-id: device-id })
)

(define-read-only (get-count (device-id uint))
(match (map-get? devices { device-id: device-id })
    meta (get count meta)
    u0)
)

(define-read-only (get-event (device-id uint) (seq uint))
  (map-get? events { device-id: device-id, seq: seq })
)

(define-read-only (get-latest (device-id uint))
(match (map-get? devices { device-id: device-id })
    meta (let ((next (get next-seq meta)))
           (if (is-eq next u0)
               none
               (map-get? events { device-id: device-id, seq: (- next u1) })))
    none)
)
