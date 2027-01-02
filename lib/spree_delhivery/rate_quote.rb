# frozen_string_literal: true

require 'bigdecimal'
require 'bigdecimal/util'

module SpreeDelhivery
  # Structured, immutable representation of a Delhivery shipping rate quote.
  # Preserves individual carrier charge components where provided by the API
  # without fabricating missing fields.
  class RateQuote
    attr_reader :carrier, :mode, :service_level, :payment_type,
                :origin_pin, :destination_pin,
                :actual_weight_grams, :volumetric_weight_grams, :chargeable_weight_grams,
                :dimensions_cm, :packaging_type,
                :base_freight, :cod_fee, :fuel_surcharge, :diesel_surcharge,
                :last_mile_surcharge, :destination_city_surcharge, :peak_surcharge,
                :oversized_handling, :other_charges, :gross_amount,
                :cgst, :sgst, :igst, :tax, :total_amount, :reconciled_difference,
                :billing_zone, :currency, :quote_timestamp,
                :request_fingerprint, :available, :estimated_transit_days,
                :source, :http_status, :cod_amount_aware, :error_message

    def initialize(attrs = {})
      @carrier = attrs[:carrier] || 'Delhivery'
      @mode = attrs[:mode].to_s
      @service_level = attrs[:service_level] || (@mode == 'S' ? 'Surface' : 'Express')
      @payment_type = attrs[:payment_type] || 'Pre-paid'
      @origin_pin = attrs[:origin_pin].to_s
      @destination_pin = attrs[:destination_pin].to_s
      @actual_weight_grams = to_decimal(attrs[:actual_weight_grams])
      @volumetric_weight_grams = to_decimal(attrs[:volumetric_weight_grams])
      @chargeable_weight_grams = attrs[:chargeable_weight_grams].to_i
      @dimensions_cm = attrs[:dimensions_cm] || {}
      @packaging_type = attrs[:packaging_type] || 'box'

      @base_freight = to_decimal(attrs[:base_freight])
      @cod_fee = to_decimal(attrs[:cod_fee])
      @fuel_surcharge = to_decimal(attrs[:fuel_surcharge])
      @diesel_surcharge = to_decimal(attrs[:diesel_surcharge])
      @last_mile_surcharge = to_decimal(attrs[:last_mile_surcharge])
      @destination_city_surcharge = to_decimal(attrs[:destination_city_surcharge])
      @peak_surcharge = to_decimal(attrs[:peak_surcharge])
      @oversized_handling = to_decimal(attrs[:oversized_handling])
      @other_charges = attrs[:other_charges].is_a?(Hash) ? attrs[:other_charges] : {}
      @gross_amount = to_decimal(attrs[:gross_amount])
      @cgst = to_decimal(attrs[:cgst])
      @sgst = to_decimal(attrs[:sgst])
      @igst = to_decimal(attrs[:igst])
      @tax = to_decimal(attrs[:tax])
      @total_amount = to_decimal(attrs[:total_amount])
      @reconciled_difference = to_decimal(attrs[:reconciled_difference])

      @billing_zone = attrs[:billing_zone]
      @currency = attrs[:currency] || 'INR'
      @quote_timestamp = attrs[:quote_timestamp] || Time.now.utc.iso8601
      @request_fingerprint = attrs[:request_fingerprint]
      @available = attrs.key?(:available) ? !!attrs[:available] : @total_amount&.positive?
      @estimated_transit_days = attrs[:estimated_transit_days]
      @source = attrs[:source] || 'delhivery_kinko_api'
      @http_status = attrs[:http_status]
      @cod_amount_aware = attrs.key?(:cod_amount_aware) ? !!attrs[:cod_amount_aware] : false
      @error_message = attrs[:error_message]
    end

    def available?
      @available
    end

    def to_h
      {
        carrier: carrier,
        mode: mode,
        service_level: service_level,
        payment_type: payment_type,
        origin_pin: origin_pin,
        destination_pin: destination_pin,
        actual_weight_grams: actual_weight_grams&.to_s('F'),
        volumetric_weight_grams: volumetric_weight_grams&.to_s('F'),
        chargeable_weight_grams: chargeable_weight_grams,
        dimensions_cm: dimensions_cm,
        packaging_type: packaging_type,
        base_freight: base_freight&.to_s('F'),
        cod_fee: cod_fee&.to_s('F'),
        fuel_surcharge: fuel_surcharge&.to_s('F'),
        diesel_surcharge: diesel_surcharge&.to_s('F'),
        last_mile_surcharge: last_mile_surcharge&.to_s('F'),
        destination_city_surcharge: destination_city_surcharge&.to_s('F'),
        peak_surcharge: peak_surcharge&.to_s('F'),
        oversized_handling: oversized_handling&.to_s('F'),
        other_charges: other_charges.presence,
        gross_amount: gross_amount&.to_s('F'),
        cgst: cgst&.to_s('F'),
        sgst: sgst&.to_s('F'),
        igst: igst&.to_s('F'),
        tax: tax&.to_s('F'),
        total_amount: total_amount&.to_s('F'),
        reconciled_difference: reconciled_difference&.to_s('F'),
        billing_zone: billing_zone,
        currency: currency,
        quote_timestamp: quote_timestamp,
        request_fingerprint: request_fingerprint,
        available: available?,
        estimated_transit_days: estimated_transit_days,
        source: source,
        http_status: http_status,
        cod_amount_aware: cod_amount_aware,
        error_message: error_message
      }.compact
    end

    private

    def to_decimal(val)
      return nil if val.nil? || val.to_s.strip.empty?

      BigDecimal(val.to_s)
    rescue ArgumentError
      nil
    end
  end
end
