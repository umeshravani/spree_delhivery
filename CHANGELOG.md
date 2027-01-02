# Changelog

All notable changes to **Spree Delhivery** are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

---

## [6.6.0] — P4.5 Native Product Integration, Live Storefront Estimator & Amount-Aware COD Capability

### Added
- **P4.5B Explicit Carrier Capability Model (`SpreeDelhivery::CodPricing::CarrierCapability`)**: Distinguishes `amount_aware_carrier_quote`, `fixed_base_carrier_cod_quote`, `merchant_contract_calculation`, `merchant_fallback`, and `unavailable_cod_pricing`, with a read-only multi-amount qualification endpoint (`POST /api/v3/admin/delhivery/qualify_cod_capability`).
- **P4.5C Hardened Contract COD Engine & Simulator**: Added `rounding_policy`, `effective_from` / `effective_to` date-window checks, `capability_status`, and `formula_summary` to `SpreeDelhivery::CodPricing::Calculator`, plus a real-time Admin **COD Pricing Simulator** (`POST /api/v3/admin/delhivery/cod_simulate`).
- **P4.5D Native Product & Variant Shipping Integration**: Added `ProductDelhiveryShippingCard` via Spree 6.1.1's `product.form_sidebar` slot backed by `GET/PATCH /api/v3/admin/delhivery/products/:product_id/shipping` (supporting product & variant `cod_eligibility` `inherit/allow/disallow`, Surface/Express eligibility, variant overrides, locking, and live rate preview). Fixed Coverage & Exceptions mixed-option grouping safety (`mixed_group` detection & confirmation).
- **P4.5E/F Storefront Shipping Estimator & Authoritative Checkout Totals**: Added store-scoped `GET/POST /api/v3/store/delhivery/estimate` endpoint with server-side caching and product/variant `cod_eligibility` enforcement in `Spree::Adjusters::DelhiveryCodFee`.

### Fixed
- **P4.5A Overview COD Discrepancy**: Fixed `OverviewSection` reading non-existent `preferences.cod_surcharge_amount` instead of `preferences.cod_surcharge`.
- **P4.5H Merchant-Friendly Dropdowns**: Replaced raw technical values (`all`, `auto`, `code:asc`) in `<SelectValue>` with human-readable labels.

---

## [6.5.1] — P4.4C Merchant-Neutral Production UI/UX, Safe Packaging CRUD & Scale Qualification

### Changed
- Removed all merchant-specific examples, hardcoded PINs, sample weights/dimensions, and artwork/frame terminology from generic plugin code, `RateCalculatorCard`, `LiveQuoteVerifier`, and `PackagingProfilesSection`.
- Upgraded `OverviewSection` to display verified connection & quote check timestamps, environment badge, active COD strategy, and separate Measurement Coverage vs. Verified Packaging Coverage without double-counting.
- Upgraded `DelhiverySettingsPage` with dirty-state tracking (Save Settings only appears for pending integration setting changes; Packaging CRUD operates independently) and unsaved-changes tab-switch protection.
- Replaced inline specification creation with a searchable, filterable, sortable, server-paginated Shipping Specifications resource page (`New Specification` modal, unit normalization, live derived preview, revision history, duplicate, activate/deactivate, and safe dependency-validated deletion with reassignment).
- Added Visual Assignment Rule Builder (`GET /api/v3/admin/delhivery/packaging/builder_context`) populated from the store's actual product types, products, and option types with AND/OR semantics and mandatory Impact Preview confirmation.
- Upgraded Coverage & Exceptions with dynamic option-type grouping, server-side pagination, anomaly flags, batch actions (`bulk_action`), and portable JSON/CSV blank templates + conflict policies (`overwrite`, `skip`, `fail`).

---

## [6.5.0] — P4.4B Reusable Shipping Specifications, Packaging Rules & Portable Import/Export

### Added
- Database schema and models (`SpreeDelhivery::ShippingSpecification`, `SpreeDelhivery::ShippingSpecificationRevision`, `SpreeDelhivery::PackagingRule`, `SpreeDelhivery::VariantPackagingOverride`) with automatic version bumping and immutable revision snapshots.
- Deterministic `SpreeDelhivery::Packaging::SpecificationResolver` supporting priority + specificity ordering, conflict detection, digital product exclusion, batched impact preview, and `construction` + `size` grouped coverage.
- Quote invalidation integration: `ParcelCalculator` embeds `shipping_specification_id` and `shipping_specification_version` into `allocation_fingerprint`, automatically invalidating stale checkout quotes when a specification version changes.
- Automatic variant creation/update resolution via `Spree::VariantDecorator` (`after_commit`).
- Portable JSON (`schema_version: '1.0'`) and CSV export/import (`PortablePackagingService`) mapping `Spree::PackageType` and `Spree::ProductType` by name with dry-run validation.
- Scoped Admin API `Spree::Api::V3::Admin::DelhiveryPackagingController` (`scoped_resource :integrations`, strict read/write scopes, store isolation).
- Expanded `@umeshravani/spree-delhivery-dashboard@6.5.0` `PackagingProfilesSection` (4 sub-tabs: Shipping Specifications, Packaging Library, Automatic Assignment Rules with Impact Preview, Coverage & Exceptions with grouped bulk assignment) and fixed `RateCalculatorCard` pickup location `SelectValue` label.

