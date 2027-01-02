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

          def specifications
            specs = SpreeDelhivery::ShippingSpecification
                    .for_store(current_store)
                    .includes(:package_type, :revisions)
                    .order(:code)

            rules = SpreeDelhivery::PackagingRule
                    .for_store(current_store)
                    .includes(:shipping_specification, :match_product_type, :match_product)
                    .ordered

            package_types = Spree::PackageType.where(store_id: [nil, current_store.id]).order(:name)
            product_types = Spree::ProductType.where(store_id: [nil, current_store.id]).order(:name)

            render json: {
              specifications: specs.map { |s| serialize_spec(s) },
              rules: rules.map { |r| serialize_rule(r) },
              package_types: package_types.map { |pt| serialize_package_type(pt) },
              product_types: product_types.map { |pt| { id: pt.id, name: pt.name } }
            }
          end

          def create_specification
            spec = SpreeDelhivery::ShippingSpecification.new(specification_params.merge(store_id: current_store.id))
            if spec.save
              render json: { specification: serialize_spec(spec) }, status: :created
            else
              render json: { error: spec.errors.full_messages.join(', '), errors: spec.errors.full_messages }, status: :unprocessable_entity
            end
          end

          def update_specification
            spec = SpreeDelhivery::ShippingSpecification.for_store(current_store).find(params[:id])
            if spec.update(specification_params)
              render json: { specification: serialize_spec(spec.reload) }
            else
              render json: { error: spec.errors.full_messages.join(', '), errors: spec.errors.full_messages }, status: :unprocessable_entity
            end
          end

          def destroy_specification
            spec = SpreeDelhivery::ShippingSpecification.for_store(current_store).find(params[:id])
            if spec.destroy
              render json: { deleted: true }
            else
              render json: { error: spec.errors.full_messages.join(', ') }, status: :unprocessable_entity
            end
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
            data = resolver.grouped_coverage(
              product_type_id: params[:product_type_id].presence,
              construction: params[:construction].presence,
              size: params[:size].presence,
              status: params[:status].presence,
              search: params[:search].presence
            )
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

          def import_portable
            dry_run_val, valid_bool = parse_dry_run_param
            unless valid_bool
              return render json: { error: 'Invalid dry_run parameter. Use true or false.' }, status: :unprocessable_entity
            end

            svc = SpreeDelhivery::Packaging::PortablePackagingService.new(store: current_store)
            result = if params[:csv].present?
                       svc.import_csv(csv_text: params[:csv].to_s, dry_run: dry_run_val)
                     else
                       payload = params[:payload].is_a?(ActionController::Parameters) ? params[:payload].to_unsafe_h : params[:payload]
                       svc.import_json(payload: payload, dry_run: dry_run_val)
                     end

            status_code = result[:errors].any? ? :unprocessable_entity : :ok
            render json: result, status: status_code
          rescue JSON::ParserError, ArgumentError, CSV::MalformedCSVError => e
            render json: { error: e.message }, status: :unprocessable_entity
          end

          private

          def read_actions
            base = Spree::Api::V3::ScopedAuthorization::READ_ACTIONS +
                   %w[specifications impact_preview coverage_grouped export_portable]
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

          def specification_params
            params.require(:specification).permit(
              :code, :name, :active, :packaging_type, :package_type_id,
              :packed_length_cm, :packed_breadth_cm, :packed_height_cm, :packed_weight_grams,
              :tare_weight_grams, :protective_length_cm, :protective_breadth_cm, :protective_height_cm,
              :units_per_parcel, :measurement_basis, :notes
            )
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

          def serialize_spec(s)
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
