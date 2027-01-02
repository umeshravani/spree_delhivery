# frozen_string_literal: true

module Spree
  module Api
    module V3
      module Admin
        class DelhiveryPackagingController < Spree::Api::V3::Admin::BaseController
          scoped_resource :integrations

          before_action :authorize_delhivery_admin!

          TRUTHY_DRY_RUN_VALUES = %w[1 true yes on t y].freeze
          FALSY_DRY_RUN_VALUES = %w[0 false no off f n].freeze
          SORTABLE_SPEC_COLUMNS = %w[code name version updated_at packed_weight_grams].freeze

          def specifications
            scope = SpreeDelhivery::ShippingSpecification
                    .for_store(current_store)
                    .includes(:package_type, :revisions)

            if params[:q].present?
              q = "%#{ActiveRecord::Base.sanitize_sql_like(params[:q].to_s.strip)}%"
              scope = scope.where('code ILIKE ? OR name ILIKE ?', q, q)
            end

            if params[:active].present?
              scope = scope.where(active: ActiveModel::Type::Boolean.new.cast(params[:active]))
            end
            scope = scope.where(packaging_type: params[:packaging_type].to_s.downcase) if params[:packaging_type].present?
            scope = scope.where(measurement_basis: params[:measurement_basis].to_s) if params[:measurement_basis].present?

            sort_col = SORTABLE_SPEC_COLUMNS.include?(params[:sort_by].to_s) ? params[:sort_by].to_s : 'code'
            sort_dir = params[:sort_dir].to_s.downcase == 'desc' ? 'DESC' : 'ASC'
            scope = scope.order(Arel.sql("#{sort_col} #{sort_dir}"))

            page = (params[:page].presence || 1).to_i.clamp(1, 10_000)
            per_page = (params[:per_page].presence || 25).to_i.clamp(1, 200)
            total_count = scope.count
            specs = scope.offset((page - 1) * per_page).limit(per_page)

            spec_ids = specs.map(&:id)
            rules_counts = SpreeDelhivery::PackagingRule.where(shipping_specification_id: spec_ids).group(:shipping_specification_id).count
            overrides_counts = SpreeDelhivery::VariantPackagingOverride.where(shipping_specification_id: spec_ids).group(:shipping_specification_id).count

            rules = SpreeDelhivery::PackagingRule
                    .for_store(current_store)
                    .includes(:shipping_specification, :match_product_type, :match_product)
                    .ordered

            package_types = Spree::PackageType.where(store_id: [nil, current_store.id]).order(:name)
            product_types = Spree::ProductType.where(store_id: [nil, current_store.id]).order(:name)

            render json: {
              specifications: specs.map do |s|
                serialize_spec(s, rules_count: rules_counts[s.id] || 0, overrides_count: overrides_counts[s.id] || 0)
              end,
              meta: {
                page: page,
                per_page: per_page,
                total_count: total_count,
                total_pages: (total_count.to_f / per_page).ceil
              },
              rules: rules.map { |r| serialize_rule(r) },
              package_types: package_types.map { |pt| serialize_package_type(pt) },
              product_types: product_types.map { |pt| { id: pt.id, name: pt.name } }
            }
          end

          def show_specification
            spec = SpreeDelhivery::ShippingSpecification.for_store(current_store).includes(:package_type, :revisions).find(params[:id])
            rules_count = spec.packaging_rules.count
            overrides_count = spec.variant_overrides.count
            revisions = spec.revisions.order(version: :desc).limit(50).map do |rev|
              {
                id: rev.id,
                version: rev.version,
                snapshot: rev.snapshot,
                changed_by: rev.changed_by,
                change_reason: rev.change_reason,
                created_at: rev.created_at&.iso8601
              }
            end

            render json: {
              specification: serialize_spec(spec, rules_count: rules_count, overrides_count: overrides_count),
              revisions: revisions
            }
          end

          def create_specification
            attrs = normalized_specification_attributes.merge(store_id: current_store.id)
            spec = SpreeDelhivery::ShippingSpecification.new(attrs)
            if spec.save
              render json: { specification: serialize_spec(spec) }, status: :created
            else
              render json: { error: spec.errors.full_messages.join(', '), errors: spec.errors.full_messages }, status: :unprocessable_entity
            end
          rescue SpreeDelhivery::Error => e
            render json: { error: e.message }, status: :unprocessable_entity
          end

          def update_specification
            spec = SpreeDelhivery::ShippingSpecification.for_store(current_store).find(params[:id])
            if spec.update(normalized_specification_attributes)
              render json: { specification: serialize_spec(spec.reload) }
            else
              render json: { error: spec.errors.full_messages.join(', '), errors: spec.errors.full_messages }, status: :unprocessable_entity
            end
          rescue SpreeDelhivery::Error => e
            render json: { error: e.message }, status: :unprocessable_entity
          end

          def duplicate_specification
            source = SpreeDelhivery::ShippingSpecification.for_store(current_store).find(params[:id])
            base_code = "#{source.code}-COPY"
            candidate_code = base_code
            suffix = 2
            while SpreeDelhivery::ShippingSpecification.for_store(current_store).exists?(code: candidate_code)
              candidate_code = "#{base_code}-#{suffix}"
              suffix += 1
            end

            copy = source.dup
            copy.code = candidate_code
            copy.name = "#{source.name} (Copy)"
            copy.version = 1
            copy.metadata = { 'change_reason' => "duplicated_from:#{source.code}" }
            copy.save!

            render json: { specification: serialize_spec(copy) }, status: :created
          end

          def destroy_specification
            spec = SpreeDelhivery::ShippingSpecification.for_store(current_store).find(params[:id])
            rules_count = spec.packaging_rules.count
            overrides_count = spec.variant_overrides.count

            if (rules_count + overrides_count).positive?
              reassign_id = params[:reassign_to_specification_id].presence
              if reassign_id.blank?
                return render json: {
                  error: "Specification '#{spec.code}' is referenced by #{rules_count} rule(s) and #{overrides_count} variant override(s). Select a replacement specification to reassign before deleting.",
                  rules_count: rules_count,
                  overrides_count: overrides_count
                }, status: :unprocessable_entity
              end

              replacement = SpreeDelhivery::ShippingSpecification.for_store(current_store).find(reassign_id)
              if replacement.id == spec.id
                return render json: { error: 'Replacement specification must be different from the deleted specification.' }, status: :unprocessable_entity
              end

              ActiveRecord::Base.transaction do
                spec.packaging_rules.update_all(shipping_specification_id: replacement.id, updated_at: Time.current)
                spec.variant_overrides.update_all(shipping_specification_id: replacement.id, updated_at: Time.current)
                spec.destroy!
              end
              return render json: { deleted: true, reassigned_to_specification_id: replacement.id }
            end

            if spec.destroy
              render json: { deleted: true }
            else
              render json: { error: spec.errors.full_messages.join(', ') }, status: :unprocessable_entity
            end
          end

          def builder_context
            product_types = Spree::ProductType.where(store_id: [nil, current_store.id]).order(:name)
            products_scope = Spree::Product.where(store_id: current_store.id, deleted_at: nil).order(:name)
            if params[:q].present?
              q = "%#{ActiveRecord::Base.sanitize_sql_like(params[:q].to_s.strip)}%"
              products_scope = products_scope.where('name ILIKE ? OR slug ILIKE ?', q, q)
            end
            products = products_scope.limit(100)

            option_types = if defined?(Spree::OptionType)
                             store_ot_ids = Spree::OptionValue
                                            .joins(variants: :product)
                                            .where(spree_products: { store_id: current_store.id, deleted_at: nil })
                                            .distinct
                                            .pluck(:option_type_id)
                             Spree::OptionType.where(id: store_ot_ids).includes(:option_values).order(:position, :name).map do |ot|
                               {
                                 id: ot.id,
                                 name: ot.name,
                                 presentation: ot.presentation.presence || ot.name,
                                 values: ot.option_values.order(:position, :name).map do |ov|
                                   { id: ov.id, name: ov.name, presentation: ov.presentation.presence || ov.name }
                                 end
                               }
                             end
                           else
                             []
                           end

            package_types = Spree::PackageType.where(store_id: [nil, current_store.id]).order(:name)
            specs = SpreeDelhivery::ShippingSpecification.for_store(current_store).active.order(:code)

            render json: {
              product_types: product_types.map { |pt| { id: pt.id, name: pt.name } },
              products: products.map { |p| { id: p.id, name: p.name, slug: p.slug, product_type_id: p.product_type_id } },
              option_types: option_types,
              package_types: package_types.map { |pt| serialize_package_type(pt) },
              specifications: specs.map { |s| { id: s.id, code: s.code, name: s.name, version: s.version, packaging_type: s.packaging_type } }
            }
          end

          def create_rule
            rule = SpreeDelhivery::PackagingRule.new(rule_params.merge(store_id: current_store.id))
            if rule.save
              render json: { rule: serialize_rule(rule) }, status: :created
            else
              render json: { error: rule.errors.full_messages.join(', '), errors: rule.errors.full_messages }, status: :unprocessable_entity
            end
          end

          def update_rule
            rule = SpreeDelhivery::PackagingRule.for_store(current_store).find(params[:id])
            if rule.update(rule_params)
              render json: { rule: serialize_rule(rule.reload) }
            else
              render json: { error: rule.errors.full_messages.join(', '), errors: rule.errors.full_messages }, status: :unprocessable_entity
            end
          end

          def destroy_rule
            rule = SpreeDelhivery::PackagingRule.for_store(current_store).find(params[:id])
            rule.destroy!
            render json: { deleted: true }
          end

          def impact_preview
            resolver = SpreeDelhivery::Packaging::SpecificationResolver.new(store: current_store)
            preview = resolver.preview_impact(
              rule_attrs: rule_params.to_h.symbolize_keys,
              candidate_rule_id: params[:rule_id].presence
            )
            render json: preview
          end

          def coverage_grouped
            resolver = SpreeDelhivery::Packaging::SpecificationResolver.new(store: current_store)
            data = resolver.grouped_coverage(coverage_filter_params)
            render json: data
          end

          def coverage_variants
            resolver = SpreeDelhivery::Packaging::SpecificationResolver.new(store: current_store)
            data = resolver.variants_coverage(coverage_filter_params)
            render json: data
          end

          def bulk_assign
            spec = SpreeDelhivery::ShippingSpecification.for_store(current_store).find(params.require(:shipping_specification_id))
            variant_ids = Array(params[:variant_ids]).map(&:to_i).uniq
            return render json: { error: 'variant_ids cannot be empty' }, status: :unprocessable_entity if variant_ids.empty?

            locked = ActiveModel::Type::Boolean.new.cast(params[:locked]) || false
            reason = params[:reason].presence || 'bulk_admin_assignment'
            assigned = 0

            variants = Spree::Variant.joins(:product)
                                     .where(spree_products: { store_id: current_store.id })
                                     .where(id: variant_ids)

            variants.find_each do |variant|
              ov = SpreeDelhivery::VariantPackagingOverride.find_or_initialize_by(
                store_id: current_store.id,
                variant_id: variant.id
              )
              ov.assign_attributes(
                resolution_mode: 'specification',
                shipping_specification: spec,
                locked: locked,
                reason: reason
              )
              ov.save!
              assigned += 1
            end

            render json: { assigned_count: assigned, shipping_specification_id: spec.id, version: spec.version }
          end

          def bulk_action
            action_type = params.require(:action_type).to_s
            variant_ids = Array(params[:variant_ids]).map(&:to_i).uniq.reject(&:zero?)
            return render json: { error: 'variant_ids cannot be empty' }, status: :unprocessable_entity if variant_ids.empty?

            variants = Spree::Variant.joins(:product)
                                     .where(spree_products: { store_id: current_store.id })
                                     .where(id: variant_ids)
            affected = 0

            ActiveRecord::Base.transaction do
              case action_type
              when 'assign_spec'
                spec = SpreeDelhivery::ShippingSpecification.for_store(current_store).find(params.require(:shipping_specification_id))
                locked = ActiveModel::Type::Boolean.new.cast(params[:locked]) || false
                variants.find_each do |v|
                  ov = SpreeDelhivery::VariantPackagingOverride.find_or_initialize_by(store_id: current_store.id, variant_id: v.id)
                  ov.assign_attributes(resolution_mode: 'specification', shipping_specification: spec, locked: locked, reason: params[:reason].presence || 'bulk_action')
                  ov.save!
                  affected += 1
                end
              when 'remove_override'
                affected = SpreeDelhivery::VariantPackagingOverride.for_store(current_store).where(variant_id: variants.select(:id)).delete_all
              when 'lock', 'unlock'
                lock_val = (action_type == 'lock')
                affected = SpreeDelhivery::VariantPackagingOverride.for_store(current_store).where(variant_id: variants.select(:id)).update_all(locked: lock_val, updated_at: Time.current)
              else
                return render json: { error: "Unsupported action_type '#{action_type}'" }, status: :unprocessable_entity
              end
            end

            render json: { action_type: action_type, affected_count: affected }
          end

          def export_portable
            svc = SpreeDelhivery::Packaging::PortablePackagingService.new(store: current_store)
            format_type = params[:format_type].to_s.downcase == 'csv' ? 'csv' : 'json'

            if format_type == 'csv'
              send_data svc.export_csv,
                        filename: "delhivery-shipping-specifications-#{current_store.id}.csv",
                        type: 'text/csv; charset=utf-8'
            else
              render json: svc.export_json
            end
          end

          def export_template
            svc = SpreeDelhivery::Packaging::PortablePackagingService.new(store: current_store)
            format_type = params[:format_type].to_s.downcase == 'csv' ? 'csv' : 'json'

            if format_type == 'csv'
              send_data svc.blank_template_csv,
                        filename: 'delhivery-shipping-specifications-template.csv',
                        type: 'text/csv; charset=utf-8'
            else
              render json: svc.blank_template_json
            end
          end

          def import_portable
            dry_run_val, valid_bool = parse_dry_run_param
            unless valid_bool
              return render json: { error: 'Invalid dry_run parameter. Use true or false.' }, status: :unprocessable_entity
            end

            conflict_policy = params[:conflict_policy].presence || 'overwrite'
            svc = SpreeDelhivery::Packaging::PortablePackagingService.new(store: current_store)
            result = if params[:csv].present?
                       svc.import_csv(csv_text: params[:csv].to_s, dry_run: dry_run_val, conflict_policy: conflict_policy)
                     else
                       payload = params[:payload].is_a?(ActionController::Parameters) ? params[:payload].to_unsafe_h : params[:payload]
                       svc.import_json(payload: payload, dry_run: dry_run_val, conflict_policy: conflict_policy)
                     end

            status_code = result[:errors].any? ? :unprocessable_entity : :ok
            render json: result, status: status_code
          rescue JSON::ParserError, ArgumentError, CSV::MalformedCSVError => e
            render json: { error: e.message }, status: :unprocessable_entity
          end

          def product_shipping
            product = find_store_product(params[:product_id])
            integ = SpreeDelhivery::Integration.find_by(store: current_store)
            p_meta = product.metadata.is_a?(Hash) ? product.metadata : {}
            defaults = (p_meta['delhivery_shipping_defaults'] || {}).stringify_keys

            resolver = SpreeDelhivery::Packaging::SpecificationResolver.new(store: current_store)
            data = resolver.variants_coverage(product_id: product.id, per_page: 200)
            specs = SpreeDelhivery::ShippingSpecification.for_store(current_store).active.order(:code)

            variant_meta_by_id = Spree::Variant.where(product_id: product.id, deleted_at: nil).index_by(&:id)
            variants_payload = data[:variants].map do |v|
              vm = variant_meta_by_id[v[:id]]&.metadata
              vm = vm.is_a?(Hash) ? vm : {}
              v_ship = (vm['delhivery_shipping_defaults'] || {}).stringify_keys
              v.merge(
                cod_eligibility: v_ship['cod_eligibility'].presence || 'inherit',
                surface_enabled: v_ship.key?('surface_enabled') ? v_ship['surface_enabled'] : nil,
                express_enabled: v_ship.key?('express_enabled') ? v_ship['express_enabled'] : nil
              )
            end

            render json: {
              product: {
                id: product.id,
                prefixed_id: product.respond_to?(:prefixed_id) ? product.prefixed_id : product.id.to_s,
                name: product.name,
                product_type_id: product.product_type_id,
                product_type_name: product.try(:product_type)&.name
              },
              product_defaults: {
                cod_eligibility: defaults['cod_eligibility'].presence || 'inherit',
                surface_enabled: defaults.key?('surface_enabled') ? !!defaults['surface_enabled'] : true,
                express_enabled: defaults.key?('express_enabled') ? !!defaults['express_enabled'] : true
              },
              store_cod_strategy: {
                mode: integ&.preferred_cod_pricing_mode || 'fixed',
                cod_surcharge: integ&.preferred_cod_surcharge&.to_f || 0.0,
                surface_enabled: integ ? (integ.preferred_enable_surface != false) : true,
                express_enabled: integ ? (integ.preferred_enable_express != false) : true
              },
              specifications: specs.map { |s| { id: s.id, code: s.code, name: s.name, version: s.version, packaging_type: s.packaging_type } },
              variants: variants_payload
            }
          end

          def update_product_shipping
            product = find_store_product(params[:product_id])

            ActiveRecord::Base.transaction do
              if params[:product_defaults].is_a?(ActionController::Parameters) || params[:product_defaults].is_a?(Hash)
                pd = params[:product_defaults]
                cod_elig = pd[:cod_eligibility].to_s
                cod_elig = 'inherit' unless %w[inherit allow disallow].include?(cod_elig)

                p_meta = product.metadata.is_a?(Hash) ? product.metadata.dup : {}
                p_meta['delhivery_shipping_defaults'] = {
                  'cod_eligibility' => cod_elig,
                  'surface_enabled' => ActiveModel::Type::Boolean.new.cast(pd[:surface_enabled]),
                  'express_enabled' => ActiveModel::Type::Boolean.new.cast(pd[:express_enabled])
                }
                product.update!(metadata: p_meta)
              end

              Array(params[:variants]).each do |raw_item|
                v_raw = raw_item.respond_to?(:to_unsafe_h) ? raw_item.to_unsafe_h.symbolize_keys : raw_item.symbolize_keys
                variant = Spree::Variant.where(product_id: product.id, deleted_at: nil).find_by(id: v_raw[:id])
                next unless variant

                if v_raw.key?(:shipping_specification_id)
                  spec_id = v_raw[:shipping_specification_id].presence
                  if spec_id
                    spec = SpreeDelhivery::ShippingSpecification.for_store(current_store).find(spec_id)
                    ov = SpreeDelhivery::VariantPackagingOverride.find_or_initialize_by(store_id: current_store.id, variant_id: variant.id)
                    ov.assign_attributes(
                      resolution_mode: 'specification',
                      shipping_specification: spec,
                      locked: ActiveModel::Type::Boolean.new.cast(v_raw[:locked]),
                      reason: 'product_admin_override'
                    )
                    ov.save!
                  else
                    SpreeDelhivery::VariantPackagingOverride.for_store(current_store).where(variant_id: variant.id).delete_all
                  end
                elsif v_raw.key?(:locked)
                  SpreeDelhivery::VariantPackagingOverride.for_store(current_store).where(variant_id: variant.id).update_all(
                    locked: ActiveModel::Type::Boolean.new.cast(v_raw[:locked]),
                    updated_at: Time.current
                  )
                end

                if v_raw.key?(:cod_eligibility) || v_raw.key?(:surface_enabled) || v_raw.key?(:express_enabled)
                  v_meta = variant.metadata.is_a?(Hash) ? variant.metadata.dup : {}
                  v_ship = (v_meta['delhivery_shipping_defaults'] || {}).dup
                  if v_raw.key?(:cod_eligibility)
                    vcod = v_raw[:cod_eligibility].to_s
                    v_ship['cod_eligibility'] = %w[inherit allow disallow].include?(vcod) ? vcod : 'inherit'
                  end
                  v_ship['surface_enabled'] = ActiveModel::Type::Boolean.new.cast(v_raw[:surface_enabled]) if v_raw.key?(:surface_enabled) && !v_raw[:surface_enabled].nil?
                  v_ship['express_enabled'] = ActiveModel::Type::Boolean.new.cast(v_raw[:express_enabled]) if v_raw.key?(:express_enabled) && !v_raw[:express_enabled].nil?
                  v_meta['delhivery_shipping_defaults'] = v_ship
                  variant.update!(metadata: v_meta)
                end
              end
            end

            product_shipping
          end

          private

          def find_store_product(id_or_param)
            scope = Spree::Product.where(store_id: current_store.id, deleted_at: nil)
            if scope.respond_to?(:find_by_prefix_id) && id_or_param.to_s.start_with?('prod_')
              found = scope.find_by_prefix_id(id_or_param.to_s)
              return found if found
            end
            scope.find_by(id: id_or_param) || scope.find_by!(slug: id_or_param.to_s)
          end

          def read_actions
            base = Spree::Api::V3::ScopedAuthorization::READ_ACTIONS +
                   %w[specifications show_specification builder_context impact_preview coverage_grouped coverage_variants export_portable export_template product_shipping]
            if action_name == 'import_portable'
              dry_run_val, valid = parse_dry_run_param
              base += ['import_portable'] if valid && dry_run_val
            end
            base
          end

          def authorize_delhivery_admin!
            return if current_api_key.present?

            ability_action = read_actions.include?(action_name) ? :read : :update
            authorize!(ability_action, Spree::Integration)
          end

          def parse_dry_run_param
            return [true, true] if !params.key?(:dry_run) || params[:dry_run].nil? || params[:dry_run].to_s.strip.empty?

            raw = params[:dry_run].to_s.strip.downcase
            return [true, true] if TRUTHY_DRY_RUN_VALUES.include?(raw)
            return [false, true] if FALSY_DRY_RUN_VALUES.include?(raw)

            [true, false]
          end

          def coverage_filter_params
            {
              product_type_id: params[:product_type_id].presence,
              product_id: params[:product_id].presence,
              specification_id: params[:specification_id].presence,
              measurement_status: params[:measurement_status].presence,
              readiness_status: params[:readiness_status].presence,
              assignment_source: params[:assignment_source].presence,
              conflict_only: params[:conflict_only].presence,
              locked_only: params[:locked_only].presence,
              anomaly_only: params[:anomaly_only].presence,
              option_type: params[:option_type].presence,
              option_value: params[:option_value].presence,
              group_by_option_type: params[:group_by_option_type].presence,
              secondary_option_type: params[:secondary_option_type].presence,
              status: params[:status].presence,
              search: params[:search].presence,
              page: params[:page].presence,
              per_page: params[:per_page].presence
            }
          end

          def normalized_specification_attributes
            raw = params.require(:specification).permit(
              :code, :name, :active, :packaging_type, :package_type_id,
              :packed_length_cm, :packed_breadth_cm, :packed_height_cm, :packed_weight_grams,
              :tare_weight_grams, :protective_length_cm, :protective_breadth_cm, :protective_height_cm,
              :units_per_parcel, :measurement_basis, :notes,
              :length, :width, :height, :dimensions_unit,
              :packed_weight, :weight_unit, :empty_packaging_weight
            ).to_h

            dim_unit = raw.delete('dimensions_unit').presence || 'cm'
            w_unit = raw.delete('weight_unit').presence || 'g'

            if raw.key?('length') && raw['length'].present?
              raw['packed_length_cm'] = SpreeDelhivery::MeasurementConverter.to_centimeters!(raw.delete('length'), unit: dim_unit)
            else
              raw.delete('length')
            end

            if raw.key?('width') && raw['width'].present?
              raw['packed_breadth_cm'] = SpreeDelhivery::MeasurementConverter.to_centimeters!(raw.delete('width'), unit: dim_unit)
            else
              raw.delete('width')
            end

            if raw.key?('height') && raw['height'].present?
              raw['packed_height_cm'] = SpreeDelhivery::MeasurementConverter.to_centimeters!(raw.delete('height'), unit: dim_unit)
            else
              raw.delete('height')
            end

            if raw.key?('packed_weight') && raw['packed_weight'].present?
              raw['packed_weight_grams'] = SpreeDelhivery::MeasurementConverter.to_grams!(raw.delete('packed_weight'), unit: w_unit)
            else
              raw.delete('packed_weight')
            end

            if raw.key?('empty_packaging_weight') && raw['empty_packaging_weight'].present?
              raw['tare_weight_grams'] = SpreeDelhivery::MeasurementConverter.to_grams!(raw.delete('empty_packaging_weight'), unit: w_unit)
            else
              raw.delete('empty_packaging_weight')
            end

            raw
          end

          def rule_params
            raw = params[:rule].is_a?(ActionController::Parameters) ? params[:rule] : params
            raw.permit(
              :name, :active, :priority, :shipping_specification_id,
              :match_product_type_id, :match_product_id, :match_sku_prefix,
              :match_sku_regex, :match_tag, :exclude_digital,
              match_option_values: {}
            )
          end

          def serialize_spec(s, rules_count: nil, overrides_count: nil)
            {
              id: s.id,
              code: s.code,
              name: s.name,
              active: s.active,
              version: s.version,
              packaging_type: s.packaging_type,
              package_type_id: s.package_type_id,
              package_type_name: s.package_type&.name,
              packed_length_cm: s.packed_length_cm&.to_s('F'),
              packed_breadth_cm: s.packed_breadth_cm&.to_s('F'),
              packed_height_cm: s.packed_height_cm&.to_s('F'),
              packed_weight_grams: s.packed_weight_grams&.to_s('F'),
              tare_weight_grams: s.tare_weight_grams&.to_s('F'),
              protective_length_cm: s.protective_length_cm&.to_s('F'),
              protective_breadth_cm: s.protective_breadth_cm&.to_s('F'),
              protective_height_cm: s.protective_height_cm&.to_s('F'),
              units_per_parcel: s.units_per_parcel,
              measurement_basis: s.measurement_basis,
              volumetric_weight_grams: s.volumetric_weight_grams.round(2).to_s('F'),
              chargeable_weight_grams: s.chargeable_weight_grams,
              revisions_count: s.revisions.size,
              rules_count: rules_count.nil? ? s.packaging_rules.count : rules_count,
              overrides_count: overrides_count.nil? ? s.variant_overrides.count : overrides_count,
              notes: s.notes,
              updated_at: s.updated_at&.iso8601
            }
          end

          def serialize_rule(r)
            {
              id: r.id,
              name: r.name,
              active: r.active,
              priority: r.priority,
              shipping_specification_id: r.shipping_specification_id,
              specification_code: r.shipping_specification&.code,
              specification_name: r.shipping_specification&.name,
              match_product_type_id: r.match_product_type_id,
              match_product_type_name: r.match_product_type&.name,
              match_product_id: r.match_product_id,
              match_product_name: r.match_product&.name,
              match_option_values: r.match_option_values,
              match_sku_prefix: r.match_sku_prefix,
              match_sku_regex: r.match_sku_regex,
              match_tag: r.match_tag,
              exclude_digital: r.exclude_digital,
              specificity_score: r.specificity_score
            }
          end

          def serialize_package_type(pt)
            {
              id: pt.id,
              name: pt.name,
              kind: pt.kind,
              length: pt.length&.to_s('F'),
              width: pt.width&.to_s('F'),
              height: pt.height&.to_s('F'),
              dimensions_unit: pt.dimensions_unit,
              weight: pt.weight&.to_s('F'),
              max_weight: pt.max_weight&.to_s('F'),
              weight_unit: pt.weight_unit,
              default: pt.default
            }
          end
        end
      end
    end
  end
end