---

## [6.4.2] — P4.4A Kinko Live Quotation & `ipkg_type` Hotfix

### Fixed
- Normalized `ipkg_type` wire values in `SpreeDelhivery::Client` (`Box` -> `box`, `flyer`, `empty`, `bagl_box`) and rejected unsupported packaging types with `SpreeDelhivery::InvalidPackagingTypeError` before calling Kinko.
- Mapped Kinko `charge_DPH` (with fallback `charge_DIESEL`) to `diesel_surcharge`, preserved `gross_amount`, `cgst`, `sgst`, `igst`, unknown `charge_*` keys (`other_charges`), `reconciled_difference`, `http_status`, and `cod_amount_aware: false` on `SpreeDelhivery::RateQuote`.
- Sanitized HTTP 4xx/5xx Kinko error bodies via `extract_sanitized_kinko_error` and surfaced full breakdown + HTTP status + `Fixed B2C` vs `Amount-Aware` COD indicator in `LiveQuoteVerifier` and `@umeshravani/spree-delhivery-dashboard@6.4.2` (`RateCalculatorCard`).

---

## [6.4.1] — P4.3.1 Scoped Authorization, Tile Navigation & Masked Token Hotfix

### Fixed
- Declared `scoped_resource :integrations` and `read_actions` on `Spree::Api::V3::Admin::DelhiveryController` to fix `Spree::Api::V3::ScopedAuthorization::MissingScopedResource` (HTTP 500) in Spree 6.1.1.
- Fixed `authorize_delhivery_admin!` to fail closed via native `authorize!` instead of rescuing `StandardError`.
- Fixed masked API token preservation in both `SpreeDelhivery::Integration#preserve_masked_api_token` and `@umeshravani/spree-delhivery-dashboard` (`sanitizeDelhiveryPreferencesForSave`) when Spree returns a masked prefix with a visible suffix (`••••••••xyz9`).
- Wired the Delhivery integration gallery tile directly to `/$storeId/settings/integrations/delhivery` and fixed `settingsNavGroups` / `settingsNav` registration in `@umeshravani/spree-delhivery-dashboard@6.4.1`.

---

## [6.4.0] — P4.3 Production Admin UX & Integration Stability

### Added
- Portable native Spree 6.1.1 dashboard plugin `@umeshravani/spree-delhivery-dashboard` (`dashboard/`) with 6 organized configuration sections: **Overview**, **Connection**, **Shipping & Rates**, **COD Pricing**, **Packaging Profiles**, and **Advanced**.
- Read-only **Delhivery Rate Calculator** (`POST /api/v3/admin/delhivery/rate_preview`) supporting pickup locations, origin/destination PINs, catalog variants, custom/multi-parcel dimensions, Pre-paid/COD comparison, volumetric/chargeable weight, transit days, and quote TTL.
- **Packaging Management** Admin APIs (`GET /api/v3/admin/delhivery/measurement_coverage`, `POST /api/v3/admin/delhivery/assign_packaging`, `GET /api/v3/admin/delhivery/export_packaging_csv`, `POST /api/v3/admin/delhivery/import_packaging_csv`) with native `Spree::PackageType` support, readiness breakdown, bulk assignment, and dry-run CSV import/export.
- Checkout `carts.complete.validate` hook enforcing configurable `preferred_quote_ttl_seconds` and invalidating quotes on destination PIN, payment mode, or parcel allocation changes.

### Fixed
- Made `SpreeDelhivery::Integration#ensure_delivery_profile_and_methods!` explicitly idempotent and scoped automatic provisioning to first activation only, preventing overwrites of merchant delivery methods, product profile assignments, or disabled COD payment methods.
- Added `preserve_masked_api_token` validation hook to preserve encrypted API tokens when masked or omitted on ordinary settings saves.
- Defaulted `preferred_enable_multi_parcel_manifestation` to `false` for initial production qualification while preserving existing persisted merchant values.

---

## [6.3.1] — P4.2 Native PackageType & Multi-Parcel Qualification

### Added
- Native `Spree::PackageType` outer dimension conversion and `max_weight` validation in `ParcelCalculator` without double-counting protective allowances.
- Individual multi-parcel reconciliation (`-P1`, `-P2`) and truthful partial-cancellation failure reporting (`false` + `delhivery_cancellation_status`) in `FulfillmentProvider`.
- Read-only `SpreeDelhivery::LiveQuoteVerifier` and `rake spree_delhivery:verify_live_quote`.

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
