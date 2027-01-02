# frozen_string_literal: true

module SpreeDelhivery
  # Read-only utility to verify live Delhivery Kinko rate quotes, volumetric calculations,
  # and COD surcharge breakdowns without mutating any order or booking a live shipment.
  class LiveQuoteVerifier
    DEFAULT_BENCHMARK = {
      origin_pin: '505001',
      destination_pin: '421311',
      actual_weight_grams: 3800,
      length_cm: 126,
      breadth_cm: 66,
      height_cm: 7,
      cod_order_amount: 5942.36,
      reference_surface_total: 692.09,
      reference_express_total: 2205.43
    }.freeze

    def initialize(integration:)
      @integration = integration
    end

    def verify(
      origin_pin: DEFAULT_BENCHMARK[:origin_pin],
      destination_pin: DEFAULT_BENCHMARK[:destination_pin],
      actual_weight_grams: DEFAULT_BENCHMARK[:actual_weight_grams],
      length_cm: DEFAULT_BENCHMARK[:length_cm],
      breadth_cm: DEFAULT_BENCHMARK[:breadth_cm],
      height_cm: DEFAULT_BENCHMARK[:height_cm],
      cod_order_amount: DEFAULT_BENCHMARK[:cod_order_amount],
      packaging_type: nil
    )
      pkg_config = @integration.packaging_config
      divisor = BigDecimal(pkg_config[:volumetric_divisor].to_s)
      vol_kg = (BigDecimal(length_cm.to_s) * BigDecimal(breadth_cm.to_s) * BigDecimal(height_cm.to_s)) / divisor
      vol_grams = (vol_kg * 1000).ceil
      chargeable_grams = [BigDecimal(actual_weight_grams.to_s).ceil, vol_grams].max
      pkg_type = packaging_type.presence || pkg_config[:default_packaging_type] || 'Box'

      origin_svc = @integration.client.serviceability_details(pin: origin_pin)
      dest_svc = @integration.client.serviceability_details(pin: destination_pin)

      cod_breakdown = @integration.cod_pricing_calculator.calculate(
        order_total_before_cod: BigDecimal(cod_order_amount.to_s)
      )

      quotes = {}
      [%w[S Surface], %w[E Express]].each do |mode_code, label|
        %w[Pre-paid COD].each do |payment_type|
          quote = @integration.client.calculate_rate_quote(
            origin_pin: origin_pin,
            destination_pin: destination_pin,
            weight_in_grams: chargeable_grams,
            mode: mode_code,
            payment_type: payment_type,
            length_cm: length_cm.to_i,
            breadth_cm: breadth_cm.to_i,
            height_cm: height_cm.to_i,
            packaging_type: pkg_type,
            actual_weight_grams: actual_weight_grams.to_i,
            volumetric_weight_grams: vol_grams,
            pricing_policy_version: @integration.preferred_cod_contract_version.presence || 'v1'
          )

          quotes["#{label.downcase}_#{payment_type.downcase.tr('-', '_')}"] = {
            available: quote&.available? || false,
            http_status: quote&.http_status,
            error_message: quote&.error_message,
            source: quote&.source,
            packaging_type: quote&.packaging_type,
            total_amount: quote&.total_amount&.to_f,
            gross_amount: quote&.gross_amount&.to_f,
            base_freight: quote&.base_freight&.to_f,
            cod_fee: quote&.cod_fee&.to_f,
            cod_amount_aware: quote&.cod_amount_aware || false,
            fuel_surcharge: quote&.fuel_surcharge&.to_f,
            diesel_surcharge: quote&.diesel_surcharge&.to_f,
            last_mile_surcharge: quote&.last_mile_surcharge&.to_f,
            peak_surcharge: quote&.peak_surcharge&.to_f,
            cgst: quote&.cgst&.to_f,
            sgst: quote&.sgst&.to_f,
            igst: quote&.igst&.to_f,
            tax: quote&.tax&.to_f,
            other_charges: quote&.other_charges.presence,
            billing_zone: quote&.billing_zone
          }.compact
        end
      end

      {
        origin_pin: origin_pin.to_s,
        destination_pin: destination_pin.to_s,
        origin_serviceable: origin_svc[:serviceable] && origin_svc[:pickup_available],
        destination_serviceable: dest_svc[:serviceable],
        destination_cod_serviceable: dest_svc[:cod_serviceable],
        actual_weight_grams: actual_weight_grams.to_i,
        dimensions_cm: { length: length_cm.to_i, breadth: breadth_cm.to_i, height: height_cm.to_i },
        volumetric_weight_grams: vol_grams,
        chargeable_weight_grams: chargeable_grams,
        packaging_type: pkg_type,
        merchant_cod_fee_inr: cod_breakdown.customer_cod_fee.to_f,
        quotes: quotes,
        benchmark_comparison: {
          r1001_surface_expected: DEFAULT_BENCHMARK[:reference_surface_total],
          r1001_express_expected: DEFAULT_BENCHMARK[:reference_express_total]
        }
      }
    end
  end
end
