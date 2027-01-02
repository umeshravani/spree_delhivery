# frozen_string_literal: true

require 'csv'

module Spree
  module Api
    module V3
      module Admin
        class DelhiveryController < Spree::Api::V3::Admin::BaseController
          scoped_resource :integrations

          before_action :authorize_delhivery_admin!

          VALID_WEIGHT_UNITS = %w[g kg lb oz].freeze
          VALID_DIMENSION_UNITS = %w[mm cm m in ft].freeze
          TRUTHY_DRY_RUN_VALUES = %w[1 true yes on t y].freeze
          FALSY_DRY_RUN_VALUES = %w[0 false no off f n].freeze
          ALLOWED_MEASUREMENT_BASES = %w[bare_product_measurements packed_parcel].freeze

          def metadata
            token = params[:api_token].presence || integration&.preferred_api_token
            test_mode = if params[:test_mode].present?
                          ActiveModel::Type::Boolean.new.cast(params[:test_mode])
                        else
                          integration&.preferred_test_mode? || false
                        end

            profile_status = check_delhivery_profiles_status

            status_cache_key = integration&.persisted? ? "spree_delhivery:status:#{integration.id}" : nil
            integ_meta = (status_cache_key && Rails.cache.read(status_cache_key)) || {}

            if token.blank?
              return render json: {
                connected: false,
                environment: test_mode ? 'staging' : 'production',
                last_connection_check_at: integ_meta['last_connection_check_at'],
                last_connection_ok: integ_meta['last_connection_ok'],
                last_quote_verified_at: integ_meta['last_quote_verified_at'],
                last_quote_ok: integ_meta['last_quote_ok'],
                recent_diagnostics_count: Array(integ_meta['recent_quote_errors']).size,
                clients: [],
                pickup_locations: [],
                has_delhivery_profile: profile_status[:assigned],
                delhivery_info: profile_status
              }
            end

            client = SpreeDelhivery::Client.new(api_token: token, test_mode: test_mode, store_key: current_store.id)
            connected = client.check_pincode(current_store.default_stock_location&.zipcode || '110001')

            if status_cache_key && params[:api_token].blank?
              integ_meta = integ_meta.merge(
                'last_connection_check_at' => Time.now.utc.iso8601,
                'last_connection_ok' => !!connected
              )
              Rails.cache.write(status_cache_key, integ_meta, expires_in: 30.days)
            end

            pickup_locations = client.fetch_pickup_locations
            clients = client.fetch_clients

            render json: {
              connected: connected,
              environment: test_mode ? 'staging' : 'production',
              last_connection_check_at: integ_meta['last_connection_check_at'],
              last_connection_ok: integ_meta['last_connection_ok'],
              last_quote_verified_at: integ_meta['last_quote_verified_at'],
              last_quote_ok: integ_meta['last_quote_ok'],
              recent_diagnostics_count: Array(integ_meta['recent_quote_errors']).size,
              clients: clients,
              pickup_locations: pickup_locations,
              has_delhivery_profile: profile_status[:assigned],
              delhivery_info: profile_status
            }
          rescue StandardError => e
            render json: {
              connected: false,
              error: e.message,
              clients: [],
              pickup_locations: [],
              has_delhivery_profile: check_delhivery_profiles_status[:assigned],
              delhivery_info: check_delhivery_profiles_status
            }, status: :ok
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

            origin_pin = params[:origin_pin].to_s.strip.presence
            if origin_pin.blank? && params[:stock_location_id].present?
              loc = current_store.stock_locations.find_by(id: params[:stock_location_id])
              origin_pin = loc&.zipcode.presence || loc&.postal_code.presence
            end
            origin_pin ||= current_store.default_stock_location&.zipcode.presence

            destination_pin = params[:destination_pin].to_s.strip
            return render json: { error: 'Origin PIN and Destination PIN are required' }, status: :unprocessable_entity if origin_pin.blank? || destination_pin.blank?

            origin_svc = integ.client.serviceability_details(pin: origin_pin)
            dest_svc = integ.client.serviceability_details(pin: destination_pin)

            calculator = SpreeDelhivery::Packaging::ParcelCalculator.new(integ.packaging_config)
            parcel_result = build_preview_parcel_result(calculator)

            payment_type = params[:payment_type].to_s.casecmp('cod').zero? ? 'COD' : 'Pre-paid'
            cod_amount = BigDecimal((params[:cod_amount] || 0).to_s)
            preview = integ.preview_shipping_and_cod(
              origin_pin: origin_pin,
              destination_pin: destination_pin,
              parcel_result: parcel_result,
              payment_type: payment_type,
              cod_amount: cod_amount
            )

            ttl = (integ.preferred_quote_ttl_seconds.presence || 900).to_i
            ttl = 900 if ttl <= 0
            now = Time.current

            if integ.persisted? && preview[:quotes].is_a?(Hash) && preview[:quotes].values.any? { |q| q[:available] && q[:http_status].to_i == 200 }
              status_cache_key = "spree_delhivery:status:#{integ.id}"
              imeta = Rails.cache.read(status_cache_key) || {}
              imeta['last_quote_verified_at'] = now.iso8601
              imeta['last_quote_ok'] = true
              Rails.cache.write(status_cache_key, imeta, expires_in: 30.days)
            end

            render json: preview.merge(
              origin_pin: origin_pin,
              destination_pin: destination_pin,
              origin_serviceable: origin_svc[:serviceable] && origin_svc[:pickup_available],
              destination_serviceable: dest_svc[:serviceable],
              destination_cod_serviceable: dest_svc[:cod_serviceable],
              volumetric_divisor: integ.packaging_config[:volumetric_divisor].to_f,
              quote_ttl_seconds: ttl,
              quote_timestamp: now.iso8601,
              quote_expires_at: (now + ttl.seconds).iso8601
            )
          rescue SpreeDelhivery::Error => e
            render json: { error: e.message }, status: :unprocessable_entity
          end

          # Read-only COD pricing simulator
          def cod_simulate
            integ = integration || SpreeDelhivery::Integration.new(store: current_store)
            order_total = BigDecimal((params[:order_total_before_cod].presence || '0').to_s)
            item_total = params[:item_total].present? ? BigDecimal(params[:item_total].to_s) : order_total

            calc = if params[:overrides].is_a?(ActionController::Parameters) || params[:overrides].is_a?(Hash)
                     ov = params[:overrides].to_unsafe_h.symbolize_keys
                     SpreeDelhivery::CodPricing::Calculator.new(integ.cod_pricing_config.merge(ov))
                   else
                     integ.cod_pricing_calculator
                   end

            result = calc.calculate(
              order_total_before_cod: order_total,
              item_total: item_total,
              quote_provider: SpreeDelhivery::CodPricing::QuoteProvider.new(client: nil, amount_aware: false)
            )

            render json: {
              simulation: result.to_h,
              amount_aware_verified: integ.respond_to?(:amount_aware_carrier_quote?) ? integ.amount_aware_carrier_quote? : false
            }
          rescue ArgumentError => e
            render json: { error: e.message }, status: :unprocessable_entity
          end

          # Read-only qualification testing multiple collectible amounts against carrier API
          def qualify_cod_capability
            integ = integration
            return render json: { error: 'Delhivery integration is not configured.' }, status: :unprocessable_entity unless integ

            origin_pin = params[:origin_pin].presence || current_store.default_stock_location&.zipcode
            destination_pin = params[:destination_pin].presence
            return render json: { error: 'Origin and destination PIN codes are required.' }, status: :unprocessable_entity if origin_pin.blank? || destination_pin.blank?

            report = SpreeDelhivery::CodPricing::CarrierCapability.qualify(
              client: integ.client,
              origin_pin: origin_pin,
              destination_pin: destination_pin,
              weight_in_grams: (params[:weight_in_grams].presence || 1000).to_i
            )
            render json: report
          end

          # Read-only shipping measurement coverage & packaging readiness report for current store
          def measurement_coverage
            variants = store_active_variants_scope
                       .includes(:product, :carton_package_type, option_values: :option_type)
                       .order('spree_products.name ASC, spree_variants.id ASC')

            total = variants.count
            missing_weight = variants.where('spree_variants.weight IS NULL OR spree_variants.weight <= 0').count
            missing_dims = variants.where(
              'spree_variants.height IS NULL OR spree_variants.height <= 0 OR ' \
              'spree_variants.width IS NULL OR spree_variants.width <= 0 OR ' \
              'spree_variants.depth IS NULL OR spree_variants.depth <= 0'
            ).count

            integ = integration
            pkg_config = integ&.packaging_config || {}
            has_protective = pkg_config[:protective_tare_weight_grams].to_d.positive? ||
                             pkg_config[:protective_length_cm].to_d.positive? ||
                             pkg_config[:protective_breadth_cm].to_d.positive? ||
                             pkg_config[:protective_height_cm].to_d.positive?

            readiness_counts = {
              'fully_packed_parcel' => 0,
              'verified_carton_profile' => 0,
              'estimated_packaging' => 0,
              'bare_product' => 0,
              'unresolved' => 0
            }

            filter = params[:filter].to_s
            query = params[:q].to_s.strip.downcase

            serialized_variants = []
            variants.find_each do |v|
              status = classify_variant_readiness(v, has_protective: has_protective)
              readiness_counts[status] += 1

              next if filter == 'unresolved' && status != 'unresolved'
              next if filter == 'bare_product' && status != 'bare_product'
              next if filter == 'verified' && !%w[fully_packed_parcel verified_carton_profile].include?(status)

              if query.present?
                hay = "#{v.sku} #{v.product&.name}".downcase
                next unless hay.include?(query)
              end

              next if serialized_variants.size >= 100

              serialized_variants << serialize_packaging_variant(v, status)
            end

            invalid_locations = current_store.stock_locations.where(zipcode: [nil, '']).pluck(:id, :name)
            package_types = if defined?(Spree::PackageType)
                              Spree::PackageType.where(store_id: current_store.id).order(:name).map do |pt|
                                {
                                  id: pt.id,
                                  prefixed_id: pt.respond_to?(:prefixed_id) ? pt.prefixed_id : pt.id.to_s,
                                  name: pt.name,
                                  kind: pt.kind,
                                  length: pt.length&.to_f,
                                  width: pt.width&.to_f,
                                  height: pt.height&.to_f,
                                  dimensions_unit: pt.dimensions_unit,
                                  weight: pt.weight&.to_f,
                                  max_weight: pt.max_weight&.to_f,
                                  weight_unit: pt.weight_unit,
                                  default: pt.default
                                }
                              end
                            else
                              []
                            end

            stock_locations = current_store.stock_locations.order(:name).map do |loc|
              {
                id: loc.id,
                name: loc.name,
                zipcode: loc.zipcode.presence || loc.try(:postal_code),
                default: loc.default
              }
            end

            verified_packaging_count = readiness_counts['fully_packed_parcel'] + readiness_counts['verified_carton_profile']
            measurement_coverage_count = [total - readiness_counts['unresolved'], 0].max

            render json: {
              total_variants: total,
              eligible_variants: total,
              missing_weight_count: missing_weight,
              missing_dimensions_count: missing_dims,
              measurement_coverage_count: measurement_coverage_count,
              verified_packaging_count: verified_packaging_count,
              bare_product_count: readiness_counts['bare_product'],
              estimated_packaging_count: readiness_counts['estimated_packaging'],
              unresolved_count: readiness_counts['unresolved'],
              complete_count: measurement_coverage_count,
              readiness_breakdown: readiness_counts,
              stock_locations_missing_pin: invalid_locations.map { |id, name| { id: id, name: name } },
              stock_locations: stock_locations,
              package_types: package_types,
              variants: serialized_variants
            }
          end

          def assign_packaging
            variant_ids = Array(params[:variant_ids]).map(&:to_i).uniq.reject(&:zero?)
            return render json: { error: 'variant_ids are required' }, status: :unprocessable_entity if variant_ids.empty?

            carton_id = params[:carton_package_type_id].presence
            if carton_id.present? && defined?(Spree::PackageType)
              carton = Spree::PackageType.where(store_id: current_store.id).find_by(id: carton_id)
              return render json: { error: 'PackageType not found in current store' }, status: :not_found unless carton
            end

            basis = params[:shipping_measurement_basis].presence
            if basis.present? && !%w[bare_product_measurements packed_parcel].include?(basis)
              return render json: { error: 'Invalid shipping_measurement_basis' }, status: :unprocessable_entity
            end

            dry_run = ActiveModel::Type::Boolean.new.cast(params[:dry_run])
            variants = store_active_variants_scope.where(id: variant_ids).to_a
            return render json: { error: 'No matching variants found in current store' }, status: :not_found if variants.empty?

            unless dry_run
              ActiveRecord::Base.transaction do
                variants.each do |v|
                  meta = (v.metadata || {}).deep_dup
                  meta['shipping_measurement_basis'] = basis if basis.present?
                  attrs = { metadata: meta }
                  attrs[:carton_package_type_id] = carton_id.present? ? carton_id.to_i : nil if v.respond_to?(:carton_package_type_id=)
                  v.update!(attrs)
                end
              end
            end

            render json: {
              dry_run: !!dry_run,
              updated_count: variants.size,
              variant_ids: variants.map(&:id),
              carton_package_type_id: carton_id&.to_i,
              shipping_measurement_basis: basis
            }
          end

          def export_packaging_csv
            variants = store_active_variants_scope.includes(:product, option_values: :option_type).order(:id)
            csv_data = ::CSV.generate(headers: true) do |csv|
              csv << %w[
                variant_id sku product_name options_text
                weight weight_unit height width depth dimensions_unit
                carton_package_type_id measurement_basis
              ]
              variants.find_each do |v|
                meta = v.metadata.is_a?(Hash) ? v.metadata : {}
                csv << [
                  v.id,
                  v.sku,
                  v.product&.name,
                  format_options(v),
                  v.weight&.to_s('F'),
                  v.weight_unit.presence || 'g',
                  v.height&.to_s('F'),
                  v.width&.to_s('F'),
                  v.depth&.to_s('F'),
                  v.dimensions_unit.presence || 'cm',
                  v.try(:carton_package_type_id),
                  meta['shipping_measurement_basis'].presence || 'bare_product_measurements'
                ]
              end
            end

            send_data csv_data, filename: "delhivery-packaging-#{current_store.code}.csv", type: 'text/csv'
          end

          def import_packaging_csv
            dry_run, valid_dry_run = parse_dry_run_param
            unless valid_dry_run
              return render json: {
                dry_run: false,
                valid: false,
                errors: ["Invalid dry_run value '#{params[:dry_run]}'. Allowed boolean values: true, false, 1, 0, yes, no."],
                candidate_count: 0,
                updated_count: 0
              }, status: :unprocessable_entity
            end

            raw_csv = params[:csv_content].presence || params[:file]&.read
            return render json: { error: 'csv_content or file is required' }, status: :unprocessable_entity if raw_csv.blank?

            rows = ::CSV.parse(raw_csv, headers: true)

            errors = []
            updates = []
            seen_ids = Set.new

            rows.each_with_index do |row, idx|
              line_no = idx + 2
              vid = row['variant_id'].to_s.strip
              if vid.blank?
                errors << "Line #{line_no}: variant_id is required"
                next
              end
              if seen_ids.include?(vid)
                errors << "Line #{line_no}: duplicate variant_id #{vid}"
                next
              end
              seen_ids << vid

              variant = store_active_variants_scope.find_by(id: vid)
              unless variant
                errors << "Line #{line_no}: variant #{vid} not found in current store"
                next
              end

              w = decimal_or_nil(row['weight'])
              h = decimal_or_nil(row['height'])
              wi = decimal_or_nil(row['width'])
              d = decimal_or_nil(row['depth'])
              wu = row['weight_unit'].to_s.strip.downcase.presence || 'g'
              du = row['dimensions_unit'].to_s.strip.downcase.presence || 'cm'

              unless VALID_WEIGHT_UNITS.include?(wu)
                errors << "Line #{line_no}: invalid weight_unit '#{wu}'"
                next
              end
              unless VALID_DIMENSION_UNITS.include?(du)
                errors << "Line #{line_no}: invalid dimensions_unit '#{du}'"
                next
              end
              unless positive?(w) && positive?(h) && positive?(wi) && positive?(d)
                errors << "Line #{line_no}: weight, height, width, and depth must be positive"
                next
              end

              carton_id = row['carton_package_type_id'].to_s.strip.presence
              if carton_id.present? && defined?(Spree::PackageType)
                unless Spree::PackageType.where(store_id: current_store.id).exists?(id: carton_id)
                  errors << "Line #{line_no}: carton_package_type_id #{carton_id} not found in current store"
                  next
                end
              end

              basis = row['measurement_basis'].to_s.strip.presence
              if basis.present? && !ALLOWED_MEASUREMENT_BASES.include?(basis)
                errors << "Line #{line_no}: invalid measurement_basis '#{basis}' (allowed: #{ALLOWED_MEASUREMENT_BASES.join(', ')})"
                next
              end

              updates << {
                variant: variant,
                weight: w,
                weight_unit: wu,
                height: h,
                width: wi,
                depth: d,
                dimensions_unit: du,
                carton_package_type_id: carton_id&.to_i,
                measurement_basis: basis
              }
            end

            if errors.any?
              return render json: { dry_run: dry_run, valid: false, errors: errors, candidate_count: 0, updated_count: 0 }, status: :unprocessable_entity
            end

            updated_count = 0
            unless dry_run
              ActiveRecord::Base.transaction do
                updates.each do |u|
                  v = u[:variant]
                  meta = (v.metadata || {}).deep_dup
                  meta['shipping_measurement_basis'] = u[:measurement_basis] if u[:measurement_basis].present?
                  meta['shipping_measurement_source'] = 'delhivery_csv_import'
                  attrs = {
                    weight: u[:weight],
                    weight_unit: u[:weight_unit],
                    height: u[:height],
                    width: u[:width],
                    depth: u[:depth],
                    dimensions_unit: u[:dimensions_unit],
                    metadata: meta
                  }
                  attrs[:carton_package_type_id] = u[:carton_package_type_id] if v.respond_to?(:carton_package_type_id=)
                  v.update!(attrs)
                  updated_count += 1
                end
              end
            end

            render json: {
              dry_run: dry_run,
              valid: true,
              candidate_count: updates.size,
              updated_count: updated_count,
              errors: []
            }
          rescue ::CSV::MalformedCSVError => e
            render json: { dry_run: true, valid: false, errors: ["Malformed CSV: #{e.message}"], candidate_count: 0, updated_count: 0 }, status: :unprocessable_entity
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
              recent_quote_errors: integ&.respond_to?(:metadata) ? (integ.metadata&.dig('recent_quote_errors') || []) : []
            }
          end

          private

          def parse_dry_run_param
            raw = params[:dry_run]
            return [true, true] if raw.nil? || raw.to_s.strip.empty?

            normalized = raw.to_s.strip.downcase
            return [true, true] if TRUTHY_DRY_RUN_VALUES.include?(normalized)
            return [false, true] if FALSY_DRY_RUN_VALUES.include?(normalized)

            [false, false]
          end

          def read_actions
            base = Spree::Api::V3::ScopedAuthorization::READ_ACTIONS +
                   %w[metadata diagnostics measurement_coverage export_packaging_csv rate_preview cod_simulate qualify_cod_capability]
            if action_name == 'import_packaging_csv'
              dry_run_val, valid = parse_dry_run_param
              base += ['import_packaging_csv'] if valid && dry_run_val
            end
            base
          end

          def authorize_delhivery_admin!
            return if current_api_key.present?

            ability_action = read_actions.include?(action_name) ? :read : :update
            authorize!(ability_action, Spree::Integration)
          end

          def integration
            @integration ||= SpreeDelhivery::Integration.find_by(store: current_store)
          end

          def store_active_variants_scope
            Spree::Variant.joins(:product)
                          .where(spree_products: { store_id: current_store.id, deleted_at: nil, status: 'active' }, deleted_at: nil)
          end

          def build_preview_parcel_result(calculator)
            if params[:variant_id].present?
              variant = Spree::Variant.joins(:product).where(spree_products: { store_id: current_store.id }).find_by(id: params[:variant_id])
              raise SpreeDelhivery::UnresolvedMeasurementError, 'Variant not found in current store' unless variant

              calculator.calculate([{ variant: variant, quantity: (params[:quantity] || 1).to_i.clamp(1, 100) }])
            elsif params[:parcels].is_a?(Array) && params[:parcels].any?
              manual_variant_struct = Struct.new(:sku, :weight, :weight_unit, :depth, :width, :height, :dimensions_unit, :metadata, keyword_init: true)
              items = params[:parcels].each_with_index.map do |p, idx|
                {
                  variant: manual_variant_struct.new(
                    sku: "MANUAL-P#{idx + 1}",
                    weight: p[:weight],
                    weight_unit: p[:weight_unit].presence || 'g',
                    depth: p[:length],
                    width: p[:breadth] || p[:width],
                    height: p[:height],
                    dimensions_unit: p[:dimensions_unit].presence || 'cm',
                    metadata: { 'shipping_measurement_basis' => 'packed_parcel' }
                  ),
                  quantity: (p[:quantity] || 1).to_i.clamp(1, 100)
                }
              end
              calculator.calculate(items)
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
                  quantity: (params[:quantity] || 1).to_i.clamp(1, 100)
                }
              )
            end
          end

          def classify_variant_readiness(variant, has_protective:)
            has_w = positive?(variant.weight)
            has_d = positive?(variant.height) && positive?(variant.width) && positive?(variant.depth)
            return 'unresolved' unless has_w && has_d

            meta = variant.metadata.is_a?(Hash) ? variant.metadata : {}
            return 'fully_packed_parcel' if meta['shipping_measurement_basis'] == 'packed_parcel' || meta['delhivery_parcel_override'].is_a?(Hash)

            carton = variant.try(:carton_package_type)
            if carton && positive?(carton.length) && positive?(carton.width) && positive?(carton.height)
              return 'verified_carton_profile'
            end

            return 'estimated_packaging' if has_protective || carton.present?

            'bare_product'
          end

          def serialize_packaging_variant(variant, readiness_status)
            meta = variant.metadata.is_a?(Hash) ? variant.metadata : {}
            {
              id: variant.id,
              prefixed_id: variant.respond_to?(:prefixed_id) ? variant.prefixed_id : variant.id.to_s,
              product_id: variant.product_id,
              product_name: variant.product&.name,
              sku: variant.sku,
              options_text: format_options(variant),
              weight: variant.weight&.to_f,
              weight_unit: variant.weight_unit.presence || 'g',
              height: variant.height&.to_f,
              width: variant.width&.to_f,
              depth: variant.depth&.to_f,
              dimensions_unit: variant.dimensions_unit.presence || 'cm',
              carton_package_type_id: variant.try(:carton_package_type_id),
              shipping_measurement_basis: meta['shipping_measurement_basis'].presence || 'bare_product_measurements',
              readiness_status: readiness_status
            }
          end

          def format_options(variant)
            variant.option_values.map do |ov|
              ot_label = ov.option_type&.respond_to?(:label) ? ov.option_type.label : ov.option_type&.name
              ov_label = ov.respond_to?(:label) ? ov.label : ov.name
              "#{ot_label || ov.option_type&.name}: #{ov_label || ov.name}"
            end.join(', ')
          end

          def decimal_or_nil(val)
            return nil if val.nil? || val.to_s.strip.empty?

            BigDecimal(val.to_s)
          rescue ArgumentError
            nil
          end

          def positive?(val)
            val.present? && BigDecimal(val.to_s).positive?
          rescue ArgumentError
            false
          end

          def check_delhivery_profiles_status
            delhivery_profile = Spree::DeliveryProfiles::Shipping.where(store: current_store).find_by('LOWER(name) = ?', 'delhivery') ||
                                Spree::DeliveryProfile.where(store_id: current_store.id).find_by('LOWER(name) = ?', 'delhivery')

            delhivery_methods = Spree::DeliveryMethod.where(store_id: current_store.id).select do |m|
              m.rate_provider == 'SpreeDelhivery::DeliveryRateProvider' ||
                m.fulfillment_provider == 'SpreeDelhivery::FulfillmentProvider' ||
                m.code.to_s.start_with?('DELHIVERY_')
            end

            surface_ok = delhivery_methods.any? { |m| m.code == 'DELHIVERY_SURFACE' || m.name.to_s =~ /surface/i }
            express_ok = delhivery_methods.any? { |m| m.code == 'DELHIVERY_EXPRESS' || m.name.to_s =~ /express/i }
            cod_ok = Spree::PaymentMethod::DelhiveryCod.where(store_id: current_store.id).exists?

            assigned = delhivery_profile.present? && delhivery_methods.any?
            profile_name = delhivery_profile&.name || delhivery_methods.first&.delivery_profile&.name || 'Delhivery'
            method_names = (delhivery_methods.map(&:name) + (delhivery_profile ? delhivery_profile.delivery_methods.pluck(:name) : [])).uniq

            {
              assigned: assigned,
              profile_name: profile_name,
              methods: method_names,
              is_default: delhivery_profile&.default? || false,
              surface_configured: surface_ok,
              express_configured: express_ok,
              cod_configured: cod_ok
            }
          end
        end
      end
    end
  end
end
