# DELHIVERY P3 — Implementation & Merchant Upgrade Guide

## 1. Changed Files (`spree_delhivery` @ `feat/dynamic-cod-pricing`)
- `lib/spree_delhivery/cod_pricing/calculator.rb` (New)
- `lib/spree_delhivery/cod_pricing/quote_provider.rb` (New)
- `lib/spree_delhivery.rb` (Requires P3 modules)
- `app/models/spree_delhivery/integration.rb` (Structured COD pricing preferences, validations, `#preview_cod_pricing`)
- `app/models/spree/adjusters/delhivery_cod_fee.rb` (Single-fee guard, placement freeze, provenance metadata, uncaptured payment sync)
- `app/models/spree_delhivery/fulfillment_provider.rb` (`BigDecimal` + multi-fulfillment `allocate_fulfillment_cod_amount`)
- `spree_delhivery.gemspec` & `Gemfile.lock` (`v6.2.0` release candidate)
- `spec/models/spree_delhivery/cod_pricing_spec.rb` (New)

## 2. Existing Merchant Upgrade & Migration Instructions
- **Zero Breaking Changes:** Existing stores with `preferred_cod_surcharge` automatically run in `preferred_cod_pricing_mode = 'fixed'` and preserve their exact surcharge.
- **No Historical Mutation:** Placed/completed orders are never modified on upgrade.
- **Enabling Dynamic Contract Rates:** Set `preferred_cod_pricing_mode = 'contract_rate'`, `preferred_cod_min_flat_fee`, `preferred_cod_percentage_rate`, `preferred_cod_calculation_rule`, and `preferred_cod_percentage_base` on `SpreeDelhivery::Integration` (and test via `integration.preview_cod_pricing(order_total: ...)`).
