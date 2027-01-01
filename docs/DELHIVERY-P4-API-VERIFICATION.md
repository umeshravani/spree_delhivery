# DELHIVERY-P4-API-VERIFICATION

## Official B2C Shipping Cost API (`GET /api/kinko/v1/invoice/charges/.json`)

Verified parameters sent by `SpreeDelhivery::Client#calculate_rate_quote`:

| Parameter | Value | Notes |
|---|---|---|
| `md` | `S` or `E` | Surface vs Express |
| `cgm` | Integer grams | `max(actual_g, volumetric_g).ceil` for Box |
| `o_pin` | Origin PIN | From store-scoped `stock_location` only |
| `d_pin` | Destination PIN | From validated `ship_address` only |
| `ss` | `Delivered` | Forward shipping estimate |
| `pt` | `Pre-paid` or `COD` | Matches customer payment selection |
| `l`, `b`, `h` | cm | Parcel outer dimensions |
| `ipkg_type` | `Box` or `Flyer` | Packaging type |

## Amount-Aware Quoting & Delhivery One Calculator Parity

- The Delhivery One web calculator (`https://one.delhivery.com/v2/rate-calculator`) accepts a collectible COD amount (`5942`), whereas the public Kinko B2C endpoint (`/api/kinko/v1/invoice/charges/.json`) does not document a collectible COD amount parameter.
- Therefore, `SpreeDelhivery` uses **prepaid or Kinko COD freight quotes + deterministic BigDecimal merchant contract COD calculation** (`SpreeDelhivery::CodPricing::Calculator`), unless a verified amount-aware commercial quote provider is explicitly configured.
- No private Delhivery web dashboard endpoints or browser scraping are used.
- Staging (`staging-express.delhivery.com`) never silently falls back to production (`track.delhivery.com`) on HTTP 401.

## Sanitized R1001 Comparison Fixture

- Inputs: `o_pin=505001`, `d_pin=421311`, actual `3800 g`, `126 x 66 x 7 cm`, volumetric `11642.4 g`, `cgm=11643`, COD `5942.36`.
- Historical Delhivery One reference totals: Surface `INR 692.08` (`692.09` manifest), Express `INR 2205.43`.
- Verified via Faraday stubbed Kinko API contract specs in `spec/services/spree_delhivery/client_spec.rb`.
