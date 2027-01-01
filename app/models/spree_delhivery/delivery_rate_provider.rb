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
      payment_type = resolve_payment_type(package)

      # Serviceability check (fail closed when destination is unserviceable)
      svc = active_integration.client.serviceability_details(pin: destination_zip)
      unless svc[:serviceable]
        record_diagnostic(active_integration, 'unserviceable_pin', "Destination PIN #{destination_zip} is not serviceable.")
        return []
      end
      if payment_type == 'COD' && !svc[:cod_serviceable]
        record_diagnostic(active_integration, 'cod_unserviceable_pin', "COD is not serviceable for destination PIN #{destination_zip}.")
      end

      package_store = package.try(:store) || package.try(:owner)&.try(:store) || Spree::Current.store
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
          payment_type: payment_type
        )
        if quote&.available? && quote.total_amount&.positive?
          rates << build_estimate(
            service_level: 'Express',
            name: 'Delhivery Express (Air)',
            cost: quote.total_amount.round(2),
            currency: rate_currency,
            quote: quote,
            parcel_result: parcel_result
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
          payment_type: payment_type
        )
        if quote&.available? && quote.total_amount&.positive?
          rates << build_estimate(
            service_level: 'Surface',
            name: 'Delhivery Surface',
            cost: quote.total_amount.round(2),
            currency: rate_currency,
            quote: quote,
            parcel_result: parcel_result
          )
        end
      end

      # Explicit merchant-approved fallback policy ONLY (never arbitrary 99/149 defaults)
      if rates.empty? && active_integration.preferred_rate_failure_policy.to_s == 'merchant_fallback_table'
        rates = explicit_merchant_fallback_rates(active_integration, rate_currency, parcel_result, payment_type)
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

      # Enforce store isolation
      if loc.respond_to?(:store_id) && loc.store_id.present? && active_integration.store_id.present? && loc.store_id != active_integration.store_id
        return nil
      end

      loc.zipcode.presence || loc.postal_code.presence
    end

    def resolve_payment_type(package)
      order = package.try(:order) || package.try(:owner)
      order = order.order if order.respond_to?(:order) && order.order.present?
      return 'Pre-paid' unless order.respond_to?(:payments)

      cod_active = order.payments.valid.any? do |p|
        p.payment_method&.type == 'Spree::PaymentMethod::DelhiveryCod'
      end
      has_online_session = order.respond_to?(:payment_sessions) &&
                           order.payment_sessions.where(status: %w[pending processing completed]).exists?
      cod_active && !has_online_session ? 'COD' : 'Pre-paid'
    rescue StandardError
      'Pre-paid'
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

      total_sum = quotes.sum { |q| q.total_amount || BigDecimal('0') }
      cod_sum = quotes.sum { |q| q.cod_fee || BigDecimal('0') }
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
        base_freight: quotes.sum { |q| q.base_freight || BigDecimal('0') },
        cod_fee: cod_sum,
        tax: quotes.sum { |q| q.tax || BigDecimal('0') },
        total_amount: total_sum,
        billing_zone: first.billing_zone,
        request_fingerprint: first.request_fingerprint,
        available: total_sum.positive?,
        source: first.source
      )
    end

    def build_estimate(service_level:, name:, cost:, currency:, quote:, parcel_result:)
      Spree::DeliveryRateProvider::Estimate.new(
        carrier: 'Delhivery',
        service_level: service_level,
        name: name,
        cost: cost,
        currency: currency,
        metadata: {
          'delhivery_mode' => service_level,
          'payment_type' => quote.payment_type,
          'chargeable_weight_grams' => parcel_result.total_chargeable_weight_grams,
          'actual_weight_grams' => parcel_result.total_actual_weight_grams.to_s('F'),
          'volumetric_weight_grams' => parcel_result.total_volumetric_weight_grams.to_s('F'),
          'allocation_fingerprint' => parcel_result.allocation_fingerprint,
          'quote_fingerprint' => quote.request_fingerprint,
          'quote_timestamp' => quote.quote_timestamp,
          'carrier_cod_fee' => quote.cod_fee&.to_s('F'),
          'estimated_carrier_cost' => quote.total_amount&.to_s('F'),
          'quote_source' => quote.source
        }.compact
      )
    end

    def explicit_merchant_fallback_rates(active_integration, currency, parcel_result, payment_type)
      out = []
      surf = active_integration.preferred_fallback_surface_rate.to_d
      exp = active_integration.preferred_fallback_express_rate.to_d
      if active_integration.preferred_enable_surface != false && surf.positive?
        out << Spree::DeliveryRateProvider::Estimate.new(
          carrier: 'Delhivery',
          service_level: 'Surface',
          name: 'Delhivery Surface',
          cost: surf.round(2),
          currency: currency,
          metadata: {
            'delhivery_mode' => 'Surface',
            'payment_type' => payment_type,
            'fallback' => true,
            'chargeable_weight_grams' => parcel_result.total_chargeable_weight_grams
          }
        )
      end
      if active_integration.preferred_enable_express != false && exp.positive?
        out << Spree::DeliveryRateProvider::Estimate.new(
          carrier: 'Delhivery',
          service_level: 'Express',
          name: 'Delhivery Express (Air)',
          cost: exp.round(2),
          currency: currency,
          metadata: {
            'delhivery_mode' => 'Express',
            'payment_type' => payment_type,
            'fallback' => true,
            'chargeable_weight_grams' => parcel_result.total_chargeable_weight_grams
          }
        )
      end
      out
    end

    def persist_package_provenance(package, parcel_result, rates)
      owner = package.respond_to?(:owner) ? package.owner : nil
      return unless owner.respond_to?(:metadata) && owner.respond_to?(:update_column) && owner.persisted?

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

      if target.present?
        integration_for(target) rescue nil || SpreeDelhivery::Integration.active.first
      else
        SpreeDelhivery::Integration.active.first
      end
    end
  end
end
