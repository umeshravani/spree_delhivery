# Changelog

All notable changes to **Spree Delhivery** are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

---

## [6.2.0] — Unreleased Release Candidate (P3 Dynamic COD Pricing)

### Added
- `SpreeDelhivery::CodPricing::Calculator` (`BigDecimal`) supporting `fixed`, `contract_rate`, `carrier_quote`, and `merchant_absorbed` modes, inclusive surcharge math (`F = (r * B) / (1 - r)`), tax/handling breakdown, and eligibility limits.
- `SpreeDelhivery::CodPricing::QuoteProvider` extensible interface with TTL caching, bounded retry, and deterministic fallback.
- Structured COD pricing preferences, validations, and `#preview_cod_pricing` on `SpreeDelhivery::Integration`.
- Auditable `metadata['delhivery_cod_pricing']` provenance and uncaptured COD payment amount synchronization in `Spree::Adjusters::DelhiveryCodFee`.
- Multi-fulfillment COD allocation (`allocate_fulfillment_cod_amount`) in `SpreeDelhivery::FulfillmentProvider` to prevent double-collection.

---

## [6.1.0] — Unreleased Release Candidate

### Added
- Native Spree 6.1+ tracking carrier registration via `SpreeDelhivery::TrackingCarrier.register!` (`delhivery` / `Delhivery` / `https://www.delhivery.com/track/package/:tracking`), idempotent across repeated initializations and feature-gated for older Spree 6.0.x releases.
- Standalone unit tests (`spec/models/spree_delhivery/tracking_carrier_spec.rb`) verifying carrier registration, feature-gating, idempotency, tracking URL generation, and canonical label carrier output.

### Changed
- `SpreeDelhivery::FulfillmentProvider#build_label_purchase` now emits the canonical `'delhivery'` carrier slug instead of `'Delhivery'`.
- Bumped gem version to `6.1.0` and updated compatibility docs for Spree `6.1.x`.

---

## [Unreleased]

Changes verified against Spree 6.0.1 on the `spree-6` branch (pending release tagging):

### Added
- Standard Rails installation generator: `rails g spree_delhivery:install` (scaffolds delivery profiles, delivery methods, COD payment method, and default preferences).
- Standalone documentation suite in `docs/`:
  - `installation.md`: Detailed Spree CLI, standard Rails, and Coolify guides.
  - `configuration.md`: Comprehensive guide to Admin preferences, exact environment variables, and shipping zones.
  - `disabling-and-uninstalling.md`: Safe dashboard deactivation vs experimental STI shims.
  - `compatibility.md`: Tested versions matrix and Spree 5 vs 6 architecture guide.
  - `upgrading.md`: Maintenance and safe upgrade procedures.
  - `storefront.md`: Optional Next.js App Router reference guide, COD surcharge summary, and live tracking components.
  - `screenshots.md`: Visual inventory, capture standards, and privacy masking checklist.
- Strict 25-second Faraday HTTP timeout to enforce carrier coordination lease boundary safety.
- Ambiguous outcome tracking: prevents automatic rebooking after network timeouts or crashes until carrier reconciliation confirms booking status.

### Changed
- Refactored `orders_controller_decorator.rb` to handle optional order references in test doubles and missing address scenarios.
- Modernized documentation to clearly distinguish core gem capabilities from optional Next.js storefront components.

---

## [6.0]

### Added
- Native Spree Commerce 6 compatibility (verified on Rails 8.1 and Ruby 3.2+).
- Dynamic Cash on Delivery (COD) Surcharge implemented via Spree 6 Adjusters pipeline (`Spree::Adjusters::DelhiveryCodFee < Spree::Adjusters::Base`).
- Real-time shipping rate calculation for **Delhivery Surface** and **Delhivery Express** via Kinko API charges endpoint.
- Spree Admin Integrations registration via `Spree::ProviderListing` with branded tile in Settings $\rightarrow$ Integrations.
- Encrypted storage for Delhivery API tokens using Rails Active Record encryption (`V-3730`).
- Multi-vendor marketplace support: dynamically matches seller stock locations with registered Delhivery pickup facilities for split orders.
