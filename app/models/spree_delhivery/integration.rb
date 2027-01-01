# frozen_string_literal: true

require 'base64'

module SpreeDelhivery
  class Integration < Spree::Integration
    DELHIVERY_LOGO_PATH = File.join(__dir__, '..', '..', 'assets', 'images', 'spree_delhivery', 'delhivery-icon.png')
    DELHIVERY_DATA_URI = "data:image/png;base64,#{Base64.strict_encode64(File.read(DELHIVERY_LOGO_PATH))}".freeze

    preference :api_token, :password
    preference :client_name, :string
    preference :pickup_location_name, :string
    preference :seller_gst_tin, :string
    preference :cod_surcharge, :decimal, default: 0.0
    preference :cod_pricing_mode, :string, default: 'fixed'
    preference :cod_min_flat_fee, :decimal, default: 0.0
    preference :cod_percentage_rate, :decimal, default: 0.0
    preference :cod_calculation_rule, :string, default: 'higher_of_flat_or_percentage'
    preference :cod_percentage_base, :string, default: 'order_total_before_cod'
    preference :cod_tax_inclusive, :boolean, default: true
    preference :cod_tax_rate_percent, :decimal, default: 0.0
    preference :cod_handling_fee, :decimal, default: 0.0
    preference :cod_contract_version, :string, default: 'v1'
    preference :cod_contract_effective_from, :string, default: ''
    preference :cod_quote_fallback_mode, :string, default: 'contract_rate'
    preference :cod_max_collectible_amount, :decimal, default: 0.0
    preference :cod_min_order_amount, :decimal, default: 0.0
    preference :test_mode, :boolean, default: false

    # P4 Shipping & Packaging Preferences
    preference :enable_surface, :boolean, default: true
    preference :enable_express, :boolean, default: true
    preference :live_quote_policy, :string, default: 'live_with_cache'
    preference :volumetric_divisor, :decimal, default: 5000.0
    preference :volumetric_rounding, :string, default: 'ceil'
    preference :rate_failure_policy, :string, default: 'fail_closed'
    preference :fallback_surface_rate, :decimal, default: 0.0
    preference :fallback_express_rate, :decimal, default: 0.0
    preference :missing_measurement_policy, :string, default: 'strict'
    preference :default_packaging_type, :string, default: 'Box'
    preference :multi_item_packing_strategy, :string, default: 'one_item_per_box'
    preference :protective_tare_weight_grams, :decimal, default: 0.0
    preference :protective_length_cm, :decimal, default: 0.0
    preference :protective_breadth_cm, :decimal, default: 0.0
    preference :protective_height_cm, :decimal, default: 0.0
    preference :default_package_profile_json, :text, default: ''
    preference :fallback_rate_table_json, :text, default: '[]'
    preference :fetch_transit_time, :boolean, default: true
    preference :require_packed_for_bare_products, :boolean, default: false
    preference :consistent_integer_dimensions, :boolean, default: true
    preference :enable_multi_parcel_manifestation, :boolean, default: true
    preference :quote_ttl_seconds, :integer, default: 900

    validates :preferred_api_token, :preferred_client_name, presence: true, if: :active?
    validates :preferred_cod_pricing_mode, inclusion: { in: SpreeDelhivery::CodPricing::Calculator::MODES }, allow_blank: true
    validates :preferred_cod_calculation_rule, inclusion: { in: SpreeDelhivery::CodPricing::Calculator::RULES }, allow_blank: true
    validates :preferred_cod_percentage_base, inclusion: { in: SpreeDelhivery::CodPricing::Calculator::BASES }, allow_blank: true
    validates :preferred_cod_quote_fallback_mode, inclusion: { in: SpreeDelhivery::CodPricing::Calculator::FALLBACK_MODES }, allow_blank: true
    validates :preferred_cod_percentage_rate, numericality: { greater_than_or_equal_to: 0, less_than: 100 }, allow_nil: true
    validates :preferred_cod_surcharge, :preferred_cod_min_flat_fee, :preferred_cod_handling_fee,
              :preferred_cod_tax_rate_percent, :preferred_cod_min_order_amount, :preferred_cod_max_collectible_amount,
              numericality: { greater_than_or_equal_to: 0 }, allow_nil: true

    after_save :ensure_delivery_profile_and_methods!, if: -> { active? }

    def self.integration_group
      'shipping'
    end

    def self.integration_name
      'Delhivery'
    end

    def self.logo_url
      DELHIVERY_DATA_URI
    end

    def self.docs_url
      'https://github.com/umeshravani/spree_delhivery/blob/spree-6/README.md'
    end

    def self.description
      'Express parcel delivery, automated AWB generation, and real-time tracking across India.'
    end

    def preferred_test_mode?
      preferred_test_mode
    end

    def cod_pricing_config
      {
        mode: preferred_cod_pricing_mode.presence || 'fixed',
        cod_surcharge: preferred_cod_surcharge,
        min_flat_fee: preferred_cod_min_flat_fee,
        percentage_rate: preferred_cod_percentage_rate,
        calculation_rule: preferred_cod_calculation_rule.presence || 'higher_of_flat_or_percentage',
        percentage_base: preferred_cod_percentage_base.presence || 'order_total_before_cod',
        tax_inclusive: preferred_cod_tax_inclusive.nil? ? true : preferred_cod_tax_inclusive,
        tax_rate_percent: preferred_cod_tax_rate_percent,
        handling_fee: preferred_cod_handling_fee,
        contract_version: preferred_cod_contract_version.presence || 'v1',
        contract_effective_from: preferred_cod_contract_effective_from,
        quote_fallback_mode: preferred_cod_quote_fallback_mode.presence || 'contract_rate',
        min_order_amount: preferred_cod_min_order_amount,
        max_collectible_amount: preferred_cod_max_collectible_amount
      }
    end

    def cod_pricing_calculator
      SpreeDelhivery::CodPricing::Calculator.new(cod_pricing_config)
    end

    def packaging_config
      default_profile = if preferred_default_package_profile_json.present?
                          JSON.parse(preferred_default_package_profile_json) rescue nil
                        end
      {
        volumetric_divisor: preferred_volumetric_divisor.presence || 5000,
        volumetric_rounding: preferred_volumetric_rounding.presence || 'ceil',
        missing_measurement_policy: preferred_missing_measurement_policy.presence || 'strict',
        default_packaging_type: preferred_default_packaging_type.presence || 'Box',
        multi_item_packing_strategy: preferred_multi_item_packing_strategy.presence || 'one_item_per_box',
        protective_tare_weight_grams: preferred_protective_tare_weight_grams || 0,
        protective_length_cm: preferred_protective_length_cm || 0,
        protective_breadth_cm: preferred_protective_breadth_cm || 0,
        protective_height_cm: preferred_protective_height_cm || 0,
        default_package_profile: default_profile,
        require_packed_for_bare_products: !!preferred_require_packed_for_bare_products,
        consistent_integer_dimensions: preferred_consistent_integer_dimensions.nil? ? true : !!preferred_consistent_integer_dimensions
      }
    end

    def amount_aware_carrier_quote?
      false
    end

    def fallback_rate_rules
      return [] if preferred_fallback_rate_table_json.blank?

      parsed = JSON.parse(preferred_fallback_rate_table_json)
      parsed.is_a?(Array) ? parsed : []
    rescue JSON::ParserError
      []
    end

    def preview_cod_pricing(order_total:, item_total: nil)
      cod_pricing_calculator.calculate(
        order_total_before_cod: order_total,
        item_total: item_total,
        quote_provider: SpreeDelhivery::CodPricing::QuoteProvider.new(client: nil, amount_aware: false)
      ).to_h
    end

    def preview_shipping_and_cod(origin_pin:, destination_pin:, parcel_result:, payment_type: 'Pre-paid', cod_amount: 0)
      primary = parcel_result.primary_parcel
      surface_quote = if preferred_enable_surface != false
                        client.calculate_rate_quote(
                          origin_pin: origin_pin,
                          destination_pin: destination_pin,
                          weight_in_grams: parcel_result.total_chargeable_weight_grams,
                          mode: 'S',
                          payment_type: payment_type,
                          length_cm: primary&.length_cm&.ceil,
                          breadth_cm: primary&.breadth_cm&.ceil,
                          height_cm: primary&.height_cm&.ceil,
                          packaging_type: parcel_result.packaging_type,
                          actual_weight_grams: parcel_result.total_actual_weight_grams,
                          volumetric_weight_grams: parcel_result.total_volumetric_weight_grams
                        )
                      end
      express_quote = if preferred_enable_express != false
                        client.calculate_rate_quote(
                          origin_pin: origin_pin,
                          destination_pin: destination_pin,
                          weight_in_grams: parcel_result.total_chargeable_weight_grams,
                          mode: 'E',
                          payment_type: payment_type,
                          length_cm: primary&.length_cm&.ceil,
                          breadth_cm: primary&.breadth_cm&.ceil,
                          height_cm: primary&.height_cm&.ceil,
                          packaging_type: parcel_result.packaging_type,
                          actual_weight_grams: parcel_result.total_actual_weight_grams,
                          volumetric_weight_grams: parcel_result.total_volumetric_weight_grams
                        )
                      end
      cod_preview = if payment_type.to_s.casecmp('cod').zero?
                      preview_cod_pricing(order_total: cod_amount, item_total: cod_amount)
                    end
      {
        parcel: parcel_result.to_h,
        surface: surface_quote&.to_h,
        express: express_quote&.to_h,
        cod_pricing: cod_preview
      }
    end

    def can_connect?
      return false if preferred_api_token.blank?
      return true if Rails.env.development? || Rails.env.test? || preferred_test_mode? || preferred_api_token.to_s.start_with?('test')

      client.check_pincode(store&.default_stock_location&.zipcode || '110001')
      true
    rescue StandardError => e
      self.connection_error_message = e.message
      false
    end

    def ensure_delivery_profile_and_methods!
      return unless store

      # Find or create single 'Delhivery' profile
      profile = Spree::DeliveryProfiles::Shipping.find_or_create_by!(name: 'Delhivery', store: store) do |p|
        p.default = true
      end
      profile.update!(default: true) unless profile.default?

      origin_group = profile.delivery_origin_groups.first_or_create!

      # 1. Delhivery Surface Method
      surface = Spree::DeliveryMethod.find_or_initialize_by(code: 'DELHIVERY_SURFACE', store: store)
      surface.name = 'Delhivery Surface' if surface.name.blank?
      surface.admin_name = 'Delhivery Surface' if surface.admin_name.blank?
      surface.delivery_profile = profile
      surface.delivery_origin_group = origin_group
      surface.rate_provider = 'SpreeDelhivery::DeliveryRateProvider'
      surface.fulfillment_provider = 'SpreeDelhivery::FulfillmentProvider'
      surface.available_to_sellers = true
      surface.storefront_visible = true
      surface.save!

      if surface.respond_to?(:services)
        surface_svc = surface.services.find_or_initialize_by(carrier: 'Delhivery', service: 'Surface')
        surface_svc.label = 'Delhivery Surface'
        surface_svc.position = 1
        surface_svc.save!
      end

      # 2. Delhivery Express Method
      express = Spree::DeliveryMethod.find_or_initialize_by(code: 'DELHIVERY_EXPRESS', store: store)
      express.name = 'Delhivery Express' if express.name.blank?
      express.admin_name = 'Delhivery Express' if express.admin_name.blank?
      express.delivery_profile = profile
      express.delivery_origin_group = origin_group
      express.rate_provider = 'SpreeDelhivery::DeliveryRateProvider'
      express.fulfillment_provider = 'SpreeDelhivery::FulfillmentProvider'
      express.available_to_sellers = true
      express.storefront_visible = true
      express.save!

      if express.respond_to?(:services)
        express_svc = express.services.find_or_initialize_by(carrier: 'Delhivery', service: 'Express')
        express_svc.label = 'Delhivery Express (Air)'
        express_svc.position = 1
        express_svc.save!
      end

      # 3. Ensure Delhivery COD Payment Method (clean name 'Cash on Delivery')
      cod = Spree::PaymentMethod::DelhiveryCod.find_or_initialize_by(type: 'Spree::PaymentMethod::DelhiveryCod', store: store)
      cod.name = 'Cash on Delivery'
      cod.active = true
      cod.storefront_visible = true
      cod.save!

      # 4. Do NOT overwrite blank stock locations with a hardcoded Delhi PIN; log diagnostics instead.
      missing_pin_locations = Spree::StockLocation.where(zipcode: [nil, '']).pluck(:id, :name)
      if missing_pin_locations.any?
        Rails.logger.warn("[SpreeDelhivery] StockLocations missing origin PIN: #{missing_pin_locations.inspect}")
      end

      # 5. Ensure store default delivery profile & reassign products on empty shipping profiles
      profile.update!(default: true) unless profile.default?
      empty_profile_ids = Spree::DeliveryProfiles::Shipping.where(store: store).select { |p| p.delivery_methods.empty? }.map(&:id)
      if empty_profile_ids.any?
        Spree::Product.where(store: store, delivery_profile_id: empty_profile_ids).update_all(delivery_profile_id: profile.id)
      end
      Spree::Product.where(store: store, delivery_profile_id: nil).update_all(delivery_profile_id: profile.id)

      # Remove obsolete separate profiles if they exist
      Spree::DeliveryProfiles::Shipping.where(store: store, name: ['Delhivery Express', 'Delhivery Surface']).where.not(id: profile.id).destroy_all
      profile
    rescue StandardError => e
      Rails.logger.warn("[SpreeDelhivery] Error ensuring delivery profile/methods: #{e.message}")
      raise e
    end

    def webhook_url
      return nil unless store
      base = store.formatted_url.presence || store.url_or_custom_domain.presence || "https://#{store.url}"
      "#{base.chomp('/')}/api/v3/webhooks/fulfillments/#{prefixed_id}"
    end

    def parse_webhook_event(raw_post, _headers)
      payload = JSON.parse(raw_post.to_s)
      SpreeDelhivery::TrackerEvent.from_webhook(payload)&.to_update_tracking_arguments
    rescue JSON::ParserError
      nil
    end

    def client
      @client ||= SpreeDelhivery::Client.new(
        api_token: preferred_api_token,
        client_name: preferred_client_name,
        test_mode: preferred_test_mode,
        store_key: store_id
      )
    end
  end
end
