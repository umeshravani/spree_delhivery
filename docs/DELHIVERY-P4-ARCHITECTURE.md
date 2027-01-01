# DELHIVERY-P4-ARCHITECTURE

**Plugin:** `spree_delhivery` v6.3.0
**Branch:** `feat/production-shipping-and-dynamic-cod`
**Base:** `feat/dynamic-cod-pricing` (`e7e3be9`) + `feat/native-tracking-carrier` (`3184845`)

## Core Architecture

1. **Authoritative Measurement & Packaging (`SpreeDelhivery::MeasurementConverter`, `SpreeDelhivery::Packaging::ParcelCalculator`)**
   - BigDecimal-only arithmetic for `g, kg, lb, oz` and `mm, cm, m, in, ft`.
   - Zero silent fallbacks (`500 g` / `10x10x10 cm` removed). Missing/invalid measurements raise `SpreeDelhivery::UnresolvedMeasurementError`.
   - Shared between checkout rating (`DeliveryRateProvider`) and shipment manifestation (`FulfillmentProvider`).
2. **Official Kinko B2C API Client (`SpreeDelhivery::Client`, `SpreeDelhivery::RateQuote`)**
   - Calls `GET /api/kinko/v1/invoice/charges/.json` with `md`, `cgm`, `o_pin`, `d_pin`, `ss=Delivered`, `pt=Pre-paid|COD`, `l`, `b`, `h`, `ipkg_type=Box|Flyer`.
   - Preserves structured charge components (`base_freight`, `cod_fee`, `fuel_surcharge`, `diesel_surcharge`, `last_mile_surcharge`, `destination_city_surcharge`, `peak_surcharge`, `oversized_handling`, `tax`, `total_amount`, `billing_zone`, `request_fingerprint`).
   - Bounded timeouts (`5s` open / `10s` read), bounded 429/5xx retries with jitter, store-scoped TTL quote cache (`120s`), and circuit breaker. Staging-to-live 401 fallback removed.
3. **Strict Location & Serviceability (`SpreeDelhivery::DeliveryRateProvider`)**
   - Origin PIN comes strictly from the fulfillment's `stock_location` (within the store). Never falls back to `110001` or global first warehouse.
   - Destination PIN comes strictly from `ship_address`.
   - Validates destination serviceability via `/c/api/pin-codes/json/` before returning quotes.
   - Fails closed unless `preferred_rate_failure_policy == 'merchant_fallback_table'` with explicit positive rates.
4. **Checkout-to-Manifest Integrity & Provenance (`SpreeDelhivery::FulfillmentProvider`, `SpreeDelhivery::Reconciliation::ProvenanceReport`)**
   - Persists `delhivery_parcel_snapshot` and `delhivery_rate_quotes` in fulfillment metadata at checkout; manifestation reads the snapshot and logs `delhivery_packaging_variance_warning` if current variant measurements changed.
   - Prevents duplicate COD fees (`Spree::Adjusters::DelhiveryCodFee`) and duplicate multi-parcel COD collection.
5. **Native Spree Admin Diagnostics (`Spree::Api::V3::Admin::DelhiveryController`)**
   - `POST /api/v3/admin/delhivery/rate_preview` (read-only)
   - `GET /api/v3/admin/delhivery/measurement_coverage`
   - `GET /api/v3/admin/delhivery/diagnostics`
6. **Native Tracking Carrier (`SpreeDelhivery::TrackingCarrier`)**
   - Preserved from `3184845`: canonical `delhivery` slug and `https://www.delhivery.com/track/package/:tracking`.
