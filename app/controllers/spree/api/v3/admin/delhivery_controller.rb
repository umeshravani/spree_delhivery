# frozen_string_literal: true

module Spree
  module Api
    module V3
      module Admin
        class DelhiveryController < Spree::Api::V3::Admin::BaseController
          before_action :authorize_delhivery_admin!

          def metadata
            token = params[:api_token].presence || integration&.preferred_api_token
            test_mode = if params[:test_mode].present?
                          ActiveModel::Type::Boolean.new.cast(params[:test_mode])
                        else
                          integration&.preferred_test_mode? || false
                        end

            profile_status = check_delhivery_profiles_status

            if token.blank?
              return render json: {
                connected: false,
                clients: [],
                pickup_locations: [],
                has_delhivery_profile: profile_status[:assigned],
                delhivery_info: profile_status
              }
            end

            client = SpreeDelhivery::Client.new(api_token: token, test_mode: test_mode)
            connected = client.check_pincode(current_store.default_stock_location&.zipcode || '110001')

            pickup_locations = client.fetch_pickup_locations
            clients = client.fetch_clients

            render json: {
              connected: connected,
              clients: clients,
              pickup_locations: pickup_locations,
              has_delhivery_profile: profile_status[:assigned],
              delhivery_info: profile_status
            }
          end

          def ensure_profiles
            integ = integration || SpreeDelhivery::Integration.find_or_initialize_by(store: current_store)
            integ.ensure_delivery_profile_and_methods!

            profile_status = check_delhivery_profiles_status

            render json: {
              success: true,
              has_delhivery_profile: profile_status[:assigned],
              delhivery_info: profile_status
            }
          rescue StandardError => e
            render json: { error: e.message }, status: :unprocessable_entity
          end

          # Read-only shipping + COD rate preview (never creates shipments, orders, or payments)
          def rate_preview
            integ = integration
            return render json: { error: 'Delhivery integration is not configured' }, status: :unprocessable_entity unless integ

            origin_pin = params[:origin_pin].presence
            if origin_pin.blank? && params[:stock_location_id].present?
              loc = current_store.stock_locations.find_by(id: params[:stock_location_id])
              origin_pin = loc&.zipcode.presence || loc&.postal_code.presence
            end
            origin_pin ||= current_store.default_stock_location&.zipcode.presence

            destination_pin = params[:destination_pin].to_s.strip
            return render json: { error: 'origin_pin and destination_pin are required' }, status: :unprocessable_entity if origin_pin.blank? || destination_pin.blank?

            calculator = SpreeDelhivery::Packaging::ParcelCalculator.new(integ.packaging_config)
            parcel_result = if params[:variant_id].present?
                              variant = Spree::Variant.joins(:product).where(spree_products: { store_id: current_store.id }).find_by(id: params[:variant_id])
                              return render json: { error: 'Variant not found in current store' }, status: :not_found unless variant

                              calculator.calculate([{ variant: variant, quantity: (params[:quantity] || 1).to_i }])
                            else
                              calculator.calculate(
                                manual_parcel: {
                                  weight: params[:weight],
                                  weight_unit: params[:weight_unit] || 'g',
                                  length: params[:length],
                                  breadth: params[:breadth] || params[:width],
                                  height: params[:height],
                                  dimensions_unit: params[:dimensions_unit] || 'cm',
                                  packaging_type: params[:packaging_type] || 'Box',
                                  quantity: (params[:quantity] || 1).to_i
                                }
                              )
                            end

            payment_type = params[:payment_type].to_s.casecmp('cod').zero? ? 'COD' : 'Pre-paid'
            cod_amount = BigDecimal((params[:cod_amount] || 0).to_s)
            preview = integ.preview_shipping_and_cod(
              origin_pin: origin_pin,
              destination_pin: destination_pin,
              parcel_result: parcel_result,
              payment_type: payment_type,
              cod_amount: cod_amount
            )

            render json: preview
          rescue SpreeDelhivery::Error => e
            render json: { error: e.message }, status: :unprocessable_entity
          end

          # Read-only shipping measurement coverage report for current store
          def measurement_coverage
            variants = Spree::Variant.joins(product: :stores)
                                     .where(spree_stores: { id: current_store.id }, deleted_at: nil)
                                     .where(spree_products: { deleted_at: nil, status: 'active' })
                                     .distinct

            total = variants.count
            missing_weight = variants.where('weight IS NULL OR weight <= 0').count
            missing_dims = variants.where('height IS NULL OR height <= 0 OR width IS NULL OR width <= 0 OR depth IS NULL OR depth <= 0').count
            invalid_locations = current_store.stock_locations.where(zipcode: [nil, '']).pluck(:id, :name)

            render json: {
              total_variants: total,
              missing_weight_count: missing_weight,
              missing_dimensions_count: missing_dims,
              complete_count: [total - [missing_weight, missing_dims].max, 0].max,
              stock_locations_missing_pin: invalid_locations.map { |id, name| { id: id, name: name } }
            }
          end

          # Read-only diagnostics for recent quote errors & configuration validation
          def diagnostics
            integ = integration
            render json: {
              configured: integ.present?,
              active: integ&.active? || false,
              test_mode: integ&.preferred_test_mode? || false,
              rate_failure_policy: integ&.preferred_rate_failure_policy || 'fail_closed',
              missing_measurement_policy: integ&.preferred_missing_measurement_policy || 'strict',
              recent_quote_errors: integ&.metadata&.dig('recent_quote_errors') || []
            }
          end

          private

          def authorize_delhivery_admin!
            return if current_api_user.nil? && respond_to?(:authorize_scope!) && authorize_scope!('read_orders')
            if respond_to?(:can?) && !can?(:manage, SpreeDelhivery::Integration) && !current_api_user&.spree_admin?
              render json: { error: 'Forbidden' }, status: :forbidden
            end
          rescue StandardError
            nil
          end

          def integration
            @integration ||= SpreeDelhivery::Integration.find_by(store: current_store)
          end

          def check_delhivery_profiles_status
            delhivery_profile = Spree::DeliveryProfile.find_by('LOWER(name) = ? AND store_id = ?', 'delhivery', current_store.id)

            delhivery_methods = Spree::DeliveryMethod.where(store_id: current_store.id).select do |m|
              m.name.to_s =~ /delhivery/i ||
                m.code.to_s =~ /delhivery/i ||
                m.rate_provider.to_s =~ /delhivery/i ||
                m.fulfillment_provider.to_s =~ /delhivery/i ||
                (m.respond_to?(:services) && m.services.any? { |s| s.carrier.to_s =~ /delhivery/i || s.service.to_s =~ /delhivery/i })
            end

            assigned = delhivery_profile.present? || delhivery_methods.any?
            profile_name = delhivery_profile&.name || delhivery_methods.first&.delivery_profile&.name || 'Delhivery'
            method_names = (delhivery_methods.map(&:name) + (delhivery_profile ? delhivery_profile.delivery_methods.pluck(:name) : [])).uniq

            {
              assigned: assigned,
              profile_name: profile_name,
              methods: method_names,
              is_default: delhivery_profile&.default? || false
            }
          end
        end
      end
    end
  end
end
