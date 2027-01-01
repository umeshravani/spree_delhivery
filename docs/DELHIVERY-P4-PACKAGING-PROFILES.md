# DELHIVERY-P4-PACKAGING-PROFILES

## Measurement & Packaging Precedence

`SpreeDelhivery::Packaging::ParcelCalculator` resolves each line item in strict deterministic order:

1. Explicit parcel override (`variant.metadata['delhivery_parcel_override']`)
2. Variant packaging profile (`variant.metadata['delhivery_packaging_profile']`)
3. Product packaging profile (`product.metadata['delhivery_packaging_profile']`)
4. Native `Spree::Variant` measurements (`weight`, `weight_unit`, `height`, `width`, `depth`, `dimensions_unit`) + protective tare/dimension allowances (`carton_package_type` or integration preferences)
5. Store/Integration default package profile (only when `preferred_missing_measurement_policy == 'default_package_profile'`)
6. Strict failure (`SpreeDelhivery::UnresolvedMeasurementError`) — never invents 500 g or 10×10×10 cm.

## Multi-Item Packing Rules

- `one_item_per_box` (default): Each unit is packed in its own parcel so framed/fragile items are never underestimated by taking `max(dimensions)`.
- `stackable_same_sku`: Stacks height (`height_cm * batch_qty`) up to `MAX_PARCEL_WEIGHT_GRAMS` (50 kg) before splitting into additional boxes.
- Bare product measurements vs packed parcel dimensions: protective tare weight and outer carton allowances are added cleanly without duplicating tare weight.
