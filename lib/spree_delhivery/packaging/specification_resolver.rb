# frozen_string_literal: true

module SpreeDelhivery
  module Packaging
    class SpecificationResolver
      Resolution = Struct.new(
        :status, :source, :specification, :rule, :override,
        :packed_length_cm, :packed_breadth_cm, :packed_height_cm,
        :packed_weight_grams, :tare_weight_grams, :packaging_type,
        :units_per_parcel, :conflict, :conflicting_rule_ids,
        keyword_init: true
      ) do
        def resolved?
          %w[override rule legacy_profile bare_measurements].include?(status)
        end
      end

      def self.resolve(variant, store: nil, rules: nil, overrides_by_variant_id: nil, context: nil)
        new(store: store || variant.try(:product)&.try(:store)).resolve(
          variant,
          rules: rules,
          overrides_by_variant_id: overrides_by_variant_id,
          context: context
        )
      end

      def self.sync_variant_metadata!(variant)
        return unless defined?(SpreeDelhivery::ShippingSpecification) &&
                      ActiveRecord::Base.connection.table_exists?('spree_delhivery_shipping_specifications')

        store = variant.try(:product)&.try(:store)
        return unless store

        res = resolve(variant, store: store)
        return unless res.specification

        meta = variant.metadata.is_a?(Hash) ? variant.metadata.dup : {}
        new_val = {
          'specification_id' => res.specification.id,
          'specification_code' => res.specification.code,
          'specification_version' => res.specification.version,
          'rule_id' => res.rule&.id,
          'resolved_at' => Time.now.utc.iso8601
        }.compact
        return if meta['delhivery_resolved_specification'] == new_val

        meta['delhivery_resolved_specification'] = new_val
        variant.update_column(:metadata, meta) if variant.persisted?
      rescue StandardError
        nil
      end

      def initialize(store:)
        @store = store
      end

      def resolve(variant, rules: nil, overrides_by_variant_id: nil, context: nil)
        return Resolution.new(status: 'missing', source: 'none') if variant.nil?

        override = lookup_override(variant, overrides_by_variant_id)
        if override && override.resolution_mode == 'custom_packed'
          return Resolution.new(
            status: 'override',
            source: 'variant_override_custom',
            override: override,
            packed_length_cm: override.custom_packed_length_cm.to_d,
            packed_breadth_cm: override.custom_packed_breadth_cm.to_d,
            packed_height_cm: override.custom_packed_height_cm.to_d,
            packed_weight_grams: override.custom_packed_weight_grams.to_d,
            tare_weight_grams: BigDecimal('0'),
            packaging_type: override.custom_packaging_type.presence || 'box',
            units_per_parcel: 1,
            conflict: false,
            conflicting_rule_ids: []
          )
        elsif override && override.resolution_mode == 'specification' && override.shipping_specification&.active?
          return build_from_spec(override.shipping_specification, status: 'override', source: 'variant_override_spec', override: override)
        end

        if variant_digital?(variant, context)
          return Resolution.new(status: 'digital_excluded', source: 'digital', conflict: false, conflicting_rule_ids: [])
        end

        active_rules = rules || load_active_rules
        matched = active_rules.select { |r| r.matches_variant?(variant, context: context) }

        if matched.any?
          sorted = matched.sort_by { |r| [r.priority.to_i, -r.specificity_score, r.id.to_i] }
          winner = sorted.first
          top_key = [winner.priority.to_i, -winner.specificity_score]
          same_tier = sorted.select { |r| [r.priority.to_i, -r.specificity_score] == top_key }
          distinct_specs = same_tier.map(&:shipping_specification_id).uniq
          conflict = distinct_specs.size > 1
          conflict_ids = conflict ? same_tier.map(&:id) : []

          return build_from_spec(
            winner.shipping_specification,
            status: 'rule',
            source: 'packaging_rule',
            rule: winner,
            conflict: conflict,
            conflicting_rule_ids: conflict_ids
          )
        end

        Resolution.new(status: 'missing', source: 'none', conflict: false, conflicting_rule_ids: [])
      end

      def preview_impact(rule_attrs:, candidate_rule_id: nil, limit: 25)
        candidate = build_candidate_rule(rule_attrs, candidate_rule_id)
        existing_rules = load_active_rules.reject { |r| candidate_rule_id && r.id == candidate_rule_id.to_i }
        combined_rules = (existing_rules + [candidate]).select(&:active?)

        overrides_map = load_overrides_map
        stats = {
          total_variants_scanned: 0,
          matched_count: 0,
          newly_covered_count: 0,
          reassigned_count: 0,
          locked_override_skipped_count: 0,
          conflict_count: 0,
          sample_matches: []
        }

        each_store_variant do |variant, ctx|
          stats[:total_variants_scanned] += 1
          next unless candidate.matches_variant?(variant, context: ctx)

          stats[:matched_count] += 1
          override = overrides_map[variant.id]
          if override&.locked?
            stats[:locked_override_skipped_count] += 1
            next
          end

          before_res = resolve(variant, rules: existing_rules, overrides_by_variant_id: overrides_map, context: ctx)
          after_res = resolve(variant, rules: combined_rules, overrides_by_variant_id: overrides_map, context: ctx)

          stats[:conflict_count] += 1 if after_res.conflict
          if !before_res.resolved? && after_res.resolved?
            stats[:newly_covered_count] += 1
          elsif before_res.specification&.id != after_res.specification&.id
            stats[:reassigned_count] += 1
          end

          if stats[:sample_matches].size < limit
            stats[:sample_matches] << {
              variant_id: variant.id,
              sku: variant.sku,
              product_name: ctx[:product]&.name,
              previous_spec_code: before_res.specification&.code,
              new_spec_code: after_res.specification&.code,
              conflict: after_res.conflict
            }
          end
        end

        stats
      end

      def grouped_coverage(filters = {})
        rules = load_active_rules
        overrides_map = load_overrides_map
        groups = {}
        totals = { total: 0, ready: 0, bare_only: 0, missing: 0, overridden: 0, conflict: 0, digital_excluded: 0 }

        each_store_variant(product_type_id: filters[:product_type_id], search: filters[:search]) do |variant, ctx|
          res = resolve(variant, rules: rules, overrides_by_variant_id: overrides_map, context: ctx)
          construction = extract_option(ctx[:option_values], %w[material construction finish frame]) || 'Standard'
          size_label = extract_option(ctx[:option_values], %w[size dimensions]) || 'Default'

          next if filters[:construction].present? && !construction.casecmp(filters[:construction].to_s).zero?
          next if filters[:size].present? && !size_label.casecmp(filters[:size].to_s).zero?

          bucket = classify_bucket(variant, res)
          next if filters[:status].present? && bucket != filters[:status].to_s

          totals[:total] += 1
          totals[bucket.to_sym] = (totals[bucket.to_sym] || 0) + 1
          totals[:conflict] += 1 if res.conflict

          group_key = "#{construction}|||#{size_label}"
          groups[group_key] ||= {
            group_key: group_key,
            construction: construction,
            size: size_label,
            variant_count: 0,
            ready_count: 0,
            bare_only_count: 0,
            missing_count: 0,
            overridden_count: 0,
            conflict_count: 0,
            specification_codes: [],
            sample_variant_ids: [],
            sample_skus: []
          }

          g = groups[group_key]
          g[:variant_count] += 1
          g[:"#{bucket}_count"] = (g[:"#{bucket}_count"] || 0) + 1
          g[:conflict_count] += 1 if res.conflict
          g[:specification_codes] << res.specification.code if res.specification && !g[:specification_codes].include?(res.specification.code)
          g[:sample_variant_ids] << variant.id if g[:sample_variant_ids].size < 50
          g[:sample_skus] << variant.sku if variant.sku.present? && g[:sample_skus].size < 5
        end

        {
          totals: totals,
          groups: groups.values.sort_by { |g| [-g[:missing_count], -g[:bare_only_count], g[:construction], g[:size]] }
        }
      end

      private

      def build_from_spec(spec, status:, source:, rule: nil, override: nil, conflict: false, conflicting_rule_ids: [])
        dims = spec.effective_dimensions_cm || {}
        Resolution.new(
          status: status,
          source: source,
          specification: spec,
          rule: rule,
          override: override,
          packed_length_cm: dims[:length_cm],
          packed_breadth_cm: dims[:breadth_cm],
          packed_height_cm: dims[:height_cm],
          packed_weight_grams: spec.packed_weight_grams&.to_d,
          tare_weight_grams: spec.effective_tare_weight_grams,
          packaging_type: spec.packaging_type,
          units_per_parcel: spec.units_per_parcel,
          conflict: conflict,
          conflicting_rule_ids: conflicting_rule_ids
        )
      end

      def load_active_rules
        return [] unless @store && ActiveRecord::Base.connection.table_exists?('spree_delhivery_packaging_rules')

        SpreeDelhivery::PackagingRule
          .for_store(@store)
          .active
          .includes(shipping_specification: :package_type)
          .ordered
          .select { |r| r.shipping_specification&.active? }
      end

      def load_overrides_map
        return {} unless @store && ActiveRecord::Base.connection.table_exists?('spree_delhivery_variant_packaging_overrides')

        SpreeDelhivery::VariantPackagingOverride
          .for_store(@store)
          .includes(shipping_specification: :package_type)
          .index_by(&:variant_id)
      end

      def lookup_override(variant, overrides_by_variant_id)
        if overrides_by_variant_id
          overrides_by_variant_id[variant.id]
        elsif @store && variant.id && ActiveRecord::Base.connection.table_exists?('spree_delhivery_variant_packaging_overrides')
          SpreeDelhivery::VariantPackagingOverride.find_by(store_id: @store.id, variant_id: variant.id)
        end
      end

      def build_candidate_rule(attrs, candidate_rule_id)
        rule = if candidate_rule_id.present?
                 SpreeDelhivery::PackagingRule.for_store(@store).find(candidate_rule_id)
               else
                 SpreeDelhivery::PackagingRule.new(store_id: @store.id)
               end
        rule.assign_attributes(attrs.slice(
          :name, :active, :priority, :shipping_specification_id,
          :match_product_type_id, :match_product_id, :match_option_values,
          :match_sku_prefix, :match_sku_regex, :match_tag, :exclude_digital
        ))
        rule
      end

      def each_store_variant(product_type_id: nil, search: nil)
        scope = Spree::Variant.joins(:product)
                              .where(spree_products: { store_id: @store.id, deleted_at: nil })
                              .where(deleted_at: nil)
        scope = scope.where(spree_products: { product_type_id: product_type_id }) if product_type_id.present?
        if search.present?
          q = "%#{ActiveRecord::Base.sanitize_sql_like(search.to_s.strip)}%"
          scope = scope.where('spree_variants.sku ILIKE ? OR spree_products.name ILIKE ?', q, q)
        end

        # Exclude master only when product has non-master variants
        multi_variant_product_ids = Spree::Variant.joins(:product)
                                                  .where(spree_products: { store_id: @store.id })
                                                  .where(is_master: false, deleted_at: nil)
                                                  .distinct
                                                  .pluck(:product_id)
                                                  .to_set

        scope.includes(:product, option_values: :option_type).find_each(batch_size: 500) do |variant|
          next if variant.is_master? && multi_variant_product_ids.include?(variant.product_id)

          opt_map = {}
          variant.option_values.each do |ov|
            name = ov.option_type&.presentation.presence || ov.option_type&.name.presence
            val = ov.presentation.presence || ov.name.presence
            opt_map[name.to_s.downcase] = val.to_s if name.present? && val.present?
          end

          ctx = {
            product: variant.product,
            option_values: opt_map,
            digital: (variant.respond_to?(:digital?) && variant.digital?) || (variant.product.respond_to?(:digital?) && variant.product.digital?)
          }
          yield variant, ctx
        end
      end

      def variant_digital?(variant, context)
        return context[:digital] if context && context.key?(:digital)
        return true if variant.respond_to?(:digital?) && variant.digital?

        product = context&.dig(:product) || variant.try(:product)
        return true if product.respond_to?(:digital?) && product.digital?

        false
      end

      def extract_option(opt_map, candidates)
        return nil unless opt_map.is_a?(Hash)

        candidates.each do |cand|
          return opt_map[cand] if opt_map[cand].present?

          key = opt_map.keys.find { |k| k.include?(cand) }
          return opt_map[key] if key && opt_map[key].present?
        end
        nil
      end

      def classify_bucket(variant, res)
        return 'digital_excluded' if res.status == 'digital_excluded'
        return 'overridden' if res.status == 'override'
        return 'ready' if res.status == 'rule'

        vmeta = variant.metadata.is_a?(Hash) ? variant.metadata : {}
        return 'ready' if vmeta['delhivery_packaging_profile'].is_a?(Hash) || vmeta['delhivery_parcel_override'].is_a?(Hash)

        has_bare = variant.weight.to_d.positive? && variant.depth.to_d.positive? &&
                   variant.width.to_d.positive? && variant.height.to_d.positive?
        has_bare ? 'bare_only' : 'missing'
      end
    end
  end
end
