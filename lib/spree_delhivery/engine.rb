# frozen_string_literal: true

require 'rails/engine'

module SpreeDelhivery
  class Engine < Rails::Engine
    require 'spree/core'
    isolate_namespace Spree
    engine_name 'spree_delhivery'

    initializer 'spree_delhivery.inflections', before: :set_autoload_paths do
      Rails.autoloaders.each do |autoloader|
        autoloader.inflector.inflect('spree_delhivery' => 'SpreeDelhivery')
      end
    end

    initializer 'spree_delhivery.append_migrations' do |app|
      unless app.root.to_s.match?(root.to_s)
        config.paths['db/migrate'].expanded.each do |expanded_path|
          app.config.paths['db/migrate'] << expanded_path
        end
      end
    end

    config.generators do |g|
      g.test_framework :rspec
    end

    config.to_prepare do
      SpreeDelhivery::TrackingCarrier.register!
      Dir.glob(File.join(File.dirname(__FILE__), '../../app/**/*_decorator*.rb')) do |c|
        load(c)
      end
    end

    config.after_initialize do
      SpreeDelhivery::TrackingCarrier.register!
      Spree.integrations << 'SpreeDelhivery::Integration' unless Spree.integrations.include?('SpreeDelhivery::Integration')
      Spree.delivery_rate_providers << SpreeDelhivery::DeliveryRateProvider unless Spree.delivery_rate_providers.include?(SpreeDelhivery::DeliveryRateProvider)
      Spree.fulfillment_providers << SpreeDelhivery::FulfillmentProvider unless Spree.fulfillment_providers.include?(SpreeDelhivery::FulfillmentProvider)

      if Rails.application.config.respond_to?(:spree) && Rails.application.config.spree.respond_to?(:payment_methods)
        payment_methods_registry = Rails.application.config.spree.payment_methods
        payment_methods_registry << Spree::PaymentMethod::DelhiveryCod unless payment_methods_registry.include?(Spree::PaymentMethod::DelhiveryCod)
      end

      require_relative '../../app/models/spree/adjusters/delhivery_cod_fee'
      if defined?(Spree.adjusters) && Spree.adjusters
        Spree.adjusters << Spree::Adjusters::DelhiveryCodFee unless Spree.adjusters.include?(Spree::Adjusters::DelhiveryCodFee)
      end
      if Rails.application.config.respond_to?(:spree) && Rails.application.config.spree.respond_to?(:adjusters) && Rails.application.config.spree.adjusters
        adjusters_registry = Rails.application.config.spree.adjusters
        adjusters_registry << Spree::Adjusters::DelhiveryCodFee unless adjusters_registry.include?(Spree::Adjusters::DelhiveryCodFee)
      end

      # Runtime guard: ensure Delhivery COD payment method is available on every store
      # Skip during asset precompilation (e.g. Docker build with SECRET_KEY_BASE_DUMMY=1)
      unless ENV['SECRET_KEY_BASE_DUMMY'].present?
        begin
          if ActiveRecord::Base.connection.table_exists?('spree_payment_methods') && ActiveRecord::Base.connection.table_exists?('spree_stores')
            Spree::Store.all.each do |store|
              cod = Spree::PaymentMethod::DelhiveryCod.find_or_initialize_by(type: 'Spree::PaymentMethod::DelhiveryCod', store: store)
              if cod.new_record?
                cod.name = 'Cash on Delivery (Delhivery COD)'
                cod.active = true
                cod.storefront_visible = true
                cod.save!
              end
            end
          end

          if defined?(Spree) && Spree.respond_to?(:hooks)
            Spree.hooks.register('carts.complete.validate') do |ctx|
              cart = ctx.respond_to?(:cart) ? ctx.cart : ctx[:cart]
              next unless cart.respond_to?(:fulfillments)

              cart.fulfillments.each do |fulfillment|
                rate = fulfillment.respond_to?(:selected_delivery_rate) ? fulfillment.selected_delivery_rate : nil
                next unless rate&.carrier.to_s.casecmp('Delhivery').zero?

                meta = rate.respond_to?(:metadata) && rate.metadata.is_a?(Hash) ? rate.metadata : {}
                dest_pin = cart.ship_address&.postal_code.presence || cart.ship_address&.zipcode.presence
                cod_selected = cart.respond_to?(:payments) && cart.payments.any? do |p|
                  !%w[invalid failed void].include?(p.state.to_s) &&
                    p.payment_method&.type == 'Spree::PaymentMethod::DelhiveryCod'
                end
                payment_type = cod_selected ? 'COD' : 'Pre-paid'

                parcel_result = nil
                if meta['allocation_fingerprint'].present? && fulfillment.respond_to?(:to_package)
                  integ = SpreeDelhivery::Integration.active.find_by(store: cart.store)
                  if integ
                    parcel_result = SpreeDelhivery::Packaging::ParcelCalculator.new(integ.packaging_config).calculate(fulfillment.to_package) rescue nil
                  end
                end

                if SpreeDelhivery::DeliveryRateProvider.quote_stale?(
                  meta,
                  parcel_result: parcel_result,
                  destination_pin: dest_pin,
                  payment_type: payment_type
                )
                  ctx.reject!('Your Delhivery shipping quote has expired or order details changed. Please refresh delivery rates before placing your order.')
                  break
                end
              end
            end
          end
        rescue StandardError => e
          Rails.logger.warn("[SpreeDelhivery] Error ensuring COD payment method: #{e.message}")
        end
      end
    end
  end
end
