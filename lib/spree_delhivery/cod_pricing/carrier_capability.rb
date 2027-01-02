# frozen_string_literal: true

module SpreeDelhivery
  module CodPricing
    # Explicit carrier capability model distinguishing:
    # - amount_aware_carrier_quote
    # - fixed_base_carrier_cod_quote
    # - merchant_contract_calculation
    # - merchant_fallback
    # - unavailable_cod_pricing
    class CarrierCapability
      CAPABILITIES = %w[
        amount_aware_carrier_quote
        fixed_base_carrier_cod_quote
        merchant_contract_calculation
        merchant_fallback
        unavailable_cod_pricing
      ].freeze

      def self.classify(mode:, amount_aware_verified:, quote_source:, eligible:)
        return 'unavailable_cod_pricing' unless eligible

        case quote_source.to_s
        when 'verified_carrier_quote'
          amount_aware_verified ? 'amount_aware_carrier_quote' : 'fixed_base_carrier_cod_quote'
        when 'fallback_contract_rate', 'fallback_fixed_surcharge'
          'merchant_fallback'
        when 'merchant_contract_rate', 'fixed_surcharge', 'merchant_absorbed'
          'merchant_contract_calculation'
        else
          mode.to_s == 'carrier_quote' && amount_aware_verified ? 'amount_aware_carrier_quote' : 'merchant_contract_calculation'
        end
      end

      # Read-only qualification facility testing multiple collectible amounts to confirm
      # whether the configured carrier client genuinely returns amount-aware COD fees.
      # Official Delhivery Kinko B2C /api/kinko/v1/invoice/charges.json does not document
      # a collectible COD amount parameter, so it classifies as fixed_base_carrier_cod_quote.
      def self.qualify(client:, origin_pin:, destination_pin:, weight_in_grams: 1000, amounts: [500, 5000, 15_000])
        return { amount_aware: false, capability: 'unavailable_cod_pricing', samples: [], reason: 'Client not configured' } if client.nil?

        samples = amounts.map do |amt|
          quote = client.calculate_rate_quote(
            origin_pin: origin_pin,
            destination_pin: destination_pin,
            weight_in_grams: weight_in_grams,
            mode: 'S',
            payment_type: 'COD'
          )
          {
            collectible_amount: amt,
            available: quote&.available? || false,
            http_status: quote&.http_status,
            cod_fee: quote&.cod_fee&.to_f,
            cod_amount_aware: quote&.cod_amount_aware || false,
            error_message: quote&.error_message
          }
        end

        available_samples = samples.select { |s| s[:available] && s[:http_status].to_i == 200 }
        distinct_cod_fees = available_samples.map { |s| s[:cod_fee] }.compact.uniq
        genuinely_varies = available_samples.size >= 2 && distinct_cod_fees.size > 1 && available_samples.all? { |s| s[:cod_amount_aware] }

        {
          amount_aware: genuinely_varies,
          capability: genuinely_varies ? 'amount_aware_carrier_quote' : (available_samples.any? ? 'fixed_base_carrier_cod_quote' : 'unavailable_cod_pricing'),
          samples: samples,
          reason: genuinely_varies ? 'Carrier COD fee varied across collectible amounts' : 'Carrier returned static/base COD component (not amount-aware)'
        }
      end
    end
  end
end
