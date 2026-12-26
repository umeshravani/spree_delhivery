# DELHIVERY P3 — Existing COD Pricing Audit

**Repository:** `spree_delhivery` (`feat/dynamic-cod-pricing`)  
**Baseline Audited:** `v6.1.0` (`3184845`)

---

## 1. Existing `cod_surcharge` Code Paths
- `app/models/spree_delhivery/integration.rb`: single `preference :cod_surcharge, :decimal, default: 0.0`.
- `app/models/spree/adjusters/delhivery_cod_fee.rb`: `Spree::Adjusters::DelhiveryCodFee#update` created/updated `Spree::Fee(label: 'COD Surcharge', kind: 'cod')` with `preferred_cod_surcharge.to_d`, destroying it when a non-COD payment session (`pending`/`processing`) was present.
- `app/models/spree_delhivery/delivery_rate_provider.rb`: queries `client.calculate_rate(payment_type: 'Pre-paid')` — shipping estimates do **not** include COD fees.
- `app/models/spree_delhivery/fulfillment_provider.rb`: computed `cod_amount = cod_payments.sum { |p| p.amount.to_f }.round(2)`.
- `lib/generators/spree_delhivery/install/install_generator.rb`: `--cod_surcharge` CLI option.

## 2. Identified Defects
1. **Stale Payment Amount (`R066168804` INR 99 Read-Only Evidence):**
   - Legacy bundle `clean_r8` (`orders.jsonl`, `payments.jsonl`, `fulfillments.jsonl`) for `R066168804` (`order_id: 395`):
     - `item_total`: `6400.0`, `shipment_total`: `353.5`, `adjustment_total`: `99.0` (`COD Surcharge`), **`order.total`: `6852.5`**.
     - `payment PINWY7RQ`: **`amount`: `6753.5`** (`6400.0 + 353.5`), `state`: `pending`.
   - **Root Cause:** The `Spree::Payment` record was created at `6753.5` before `COD Surcharge` (`99.0`) was added (or without re-syncing `payment.amount` after `DelhiveryCodFee` updated `order.total`), leaving a `99.0` gap between `order.total` and `payment.amount`.
2. **Multi-Fulfillment Double Collection:** `FulfillmentProvider` previously passed the full `cod_payments.sum(:amount)` to every fulfillment's manifest, which would double-collect on split orders.
3. **Float Arithmetic:** `to_f.round(2)` instead of `BigDecimal`.
4. **No Placement Freeze or Provenance:** `DelhiveryCodFee` did not guard placed/completed orders or record policy version, quote source, carrier fee vs customer fee, or tax breakdown.
