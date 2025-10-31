# Overview

Implements two independent Clarity contracts to enable real‑time supply chain visibility:

- telemetry-ingest: Secure ingestion and querying of GPS/telemetry events with per-device retention.
- eta-forecasting: Deterministic ETA estimation using corridor baselines and basis‑point multipliers for weather and exceptions.

## What changed

- Added contracts/telemetry-ingest.clar
- Added contracts/eta-forecasting.clar
- Updated Clarinet.toml with new contracts
- Verified build with `clarinet check`

## Details

telemetry-ingest
- Register/revoke devices (owner‑only)
- Submit telemetry: lat/lon (microdegrees), speed (m/s), heading, timestamp
- Ring‑buffer retention using a cap per device (0 = unlimited)
- Queries: count, latest, by‑seq, device meta

eta-forecasting
- Corridor baseline speeds (mps)
- Weather/exception multipliers (bps)
- Per‑shipment override speeds
- ETA calculation with ceil(distance/eff_speed)

## Validation

- Contracts compile: `clarinet check`
- No cross‑contract calls or trait usage
- Functions use proper Clarity types and guards

## Testing hints

- Use Clarinet console to call setters as contract owner
- Verify telemetry ring buffer by setting small retention and submitting N+1 events
- Validate ETA with known distances and multipliers (e.g., 10km @ 10 m/s → ~1000s)

## Notes

- Admin is the deployer principal
- Multipliers are in basis points (e.g., 11000 = 1.10x)
- All timestamps are Unix seconds
