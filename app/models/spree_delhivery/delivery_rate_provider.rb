# frozen_string_literal: true

module SpreeDelhivery
  class DeliveryRateProvider < Spree::DeliveryRateProvider::Base
    def self.integration_class
      'SpreeDelhivery::Integration'
    end

    def self.provider_name
      'Delhivery'
    end

    def self.requires_address?
      true
    end

    def self.available?(store = Spree::Current.store)
      return false if store.nil?

      store.integrations.active.where(type: integration_class).exists?
    end

    def self.service_catalog(_integration)
      Spree::DeliveryRateProvider::ServiceCatalog.listing(
        [
          { carrier: 'Delhivery', service: 'Express', label: 'Delhivery Express (Air)' },
          { carrier: 'Delhivery', service: 'Surface', label: 'Delhivery Surface' }
        ]
      )
    end

    def estimates(package)
      active_integration = current_integration(package)
      return [] if active_integration.nil?

      ship_address = resolve_shipping_address(package)
      destination_zip = ship_address&.postal_code.presence || ship_address&.zipcode.presence
      return [] if destination_zip.blank?

      origin_zip = resolve_origin_zip(package, active_integration)
      if origin_zip.blank?
        record_diagnostic(active_integration, 'missing_origin_pin', 'Stock location has no origin PIN code configured.')
        return []
      end

      parcel_result = SpreeDelhivery::Packaging::ParcelCalculator.new(active_integration.packaging_config).calculate(package)

      # Strict origin pickup + destination serviceability checks
      origin_svc = active_integration.client.serviceability_details(pin: origin_zip)
      unless origin_svc[:serviceable] && origin_svc[:pickup_available]
        record_diagnostic(active_integration, 'origin_unserviceable', "Origin PIN #{origin_zip} is not pickup-serviceable.")
        return []
      end

      dest_svc = active_integration.client.serviceability_details(pin: destination_zip)
      unless dest_svc[:serviceable]
        record_diagnostic(active_integration, 'unserviceable_pin', "Destination PIN #{destination_zip} is not serviceable.")
        return []
      end

      cod_selected = cod_payment_selected?(package)
      if cod_selected && !dest_svc[:cod_serviceable]
        record_diagnostic(active_integration, 'cod_unserviceable_pin', "COD is not serviceable for destination PIN #{destination_zip}.")
        return []
      end

      # Only request COD-inclusive Kinko quote when carrier_quote mode AND verified amount-aware provider are active.
      # For fixed, contract_rate, and merchant_absorbed modes, always fetch Pre-paid freight so COD fees are never double-counted.
      freight_payment_type = if active_integration.preferred_cod_pricing_mode == 'carrier_quote' &&
                                active_integration.amount_aware_carrier_quote? && cod_selected
                               'COD'
                             else
                               'Pre-paid'
                             end

      package_store = package.try(:store) || package.try(:owner)&.try(:store) || active_integration.store
      rate_currency = package.try(:currency) || package.try(:owner)&.try(:currency) ||
                      package.try(:order)&.try(:currency) || package_store&.default_currency || 'INR'

      rates = []

      if active_integration.preferred_enable_express != false
        quote = quote_parcels(
          active_integration: active_integration,
          parcels: parcel_result.parcels,
          origin_pin: origin_zip,
          destination_pin: destination_zip,
          mode: 'E',
          payment_type: freight_payment_type
        )
        if quote&.available? && quote.total_amount&.positive?
          rates << build_estimate(
            service_level: 'Express',
            name: 'Delhivery Express (Air)',
            cost: quote.total_amount.round(2),
            currency: rate_currency,
            quote: quote,
            parcel_result: parcel_result,
            origin_pin: origin_zip,
            destination_pin: destination_zip,
            quote_ttl_seconds: active_integration.preferred_quote_ttl_seconds
          )
        end
      end

      if active_integration.preferred_enable_surface != false
        quote = quote_parcels(
          active_integration: active_integration,
          parcels: parcel_result.parcels,
          origin_pin: origin_zip,
          destination_pin: destination_zip,
          mode: 'S',
          payment_type: freight_payment_type
        )
        if quote&.available? && quote.total_amount&.positive?
          rates << build_estimate(
            service_level: 'Surface',
            name: 'Delhivery Surface',
            cost: quote.total_amount.round(2),
            currency: rate_currency,
            quote: quote,
            parcel_result: parcel_result,
            origin_pin: origin_zip,
            destination_pin: destination_zip,
            quote_ttl_seconds: active_integration.preferred_quote_ttl_seconds
          )
        end
      end

      # Genuine merchant-approved fallback rate table (matched by service, weight slab, PIN prefix, packaging)
      if rates.empty? && active_integration.preferred_rate_failure_policy.to_s == 'merchant_fallback_table'
        rates = match_fallback_rate_table(
          active_integration: active_integration,
          currency: rate_currency,
          parcel_result: parcel_result,
          origin_pin: origin_zip,
          destination_pin: destination_zip,
          payment_type: freight_payment_type
        )
      end

      persist_package_provenance(package, parcel_result, rates) if rates.any?
      rates
    rescue SpreeDelhivery::UnresolvedMeasurementError => e
      record_diagnostic(active_integration, 'unresolved_measurement', e.message)
      []
    rescue StandardError => e
      dm_id = delivery_method.is_a?(Hash) ? delivery_method['id'] : delivery_method.try(:id) rescue nil
      Rails.error.report(e, context: { delivery_method_id: dm_id }, source: 'spree_delhivery.rating') if defined?(Rails.error)
      record_diagnostic(active_integration, 'rating_error', e.message)
      []
    end

    private

    def resolve_shipping_address(package)
      addr = package.respond_to?(:ship_address) ? package.ship_address : nil
      addr ||= package.try(:owner)&.try(:ship_address)
      addr ||= package.try(:order)&.try(:ship_address)
      addr ||= package.try(:address)
      addr
    end

    def resolve_origin_zip(package, active_integration)
      loc = package.respond_to?(:stock_location) ? package.stock_location : nil
      return nil if loc.nil?

      if loc.respond_to?(:store_id) && loc.store_id.present? && active_integration.store_id.present? && loc.store_id != active_integration.store_id
        return nil
      end

      loc.zipcode.presence || loc.postal_code.presence
    end

    def cod_payment_selected?(package)
      order = package.try(:order) || package.try(:owner)
      order = order.order if order.respond_to?(:order) && order.order.present?
      return false unless order.respond_to?(:payments)

      cod_active = order.payments.valid.any? do |p|
        p.payment_method&.type == 'Spree::PaymentMethod::DelhiveryCod'
      end
      has_online_session = order.respond_to?(:payment_sessions) &&
                           order.payment_sessions.where(status: %w[pending processing completed]).exists?
      cod_active && !has_online_session
    rescue StandardError
      false
    end

    def quote_parcels(active_integration:, parcels:, origin_pin:, destination_pin:, mode:, payment_type:)
      quotes = parcels.map do |parcel|
        active_integration.client.calculate_rate_quote(
          origin_pin: origin_pin,
          destination_pin: destination_pin,
          weight_in_grams: parcel.chargeable_weight_grams,
          mode: mode,
          payment_type: payment_type,
          length_cm: parcel.length_cm.ceil,
          breadth_cm: parcel.breadth_cm.ceil,
          height_cm: parcel.height_cm.ceil,
          packaging_type: parcel.packaging_type,
          actual_weight_grams: parcel.actual_weight_grams,
          volumetric_weight_grams: parcel.volumetric_weight_grams,
          pricing_policy_version: active_integration.preferred_cod_contract_version.presence || 'v1'
        )
      end

      return nil if quotes.any? { |q| q.nil? || !q.available? }

      tat = if active_integration.preferred_fetch_transit_time != false
              active_integration.client.expected_tat(origin_pin: origin_pin, destination_pin: destination_pin, mode: mode)
            end

      total_sum = quotes.sum { |q| q.total_amount || BigDecimal('0') }
      first = quotes.first

      SpreeDelhivery::RateQuote.new(
        mode: mode,
        service_level: mode == 'S' ? 'Surface' : 'Express',
        payment_type: payment_type,
        origin_pin: origin_pin,
        destination_pin: destination_pin,
        actual_weight_grams: parcels.sum(&:actual_weight_grams),
        volumetric_weight_grams: parcels.sum(&:volumetric_weight_grams),
        chargeable_weight_grams: parcels.sum(&:chargeable_weight_grams),
        dimensions_cm: first.dimensions_cm,
        packaging_type: first.packaging_type,
        base_freight: sum_optional_component(quotes, :base_freight),
        cod_fee: sum_optional_component(quotes, :cod_fee),
        fuel_surcharge: sum_optional_component(quotes, :fuel_surcharge),
        diesel_surcharge: sum_optional_component(quotes, :diesel_surcharge),
        last_mile_surcharge: sum_optional_component(quotes, :last_mile_surcharge),
        destination_city_surcharge: sum_optional_component(quotes, :destination_city_surcharge),
        peak_surcharge: sum_optional_component(quotes, :peak_surcharge),
        oversized_handling: sum_optional_component(quotes, :oversized_handling),
        gross_amount: sum_optional_component(quotes, :gross_amount),
        cgst: sum_optional_component(quotes, :cgst),
        sgst: sum_optional_component(quotes, :sgst),
        igst: sum_optional_component(quotes, :igst),
        tax: sum_optional_component(quotes, :tax),
        total_amount: total_sum,
        billing_zone: first.billing_zone,
        request_fingerprint: first.request_fingerprint,
        estimated_transit_days: tat,
        available: total_sum.positive?,
        source: first.source,
        http_status: first.http_status,
        cod_amount_aware: first.cod_amount_aware
      )
    end

    def sum_optional_component(quotes, attr)
      values = quotes.filter_map { |q| q.public_send(attr) }
      values.empty? ? nil : values.sum
    end

    def build_estimate(service_level:, name:, cost:, currency:, quote:, parcel_result:, origin_pin:, destination_pin:, quote_ttl_seconds: 900)
      ttl = (quote_ttl_seconds.presence || 900).to_i
      ttl = 900 if ttl <= 0
      Spree::DeliveryRateProvider::Estimate.new(
        carrier: 'Delhivery',
        service_level: service_level,
        name: name,
        cost: cost,
        currency: currency,
        metadata: {
          'delhivery_mode' => service_level,
          'payment_type' => quote.payment_type,
          'origin_pin' => origin_pin,
          'destination_pin' => destination_pin,
          'chargeable_weight_grams' => parcel_result.total_chargeable_weight_grams,
          'actual_weight_grams' => parcel_result.total_actual_weight_grams.to_s('F'),
          'volumetric_weight_grams' => parcel_result.total_volumetric_weight_grams.to_s('F'),
          'allocation_fingerprint' => parcel_result.allocation_fingerprint,
          'readiness_status' => parcel_result.readiness_status,
          'quote_fingerprint' => quote.request_fingerprint,
          'quote_timestamp' => quote.quote_timestamp,
          'quote_expires_at' => ((Time.iso8601(quote.quote_timestamp.to_s) rescue Time.current) + ttl.seconds).iso8601,
          'estimated_transit_days' => quote.estimated_transit_days,
          'carrier_cod_fee' => quote.cod_fee&.to_s('F'),
          'estimated_carrier_cost' => quote.total_amount&.to_s('F'),
          'quote_source' => quote.source
        }.compact
      )
    end

    def self.quote_stale?(metadata, parcel_result: nil, destination_pin: nil, payment_type: nil, now: Time.current)
      meta = (metadata || {}).transform_keys(&:to_s)
      expires_at_str = meta['quote_expires_at']
      if expires_at_str.present?
        expires_at = Time.iso8601(expires_at_str.to_s) rescue nil
        return true if expires_at && now > expires_at
      end
      return true if destination_pin.present? && meta['destination_pin'].present? && meta['destination_pin'].to_s != destination_pin.to_s
      return true if payment_type.present? && meta['payment_type'].present? && meta['payment_type'].to_s != payment_type.to_s
      return true if parcel_result && meta['allocation_fingerprint'].present? && meta['allocation_fingerprint'].to_s != parcel_result.allocation_fingerprint.to_s

      false
    end

    def match_fallback_rate_table(active_integration:, currency:, parcel_result:, origin_pin:, destination_pin:, payment_type:)
      rules = active_integration.fallback_rate_rules
      return [] if rules.empty?

      weight_g = parcel_result.total_chargeable_weight_grams
      pkg_type = parcel_result.packaging_type.to_s.downcase
      out = []

      %w[Express Surface].each do |svc_level|
        next if svc_level == 'Express' && active_integration.preferred_enable_express == false
        next if svc_level == 'Surface' && active_integration.preferred_enable_surface == false

        matched = rules.find do |r|
          next false unless r.is_a?(Hash)
          next false unless r['service_level'].to_s.casecmp(svc_level).zero?
          next false if r['min_weight_grams'].present? && weight_g < r['min_weight_grams'].to_i
          next false if r['max_weight_grams'].present? && weight_g > r['max_weight_grams'].to_i
          next false if r['origin_pin_prefix'].present? && !origin_pin.start_with?(r['origin_pin_prefix'].to_s)
          next false if r['destination_pin_prefix'].present? && !destination_pin.start_with?(r['destination_pin_prefix'].to_s)
          next false if r['packaging_type'].present? && r['packaging_type'].to_s.downcase != pkg_type

          r['cost'].to_d.positive?
        end
        next unless matched

        out << Spree::DeliveryRateProvider::Estimate.new(
          carrier: 'Delhivery',
          service_level: svc_level,
          name: svc_level == 'Express' ? 'Delhivery Express (Air)' : 'Delhivery Surface',
          cost: matched['cost'].to_d.round(2),
          currency: currency,
          metadata: {
            'delhivery_mode' => svc_level,
            'payment_type' => payment_type,
            'fallback' => true,
            'fallback_rule_matched' => true,
            'chargeable_weight_grams' => weight_g
          }
        )
      end

      out
    end

    def persist_package_provenance(package, parcel_result, rates)
      owner = package.respond_to?(:owner) ? package.owner : nil
      return unless owner.respond_to?(:metadata) && owner.respond_to?(:update_column) && owner.persisted?
      # Never overwrite accepted snapshot on a completed order
      return if owner.respond_to?(:order) && owner.order&.completed_at.present?

      meta = (owner.metadata.is_a?(Hash) ? owner.metadata.dup : {})
      meta['delhivery_parcel_snapshot'] = parcel_result.to_h
      meta['delhivery_rate_quotes'] = rates.map do |r|
        {
          service_level: r.service_level,
          cost: r.cost.to_s('F'),
          metadata: r.metadata
        }
      end
      owner.update_column(:metadata, meta)
    rescue StandardError
      nil
    end

    def record_diagnostic(integration, code, message)
      return unless integration.respond_to?(:metadata) && integration.respond_to?(:update_column) && integration.persisted?

      meta = (integration.metadata.is_a?(Hash) ? integration.metadata.dup : {})
      errors = Array(meta['recent_quote_errors']).last(9)
      errors << { 'code' => code, 'message' => message.to_s[0, 200], 'at' => Time.now.utc.iso8601 }
      meta['recent_quote_errors'] = errors
      integration.update_column(:metadata, meta)
    rescue StandardError
      nil
    end

    def current_integration(package)
      subject = package.respond_to?(:owner) && package.owner.present? ? package.owner : package
      target = subject.respond_to?(:id) ? subject : (package.respond_to?(:order) ? package.order : nil)
      store = target.try(:store) || package.try(:store) || Spree::Current.store
      return nil if store.nil?

      store.integrations.active.find_by(type: self.class.integration_class)
    end
  end
end
