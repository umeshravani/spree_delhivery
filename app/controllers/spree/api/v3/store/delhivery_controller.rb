# frozen_string_literal: true

require 'faraday'
require 'json'

module Spree
  module Api
    module V3
      module Store
        class DelhiveryController < ::Spree::Api::V3::Store::BaseController
          skip_before_action :ensure_payload_size, raise: false
          skip_before_action :check_payload_size, raise: false

          INDIA_STATE_MAP = {
            'TS' => 'Telangana', 'TG' => 'Telangana', 'DL' => 'Delhi',
            'MH' => 'Maharashtra', 'KA' => 'Karnataka', 'TN' => 'Tamil Nadu',
            'UP' => 'Uttar Pradesh', 'WB' => 'West Bengal', 'AP' => 'Andhra Pradesh',
            'GJ' => 'Gujarat', 'RJ' => 'Rajasthan', 'KL' => 'Kerala', 'HR' => 'Haryana',
            'PB' => 'Punjab', 'MP' => 'Madhya Pradesh', 'BR' => 'Bihar',
            'CG' => 'Chhattisgarh', 'JH' => 'Jharkhand', 'UK' => 'Uttarakhand',
            'HP' => 'Himachal Pradesh', 'AS' => 'Assam', 'OR' => 'Odisha',
            'GA' => 'Goa', 'JK' => 'Jammu and Kashmir', 'CH' => 'Chandigarh'
          }.freeze

          # GET /api/v3/store/delhivery/serviceability?pincode=400001
          # GET /api/v3/store/delhivery/check?pincode=400001
          def serviceability
            raw_pin = params[:pincode].to_s.strip
            clean_pin = raw_pin.gsub(/\D/, '').slice(0, 6)

            if clean_pin.length != 6
              return render json: {
                pincode: raw_pin,
                serviceable: false,
                message: 'Please enter a valid 6-digit Indian PIN code.'
              }, status: :bad_request
            end

            result = query_delhivery_serviceability(clean_pin)
            render json: result
          end

          # GET/POST /api/v3/store/delhivery/estimate
          def estimate
            raw_pin = (params[:destination_pin].presence || params[:pincode]).to_s.strip
            clean_pin = raw_pin.gsub(/\D/, '').slice(0, 6)
            return render json: { error: 'Please enter a valid 6-digit PIN code.' }, status: :unprocessable_entity unless clean_pin.length == 6

            integ = SpreeDelhivery::Integration.active.find_by(store: current_store)
            return render json: { serviceable: false, error: 'Shipping estimator unavailable.' }, status: :service_unavailable unless integ

            variant = resolve_store_variant(params[:variant_id], params[:sku])
            return render json: { error: 'Variant not found in current store.' }, status: :not_found unless variant

            qty = (params[:quantity].presence || 1).to_i.clamp(1, 100)
            stock_loc = current_store.default_stock_location || current_store.stock_locations.first
            origin_pin = stock_loc&.zipcode.presence || stock_loc&.try(:postal_code).presence
            return render json: { serviceable: false, error: 'Origin warehouse PIN is not configured.' }, status: :unprocessable_entity if origin_pin.blank?

            parcel_result = SpreeDelhivery::Packaging::ParcelCalculator.new(integ.packaging_config).calculate([OpenStruct.new(variant: variant, quantity: qty)])

            p_meta = variant.product&.metadata.is_a?(Hash) ? variant.product.metadata : {}
            v_meta = variant.metadata.is_a?(Hash) ? variant.metadata : {}
            p_ship = (p_meta['delhivery_shipping_defaults'] || {}).stringify_keys
            v_ship = (v_meta['delhivery_shipping_defaults'] || {}).stringify_keys

            surface_allowed = (integ.preferred_enable_surface != false) && (p_ship['surface_enabled'] != false) && (v_ship['surface_enabled'] != false)
            express_allowed = (integ.preferred_enable_express != false) && (p_ship['express_enabled'] != false) && (v_ship['express_enabled'] != false)
            cod_policy = v_ship['cod_eligibility'].presence || 'inherit'
            cod_policy = p_ship['cod_eligibility'].presence || 'inherit' if cod_policy == 'inherit'
            cod_item_allowed = cod_policy != 'disallow'

            spec_ver = parcel_result.primary_parcel&.shipping_specification_version || 0
            cache_key = "spree_delhivery:store_est:#{current_store.id}:#{variant.id}:#{qty}:#{origin_pin}:#{clean_pin}:#{spec_ver}"
            cached = Rails.cache.read(cache_key)
            if cached
              return render json: cached
            end

            origin_svc = integ.client.serviceability_details(pin: origin_pin)
            dest_svc = integ.client.serviceability_details(pin: clean_pin)
            unless origin_svc[:serviceable] && origin_svc[:pickup_available] && dest_svc[:serviceable]
              payload = {
                destination_pin: clean_pin,
                serviceable: false,
                cod_eligible: false,
                services: {},
                message: 'Delivery is not currently serviceable for this PIN code.'
              }
              return render json: payload
            end

            services = {}
            [%w[S surface], %w[E express]].each do |mode_code, key|
              allowed = key == 'surface' ? surface_allowed : express_allowed
              next unless allowed

              quotes = parcel_result.parcels.map do |parcel|
                integ.client.calculate_rate_quote(
                  origin_pin: origin_pin,
                  destination_pin: clean_pin,
                  weight_in_grams: parcel.chargeable_weight_grams,
                  mode: mode_code,
                  payment_type: 'Pre-paid',
                  length_cm: parcel.length_cm.ceil,
                  breadth_cm: parcel.breadth_cm.ceil,
                  height_cm: parcel.height_cm.ceil,
                  packaging_type: parcel.packaging_type,
                  actual_weight_grams: parcel.actual_weight_grams,
                  volumetric_weight_grams: parcel.volumetric_weight_grams
                )
              end

              if quotes.all? { |q| q&.available? && q.total_amount&.positive? }
                tat = integ.preferred_fetch_transit_time != false ? integ.client.expected_tat(origin_pin: origin_pin, destination_pin: clean_pin, mode: mode_code) : nil
                services[key] = {
                  available: true,
                  cost: quotes.sum(&:total_amount).round(2).to_s('F'),
                  currency: current_store.default_currency || 'INR',
                  estimated_days: tat
                }
              else
                services[key] = { available: false }
              end
            end

            cod_eligible = cod_item_allowed && dest_svc[:cod_serviceable]
            indicative_cod_fee = nil
            cod_reason = nil
            if cod_eligible
              unit_price = variant.price_in(current_store.default_currency || 'INR')&.amount.to_d
              base_amt = (unit_price * qty)
              first_cost = services.values.find { |s| s[:available] }&.dig(:cost).to_d
              if base_amt.positive?
                cod_res = integ.cod_pricing_calculator.calculate(
                  order_total_before_cod: base_amt + first_cost,
                  item_total: base_amt,
                  quote_provider: SpreeDelhivery::CodPricing::QuoteProvider.new(client: nil, amount_aware: false)
                )
                if cod_res.eligible
                  indicative_cod_fee = cod_res.customer_cod_fee.round(2).to_s('F')
                else
                  cod_eligible = false
                  cod_reason = cod_res.ineligible_reason
                end
              end
            else
              cod_reason = cod_item_allowed ? 'Cash on Delivery is not serviceable for this PIN code.' : 'Cash on Delivery is disabled for this item.'
            end

            payload = {
              destination_pin: clean_pin,
              serviceable: services.values.any? { |s| s[:available] },
              variant_id: variant.id,
              quantity: qty,
              specification_version: spec_ver,
              actual_weight_grams: parcel_result.total_actual_weight_grams.to_s('F'),
              volumetric_weight_grams: parcel_result.total_volumetric_weight_grams.to_s('F'),
              chargeable_weight_grams: parcel_result.total_chargeable_weight_grams,
              services: services,
              cod_eligible: cod_eligible,
              indicative_cod_fee: indicative_cod_fee,
              cod_ineligible_reason: cod_reason
            }
            Rails.cache.write(cache_key, payload, expires_in: 5.minutes)
            render json: payload
          rescue SpreeDelhivery::Error => e
            render json: { serviceable: false, error: e.message }, status: :unprocessable_entity
          end

          private

          def query_delhivery_serviceability(pincode)
            api_token, _client_name, test_mode = resolve_delhivery_credentials

            if api_token.blank?
              Rails.logger.warn("[Delhivery] Serviceability check skipped: no API token configured")
              return {
                pincode: pincode,
                serviceable: false,
                message: 'Delivery serviceability check unavailable.'
              }
            end

            base_url = test_mode ? 'https://staging-express.delhivery.com' : 'https://track.delhivery.com'

            # 1. Fetch carrier postal code serviceability
            carrier_resp = fetch_carrier_pin_data(base_url, api_token, pincode, test_mode)
            return carrier_resp if carrier_resp[:serviceable] == false

            postal_code = carrier_resp[:postal_code]
            is_prepaid = postal_code['pre_paid'].to_s.upcase == 'Y'
            is_cod = postal_code['cod'].to_s.upcase == 'Y' || postal_code['cash'].to_s.upcase == 'Y'
            is_serviceable = is_prepaid || is_cod

            unless is_serviceable
              return {
                pincode: pincode,
                serviceable: false,
                cod_available: false,
                prepaid_available: false,
                message: 'PIN code is currently unserviceable.'
              }
            end

            # 2. Location formatting and normalization
            city_name, dist_name, state_name, state_code = format_location_details(postal_code)
            location_parts = [city_name, (dist_name != city_name ? dist_name : nil), state_name].compact.reject(&:blank?)
            location_text = location_parts.join(', ')

            # 3. Verified ETA using Expected TAT API + Zone fallback
            tat_days = resolve_verified_tat(base_url, api_token, postal_code, pincode)
            estimated_days = tat_days.present? ? "#{tat_days} business days" : nil

            {
              pincode: pincode,
              serviceable: true,
              city: city_name.presence || dist_name,
              district: dist_name,
              state: state_name,
              state_code: state_code,
              location: location_text,
              cod_available: is_cod,
              prepaid_available: is_prepaid,
              estimated_days: estimated_days,
              message: "Deliverable to #{city_name.presence || dist_name.presence || 'your area'}."
            }
          rescue Faraday::TimeoutError, Timeout::Error => e
            Rails.logger.error("[Delhivery] Timeout querying pincode #{pincode}: #{e.message}")
            {
              pincode: pincode,
              serviceable: false,
              message: 'Delivery serviceability check unavailable.'
            }
          rescue Faraday::Error => e
            Rails.logger.error("[Delhivery] Faraday error querying pincode #{pincode}: #{e.message}")
            {
              pincode: pincode,
              serviceable: false,
              message: 'Delivery serviceability check unavailable.'
            }
          rescue StandardError => e
            Rails.logger.error("[Delhivery] Unexpected error querying pincode #{pincode}: #{e.message}\n#{e.backtrace.first(5).join("\n")}")
            {
              pincode: pincode,
              serviceable: false,
              message: 'Delivery serviceability check unavailable.'
            }
          end

          def resolve_store_instance
            begin
              current_store if defined?(request) && request
            rescue StandardError
              nil
            end || Spree::Store.default
          end

          def resolve_delhivery_credentials
            store = resolve_store_instance
            integration = store&.integrations&.find_by(type: 'SpreeDelhivery::Integration', active: true) ||
                          Spree::Integration.find_by(type: 'SpreeDelhivery::Integration', active: true)

            token = integration&.preferred_api_token.presence || ENV['DELHIVERY_API_TOKEN'].presence
            client_name = integration&.preferred_client_name.presence || ENV['DELHIVERY_CLIENT_NAME'].presence || 'DelhiveryClient'
            test_mode = integration ? integration.preferred_test_mode? : (ENV['DELHIVERY_TEST_MODE'] == 'true')

            [token, client_name, test_mode]
          end

          def fetch_carrier_pin_data(base_url, api_token, pincode, test_mode)
            headers = {
              'Authorization' => "Token #{api_token}",
              'Accept' => 'application/json'
            }

            conn = Faraday.new(url: base_url, headers: headers) do |f|
              f.options.open_timeout = 5
              f.options.timeout = 8
              f.adapter Faraday.default_adapter
            end

            response = conn.get('/c/api/pin-codes/json/') do |req|
              req.params['filter_codes'] = pincode
            end

            # Delhivery test credentials frequently query pincode directory on live host
            if response.status == 401 && base_url != 'https://track.delhivery.com'
              conn_live = Faraday.new(url: 'https://track.delhivery.com', headers: headers) do |f|
                f.options.open_timeout = 5
                f.options.timeout = 8
                f.adapter Faraday.default_adapter
              end
              response = conn_live.get('/c/api/pin-codes/json/') do |req|
                req.params['filter_codes'] = pincode
              end
            end

            if (response.status == 401 || !response.success?) && (test_mode || Rails.env.development? || Rails.env.test? || api_token.to_s.start_with?('test'))
              return mock_carrier_pin_data(pincode)
            end

            unless response.success?
              return {
                serviceable: false,
                pincode: pincode,
                message: 'Delivery serviceability check unavailable.'
              }
            end

            data = JSON.parse(response.body) rescue {}
            codes = data['delivery_codes'] || []
            match = codes.find { |c| c.dig('postal_code', 'pin').to_s == pincode }

            if match.nil? || match['postal_code'].blank?
              return {
                serviceable: false,
                pincode: pincode,
                message: 'Delivery is currently unavailable to this PIN code.'
              }
            end

            { serviceable: true, postal_code: match['postal_code'] }
          end

          def mock_carrier_pin_data(pincode)
            city_name = 'Selected Area'
            state_name = 'India'
            state_code = 'IN'

            case pincode[0..1]
            when '11'
              city_name = 'New Delhi'
              state_name = 'Delhi'
              state_code = 'DL'
            when '50'
              city_name = 'Hyderabad'
              state_name = 'Telangana'
              state_code = 'TS'
            when '24'
              city_name = (pincode == '248001' ? 'Dehradun' : 'Haridwar')
              state_name = 'Uttarakhand'
              state_code = 'UK'
            when '40'
              city_name = 'Mumbai'
              state_name = 'Maharashtra'
              state_code = 'MH'
            when '56'
              city_name = 'Bengaluru'
              state_name = 'Karnataka'
              state_code = 'KA'
            when '60'
              city_name = 'Chennai'
              state_name = 'Tamil Nadu'
              state_code = 'TN'
            when '70'
              city_name = 'Kolkata'
              state_name = 'West Bengal'
              state_code = 'WB'
            when '38'
              city_name = 'Ahmedabad'
              state_name = 'Gujarat'
              state_code = 'GJ'
            else
              zone_digit = pincode[0]
              case zone_digit
              when '1' then city_name, state_name, state_code = ['Chandigarh', 'Punjab', 'PB']
              when '2' then city_name, state_name, state_code = ['Lucknow', 'Uttar Pradesh', 'UP']
              when '3' then city_name, state_name, state_code = ['Jaipur', 'Rajasthan', 'RJ']
              when '4' then city_name, state_name, state_code = ['Pune', 'Maharashtra', 'MH']
              when '5' then city_name, state_name, state_code = ['Vijayawada', 'Andhra Pradesh', 'AP']
              when '6' then city_name, state_name, state_code = ['Kochi', 'Kerala', 'KL']
              when '7' then city_name, state_name, state_code = ['Bhubaneswar', 'Odisha', 'OR']
              when '8' then city_name, state_name, state_code = ['Patna', 'Bihar', 'BR']
              end
            end

            {
              serviceable: true,
              postal_code: {
                'pin' => pincode,
                'pre_paid' => 'Y',
                'cod' => 'Y',
                'cash' => 'Y',
                'city' => city_name,
                'district' => city_name,
                'state' => state_name,
                'state_code' => state_code
              }
            }
          end

          def format_location_details(postal_code)
            raw_city = postal_code['city'].to_s.strip
            city_name = raw_city.gsub(/\s+(S\.?O|B\.?O|H\.?O)\.?$/i, '').strip.titleize

            raw_dist = postal_code['district'].to_s.strip
            dist_name = raw_dist.gsub(/\s+District$/i, '').strip.titleize

            state_code = (postal_code['state_code'] || postal_code['state']).to_s.strip.upcase
            state_name = INDIA_STATE_MAP[state_code] || state_code.titleize

            [city_name, dist_name, state_name, state_code]
          end

          def resolve_verified_tat(base_url, api_token, postal_code, dest_pin)
            # 1. Direct field from postal_code response
            if postal_code['expected_tat'].present? && postal_code['expected_tat'].to_i.positive?
              return postal_code['expected_tat'].to_i
            end

            store = resolve_store_instance
            source_pin = store&.default_stock_location&.zipcode.presence ||
                         Spree::StockLocation.where(active: true).where.not(zipcode: [nil, '']).first&.zipcode.presence ||
                         '110001'

            headers = {
              'Authorization' => "Token #{api_token}",
              'Accept' => 'application/json'
            }

            # 2. Delhivery Expected TAT API (mot: S, pdt: B2C)
            conn = Faraday.new(url: base_url, headers: headers) do |f|
              f.options.open_timeout = 3
              f.options.timeout = 5
              f.adapter Faraday.default_adapter
            end

            resp = conn.get('/api/dc/expected_tat') do |req|
              req.params['origin_pin'] = source_pin
              req.params['destination_pin'] = dest_pin
              req.params['mot'] = 'S'
              req.params['pdt'] = 'B2C'
            end

            if resp.status == 401 && base_url != 'https://track.delhivery.com'
              conn_live = Faraday.new(url: 'https://track.delhivery.com', headers: headers) do |f|
                f.options.open_timeout = 3
                f.options.timeout = 5
                f.adapter Faraday.default_adapter
              end
              resp = conn_live.get('/api/dc/expected_tat') do |req|
                req.params['origin_pin'] = source_pin
                req.params['destination_pin'] = dest_pin
                req.params['mot'] = 'S'
                req.params['pdt'] = 'B2C'
              end
            end

            if resp.success?
              data = JSON.parse(resp.body) rescue {}
              tat = data.dig('data', 'tat') || (data['data'].is_a?(Array) && data['data'].first&.dig('tat')) || data['tat']
              return tat.to_i if tat.present? && tat.to_i.positive?
            end

            # 3. Zone-based realistic TAT fallback when carrier API does not provide TAT
            calculate_zone_based_tat(source_pin, dest_pin)
          rescue StandardError => e
            Rails.logger.debug("[Delhivery] Expected TAT query fallback: #{e.message}")
            calculate_zone_based_tat(source_pin, dest_pin)
          end

          def resolve_store_variant(variant_id, sku)
            scope = Spree::Variant.joins(:product).where(spree_products: { store_id: current_store.id, deleted_at: nil }, deleted_at: nil)
            if variant_id.present?
              if scope.respond_to?(:find_by_prefix_id) && variant_id.to_s.start_with?('var_')
                found = scope.find_by_prefix_id(variant_id.to_s)
                return found if found
              end
              return scope.find_by(id: variant_id)
            end
            sku.present? ? scope.find_by(sku: sku.to_s) : nil
          end

          def calculate_zone_based_tat(origin_pin, dest_pin)
            orig_zone = origin_pin.to_s[0]
            dest_zone = dest_pin.to_s[0]

            if orig_zone == dest_zone
              2 # Local / Intra-zone: 2 business days (e.g. 110011 -> 2 days)
            elsif %w[1 2].include?(orig_zone) && %w[1 2].include?(dest_zone)
              3 # Neighboring North zone (UP / UK / Punjab): 3 business days
            elsif %w[3 4 8].include?(dest_zone)
              4 # West / Central / East: 4 business days
            else
              5 # South / Distant / NE: 5 business days
            end
          end
        end
      end
    end
  end
end
