# DELHIVERY-P4-DYNAMIC-COD

## Pricing Modes (`SpreeDelhivery::CodPricing::Calculator`)

1. `fixed` (backward-compatible default for existing merchants until explicitly switched)
2. `contract_rate` (`higher_of_flat_or_percentage`, `flat_plus_percentage`, `lower_of_flat_or_percentage`)
3. `carrier_quote` (extensible amount-aware provider with deterministic fallback)
4. `merchant_absorbed` (`0.00` customer fee while tracking estimated carrier COD cost)

## Closed-Form Inclusive Math & Deduplication

- All calculations use `BigDecimal` exclusively — never iterative cart mutation.
- Supports `order_total_before_cod`, `collectible_including_cod`, and `item_total` bases, plus `tax_inclusive` / `tax_exclusive`, `handling_fee`, `min_order_amount`, and `max_collectible_amount`.
- `Spree::Adjusters::DelhiveryCodFee` removes the COD fee when switching to prepaid/Razorpay, syncs uncaptured COD payment amounts, freezes provenance upon order completion, and skips adding a duplicate COD fee if `carrier_quote` already embedded `carrier_cod_fee > 0` in the selected shipping rate.
- `SpreeDelhivery::FulfillmentProvider#allocate_fulfillment_cod_amount` splits COD collectible amounts proportionally across multi-fulfillment orders so the same collectible amount is never sent to Delhivery twice.
