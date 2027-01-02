# frozen_string_literal: true

require 'csv'
require 'json'

module SpreeDelhivery
  module Packaging
    class PortablePackagingService
      SCHEMA_VERSION = '1.0'
      CONFLICT_POLICIES = %w[overwrite skip fail].freeze

      def initialize(store:)
        @store = store
      end

      def blank_template_json
        {
          schema_version: SCHEMA_VERSION,
          specifications: [
            {
              code: 'SPEC-CODE-1',
              name: 'Standard Parcel Box',
              active: true,
              packaging_type: 'box',
              package_type_name: '',
              packed_length_cm: '',
              packed_breadth_cm: '',
              packed_height_cm: '',
              packed_weight_grams: '',
              tare_weight_grams: '0',
              units_per_parcel: 1,
              measurement_basis: 'packed_parcel',
              notes: ''
            }
          ],
          rules: [],
          overrides: []
        }
      end

      def blank_template_csv
        CSV.generate(headers: true) do |csv|
          csv << %w[
            code name active packaging_type package_type_name
            packed_length_cm packed_breadth_cm packed_height_cm packed_weight_grams
            tare_weight_grams units_per_parcel measurement_basis notes
          ]
        end
      end

      def export_json
        specs = SpreeDelhivery::ShippingSpecification.for_store(@store).includes(:package_type).order(:code)
        rules = SpreeDelhivery::PackagingRule.for_store(@store).includes(:shipping_specification, :match_product_type, :match_product).ordered
        overrides = SpreeDelhivery::VariantPackagingOverride.for_store(@store).includes(:variant, :shipping_specification).order(:id)

        {
          schema_version: SCHEMA_VERSION,
          exported_at: Time.now.utc.iso8601,
          store_code: @store.try(:code),
          specifications: specs.map do |s|
            {
              code: s.code,
              name: s.name,
              active: s.active,
              version: s.version,
              packaging_type: s.packaging_type,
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
              notes: s.notes
            }
          end,
          rules: rules.map do |r|
            {
              name: r.name,
              active: r.active,
              priority: r.priority,
              specification_code: r.shipping_specification.code,
              match_product_type_name: r.match_product_type&.name,
              match_product_slug: r.match_product&.slug,
              match_option_values: r.match_option_values,
              match_sku_prefix: r.match_sku_prefix,
              match_sku_regex: r.match_sku_regex,
              match_tag: r.match_tag,
              exclude_digital: r.exclude_digital
            }
          end,
          overrides: overrides.filter_map do |ov|
            sku = ov.variant&.sku.presence
            next unless sku

            {
              variant_sku: sku,
              resolution_mode: ov.resolution_mode,
              specification_code: ov.shipping_specification&.code,
              custom_packed_length_cm: ov.custom_packed_length_cm&.to_s('F'),
              custom_packed_breadth_cm: ov.custom_packed_breadth_cm&.to_s('F'),
              custom_packed_height_cm: ov.custom_packed_height_cm&.to_s('F'),
              custom_packed_weight_grams: ov.custom_packed_weight_grams&.to_s('F'),
              custom_packaging_type: ov.custom_packaging_type,
              locked: ov.locked,
              reason: ov.reason
            }.compact
          end
        }
      end

      def export_csv
        specs = SpreeDelhivery::ShippingSpecification.for_store(@store).includes(:package_type).order(:code)
        CSV.generate(headers: true) do |csv|
          csv << %w[
            code name active packaging_type package_type_name
            packed_length_cm packed_breadth_cm packed_height_cm packed_weight_grams
            tare_weight_grams units_per_parcel measurement_basis notes
          ]
          specs.each do |s|
            csv << [
              s.code, s.name, s.active, s.packaging_type, s.package_type&.name,
              s.packed_length_cm&.to_s('F'), s.packed_breadth_cm&.to_s('F'),
              s.packed_height_cm&.to_s('F'), s.packed_weight_grams&.to_s('F'),
              s.tare_weight_grams&.to_s('F'), s.units_per_parcel, s.measurement_basis, s.notes
            ]
          end
        end
      end

      def import_json(payload:, dry_run: true, conflict_policy: 'overwrite')
        policy = conflict_policy.to_s.presence || 'overwrite'
        raise ArgumentError, "Invalid conflict_policy '#{policy}'" unless CONFLICT_POLICIES.include?(policy)

        data = payload.is_a?(String) ? JSON.parse(payload) : payload.deep_stringify_keys
        raise ArgumentError, 'Unsupported schema_version' unless data['schema_version'].to_s == SCHEMA_VERSION

        summary = {
          dry_run: dry_run,
          schema_version: SCHEMA_VERSION,
          conflict_policy: policy,
          specifications_created: 0,
          specifications_updated: 0,
          specifications_skipped: 0,
          rules_created: 0,
          rules_updated: 0,
          rules_skipped: 0,
          overrides_created: 0,
          overrides_updated: 0,
          overrides_skipped: 0,
          errors: []
        }

        pkg_types_by_name = Spree::PackageType.where(store_id: [nil, @store.id]).index_by { |pt| pt.name.to_s.downcase }
        prod_types_by_name = Spree::ProductType.where(store_id: [nil, @store.id]).index_by { |pt| pt.name.to_s.downcase }

        ActiveRecord::Base.transaction do
          spec_map = {}
          seen_codes = Set.new

          Array(data['specifications']).each_with_index do |raw, idx|
            code = raw['code'].to_s.strip
            if code.blank?
              summary[:errors] << { entity: 'specification', index: idx + 1, field: 'code', message: 'is required' }
              next
            end
            if seen_codes.include?(code)
              summary[:errors] << { entity: 'specification', index: idx + 1, field: 'code', message: "duplicate code '#{code}' in payload" }
              next
            end
            seen_codes << code

            spec = SpreeDelhivery::ShippingSpecification.for_store(@store).find_or_initialize_by(code: code)
            is_new = spec.new_record?

            unless is_new
              if policy == 'skip'
                summary[:specifications_skipped] += 1
                spec_map[code] = spec
                next
              elsif policy == 'fail'
                summary[:errors] << { entity: 'specification', index: idx + 1, field: 'code', message: "'#{code}' already exists (conflict_policy=fail)" }
                next
              end
            end

            pkg_type = raw['package_type_name'].present? ? pkg_types_by_name[raw['package_type_name'].to_s.downcase] : nil
            if raw['package_type_name'].present? && pkg_type.nil?
              summary[:errors] << { entity: 'specification', index: idx + 1, field: 'package_type_name', message: "unknown PackageType '#{raw['package_type_name']}'" }
              next
            end

            spec.assign_attributes(
              name: raw['name'].presence || code,
              active: raw.key?('active') ? !!raw['active'] : true,
              packaging_type: raw['packaging_type'].presence || 'box',
              package_type_id: pkg_type&.id,
              packed_length_cm: raw['packed_length_cm'],
              packed_breadth_cm: raw['packed_breadth_cm'],
              packed_height_cm: raw['packed_height_cm'],
              packed_weight_grams: raw['packed_weight_grams'],
              tare_weight_grams: raw['tare_weight_grams'] || 0,
              protective_length_cm: raw['protective_length_cm'] || 0,
              protective_breadth_cm: raw['protective_breadth_cm'] || 0,
              protective_height_cm: raw['protective_height_cm'] || 0,
              units_per_parcel: (raw['units_per_parcel'] || 1).to_i,
              measurement_basis: raw['measurement_basis'].presence || 'packed_parcel',
              notes: raw['notes']
            )

            if spec.valid?
              spec.save! unless dry_run
              spec_map[code] = spec
              is_new ? (summary[:specifications_created] += 1) : (summary[:specifications_updated] += 1)
            else
              summary[:errors] << { entity: 'specification', index: idx + 1, field: code, message: spec.errors.full_messages.join(', ') }
            end
          end

          seen_rules = Set.new
          Array(data['rules']).each_with_index do |raw, idx|
            name = raw['name'].to_s.strip
            if name.blank?
              summary[:errors] << { entity: 'rule', index: idx + 1, field: 'name', message: 'is required' }
              next
            end
            if seen_rules.include?(name)
              summary[:errors] << { entity: 'rule', index: idx + 1, field: 'name', message: "duplicate rule '#{name}' in payload" }
              next
            end
            seen_rules << name

            spec_code = raw['specification_code'].to_s.strip
            spec = spec_map[spec_code] || SpreeDelhivery::ShippingSpecification.for_store(@store).find_by(code: spec_code)
            if spec.nil?
              summary[:errors] << { entity: 'rule', index: idx + 1, field: 'specification_code', message: "unknown specification_code '#{spec_code}'" }
              next
            end

            rule = SpreeDelhivery::PackagingRule.for_store(@store).find_or_initialize_by(name: name)
            is_new = rule.new_record?

            unless is_new
              if policy == 'skip'
                summary[:rules_skipped] += 1
                next
              elsif policy == 'fail'
                summary[:errors] << { entity: 'rule', index: idx + 1, field: 'name', message: "'#{name}' already exists (conflict_policy=fail)" }
                next
              end
            end

            prod_type = raw['match_product_type_name'].present? ? prod_types_by_name[raw['match_product_type_name'].to_s.downcase] : nil
            prod = raw['match_product_slug'].present? ? Spree::Product.find_by(store_id: @store.id, slug: raw['match_product_slug']) : nil

            rule.assign_attributes(
              active: raw.key?('active') ? !!raw['active'] : true,
              priority: (raw['priority'] || 100).to_i,
              shipping_specification: spec,
              match_product_type_id: prod_type&.id,
              match_product_id: prod&.id,
              match_option_values: raw['match_option_values'] || {},
              match_sku_prefix: raw['match_sku_prefix'],
              match_sku_regex: raw['match_sku_regex'],
              match_tag: raw['match_tag'],
              exclude_digital: raw.key?('exclude_digital') ? !!raw['exclude_digital'] : true
            )

            if rule.valid?
              rule.save! unless dry_run
              is_new ? (summary[:rules_created] += 1) : (summary[:rules_updated] += 1)
            else
              summary[:errors] << { entity: 'rule', index: idx + 1, field: name, message: rule.errors.full_messages.join(', ') }
            end
          end

          Array(data['overrides']).each_with_index do |raw, idx|
            sku = raw['variant_sku'].to_s.strip
            variant = Spree::Variant.joins(:product).find_by(spree_products: { store_id: @store.id, deleted_at: nil }, deleted_at: nil, sku: sku)
            if variant.nil?
              summary[:errors] << { entity: 'override', index: idx + 1, field: 'variant_sku', message: "SKU '#{sku}' not found in current store" }
              next
            end

            ov = SpreeDelhivery::VariantPackagingOverride.find_or_initialize_by(store_id: @store.id, variant_id: variant.id)
            is_new = ov.new_record?
            if !is_new && policy == 'skip'
              summary[:overrides_skipped] += 1
              next
            elsif !is_new && policy == 'fail'
              summary[:errors] << { entity: 'override', index: idx + 1, field: 'variant_sku', message: "override for '#{sku}' already exists" }
              next
            end

            spec_code = raw['specification_code'].to_s.strip
            spec = spec_code.present? ? (spec_map[spec_code] || SpreeDelhivery::ShippingSpecification.for_store(@store).find_by(code: spec_code)) : nil

            ov.assign_attributes(
              resolution_mode: raw['resolution_mode'].presence || 'specification',
              shipping_specification: spec,
              custom_packed_length_cm: raw['custom_packed_length_cm'],
              custom_packed_breadth_cm: raw['custom_packed_breadth_cm'],
              custom_packed_height_cm: raw['custom_packed_height_cm'],
              custom_packed_weight_grams: raw['custom_packed_weight_grams'],
              custom_packaging_type: raw['custom_packaging_type'],
              locked: raw.key?('locked') ? !!raw['locked'] : false,
              reason: raw['reason']
            )

            if ov.valid?
              ov.save! unless dry_run
              is_new ? (summary[:overrides_created] += 1) : (summary[:overrides_updated] += 1)
            else
              summary[:errors] << { entity: 'override', index: idx + 1, field: sku, message: ov.errors.full_messages.join(', ') }
            end
          end

          raise ActiveRecord::Rollback if dry_run || summary[:errors].any?
        end

        summary
      end

      def import_csv(csv_text:, dry_run: true, conflict_policy: 'overwrite')
        rows = CSV.parse(csv_text.to_s, headers: true)
        specs = rows.map do |row|
          {
            'code' => row['code'],
            'name' => row['name'],
            'active' => row['active'].nil? ? true : ActiveModel::Type::Boolean.new.cast(row['active']),
            'packaging_type' => row['packaging_type'],
            'package_type_name' => row['package_type_name'],
            'packed_length_cm' => row['packed_length_cm'],
            'packed_breadth_cm' => row['packed_breadth_cm'],
            'packed_height_cm' => row['packed_height_cm'],
            'packed_weight_grams' => row['packed_weight_grams'],
            'tare_weight_grams' => row['tare_weight_grams'],
            'units_per_parcel' => row['units_per_parcel'],
            'measurement_basis' => row['measurement_basis'],
            'notes' => row['notes']
          }
        end
        import_json(payload: { 'schema_version' => SCHEMA_VERSION, 'specifications' => specs, 'rules' => [], 'overrides' => [] }, dry_run: dry_run, conflict_policy: conflict_policy)
      end
    end
  end
end
