# DELHIVERY P3 — Dynamic COD Pricing Architecture

## 1. Pricing Modes (`SpreeDelhivery::CodPricing::Calculator`)
1. **`fixed`** *(default for backward compatibility)*: Uses `preferred_cod_surcharge` (`0.0` default; no hardcoded Delhivery rates).
2. **`contract_rate`** *(recommended deterministic mode)*: Supports `min_flat_fee`, `percentage_rate`, `calculation_rule` (`higher_of_flat_or_percentage`, `flat_plus_percentage`, `lower_of_flat_or_percentage`), `percentage_base` (`order_total_before_cod`, `collectible_including_cod`, `item_total`), `handling_fee`, and `tax_inclusive` / `tax_rate_percent`.
3. **`carrier_quote`**: Extensible `SpreeDelhivery::CodPricing::QuoteProvider` with TTL cache and bounded retry. Because Delhivery's documented B2C `/api/kinko/v1/invoice/charges.json` endpoint (`md`, `cgm`, `o_pin`, `d_pin`, `ss`) does not expose a `cod_amount` parameter, live amount-aware quoting is disabled by default and falls back via `cod_quote_fallback_mode` (`contract_rate`, `fixed`, or `reject`).
4. **`merchant_absorbed`**: Charges `0.00` to the customer while recording `estimated_carrier_cod_fee` in order metadata for P&L and P2 remittance reconciliation.

## 2. Exact Inclusive Surcharge Formula
When `percentage_base == 'collectible_including_cod'` and `r = percentage_rate / 100` (`0 <= r < 1`), solving `F = r * (B + F)` yields:
- `F = (r * B) / (1 - r)` (or `F = (flat + r * B) / (1 - r)` for `flat_plus_percentage`).
All calculations use `BigDecimal` (`ROUND_HALF_UP` to 2 decimal places) — zero floating-point drift and zero recursive cart recalculations.

## 3. Native Spree Integration & Reconciliation Foundations
- **`Spree::Adjusters::DelhiveryCodFee`**:
  - Maintains exactly one `Spree::Fee(kind: 'cod', label: 'COD Surcharge')` when `DelhiveryCod` is active and no non-COD payment session (`pending`/`processing`) exists.
  - Skips placed/completed/frozen orders (`completed_at.present?` or `metadata['delhivery_cod_pricing']['frozen'] == true`).
  - Syncs uncaptured (`checkout`/`pending`) `DelhiveryCod` payment amounts to prevent stale payment totals.
  - Persists `metadata['delhivery_cod_pricing']` (`mode`, `policy_version`, `quote_source`, `base_amount`, `estimated_carrier_cod_fee`, `handling_fee`, `tax_amount`, `customer_cod_fee`, `collectible_amount`, `currency`) for future P2 COD remittance reconciliation.
- **`SpreeDelhivery::FulfillmentProvider`**:
  - Uses `BigDecimal` and `allocate_fulfillment_cod_amount` so split multi-fulfillment orders never double-collect `cod_amount`.
