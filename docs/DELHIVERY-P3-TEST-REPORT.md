# DELHIVERY P3 — Test Report

## Standalone `spree_delhivery` RSpec Results
Command:
```bash
bundle exec rspec \
  spec/models/spree_delhivery/integration_spec.rb \
  spec/models/spree_delhivery/measurement_converter_spec.rb \
  spec/models/spree_delhivery/tracking_carrier_spec.rb \
  spec/models/spree_delhivery/cod_pricing_spec.rb
```

Result: **54 examples, 0 failures** (`0.054s`).

### Coverage Summary
- Fixed surcharge backward compatibility & zero-default behavior.
- Contract rate `higher_of_flat_or_percentage` (`BigDecimal`).
- Inclusive surcharge formula `F = (r * B) / (1 - r)` without under-recovery.
- Exclusive tax & optional handling fee breakdown.
- Merchant-absorbed mode (`0` customer fee + `estimated_carrier_cod_fee` tracking).
- `carrier_quote` fallback when B2C endpoint is not amount-aware or times out.
- Eligibility limits (`min_order_amount`, `max_collectible_amount`).
- Native `Spree.tracking_carriers['delhivery']` registration & `FulfillmentProvider` canonical slug (`v6.1.0` baseline preserved).
