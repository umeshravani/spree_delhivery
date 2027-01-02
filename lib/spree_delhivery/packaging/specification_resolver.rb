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
        matched_product_ids = Set.new
        stats = {
          total_variants_scanned: 0,
          matched_products_count: 0,
          matched_variants_count: 0,
          matched_count: 0,
          newly_covered_count: 0,
          reassigned_count: 0,
          unaffected_count: 0,
          excluded_digital_count: 0,
          locked_override_skipped_count: 0,
          conflict_count: 0,
          missing_measurements_count: 0,
          sample_matches: []
        }

        each_store_variant do |variant, ctx|
          stats[:total_variants_scanned] += 1
          if ctx[:digital]
            stats[:excluded_digital_count] += 1
            next
          end

          unless candidate.matches_variant?(variant, context: ctx)
            stats[:unaffected_count] += 1
            next
          end

          matched_product_ids << variant.product_id
          stats[:matched_variants_count] += 1
          stats[:matched_count] += 1
          stats[:missing_measurements_count] += 1 unless positive_measurements?(variant)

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

        stats[:matched_products_count] = matched_product_ids.size
        stats
      end

      def grouped_coverage(filters = {})
        rules = load_active_rules
        overrides_map = load_overrides_map
        groups = {}
        totals = { total: 0, ready: 0, bare_only: 0, missing: 0, overridden: 0, conflict: 0, digital_excluded: 0, anomaly: 0 }

        primary_opt = filters[:group_by_option_type].presence
        secondary_opt = filters[:secondary_option_type].presence
        discovered_primary = primary_opt
        discovered_secondary = secondary_opt

        each_store_variant(
          product_type_id: filters[:product_type_id],
          product_id: filters[:product_id],
          search: filters[:search]
        ) do |variant, ctx|
          res = resolve(variant, rules: rules, overrides_by_variant_id: overrides_map, context: ctx)
          bucket = classify_bucket(variant, res)
          anomalies = detect_anomalies(variant)

          next unless matches_common_filters?(variant, ctx, res, bucket, anomalies, filters)

          totals[:total] += 1
          totals[bucket.to_sym] = (totals[bucket.to_sym] || 0) + 1
          totals[:conflict] += 1 if res.conflict
          totals[:anomaly] += 1 if anomalies.any?

          opt_label_a, opt_label_b, used_k1, used_k2 = resolve_dynamic_group_labels(ctx[:option_values], primary_opt, secondary_opt)
          discovered_primary ||= used_k1
          discovered_secondary ||= used_k2
          group_key = "#{opt_label_a}|||#{opt_label_b}"
          full_sig = ctx[:option_values].sort.map { |k, v| "#{k}=#{v}" }.join('|')

          groups[group_key] ||= {
            group_key: group_key,
            primary_option_name: used_k1 || 'Primary Option',
            secondary_option_name: used_k2 || 'Secondary Option',
            primary_label: opt_label_a,
            secondary_label: opt_label_b,
            variant_count: 0,
            ready_count: 0,
            bare_only_count: 0,
            missing_count: 0,
            overridden_count: 0,
            conflict_count: 0,
            anomaly_count: 0,
            mixed_group: false,
            distinct_signatures_count: 0,
            _signatures: Set.new,
            specification_codes: [],
            sample_variant_ids: [],
            sample_skus: []
          }

          g = groups[group_key]
          g[:variant_count] += 1
          g[:"#{bucket}_count"] = (g[:"#{bucket}_count"] || 0) + 1
          g[:conflict_count] += 1 if res.conflict
          g[:anomaly_count] += 1 if anomalies.any?
          g[:_signatures] << full_sig
          g[:distinct_signatures_count] = g[:_signatures].size
          g[:mixed_group] = g[:_signatures].size > 1
          g[:specification_codes] << res.specification.code if res.specification && !g[:specification_codes].include?(res.specification.code)
          g[:sample_variant_ids] << variant.id if g[:sample_variant_ids].size < 200
          g[:sample_skus] << variant.sku if variant.sku.present? && g[:sample_skus].size < 5
        end

        all_groups = groups.values.map { |g| g.except(:_signatures) }.sort_by { |g| [-g[:missing_count], -g[:bare_only_count], g[:primary_label], g[:secondary_label]] }
        page = (filters[:page].presence || 1).to_i.clamp(1, 10_000)
        per_page = (filters[:per_page].presence || 50).to_i.clamp(1, 200)
        total_count = all_groups.size
        paged_groups = all_groups.slice((page - 1) * per_page, per_page) || []

        {
          totals: totals,
          groups: paged_groups,
          meta: {
            page: page,
            per_page: per_page,
            total_count: total_count,
            total_pages: (total_count.to_f / per_page).ceil
          }
        }
      end

      def variants_coverage(filters = {})
        rules = load_active_rules
        overrides_map = load_overrides_map
        matched = []
        totals = { total: 0, ready: 0, bare_only: 0, missing: 0, overridden: 0, conflict: 0, anomaly: 0 }

        page = (filters[:page].presence || 1).to_i.clamp(1, 10_000)
        per_page = (filters[:per_page].presence || 50).to_i.clamp(1, 200)
        offset = (page - 1) * per_page

        each_store_variant(
          product_type_id: filters[:product_type_id],
          product_id: filters[:product_id],
          search: filters[:search]
        ) do |variant, ctx|
          res = resolve(variant, rules: rules, overrides_by_variant_id: overrides_map, context: ctx)
          bucket = classify_bucket(variant, res)
          anomalies = detect_anomalies(variant)

          next unless matches_common_filters?(variant, ctx, res, bucket, anomalies, filters)

          totals[:total] += 1
          totals[bucket.to_sym] = (totals[bucket.to_sym] || 0) + 1
          totals[:conflict] += 1 if res.conflict
          totals[:anomaly] += 1 if anomalies.any?

          idx = totals[:total] - 1
          next unless idx >= offset && matched.size < per_page

          ov = overrides_map[variant.id]
          matched << {
            id: variant.id,
            sku: variant.sku,
            product_id: variant.product_id,
            product_name: ctx[:product]&.name,
            product_type_name: ctx[:product]&.try(:product_type)&.name,
            options_text: ctx[:option_values].map { |k, v| "#{k}: #{v}" }.join(', '),
            weight: variant.weight&.to_f,
            weight_unit: variant.weight_unit.presence || 'g',
            depth: variant.depth&.to_f,
            width: variant.width&.to_f,
            height: variant.height&.to_f,
            dimensions_unit: variant.dimensions_unit.presence || 'cm',
            readiness_bucket: bucket,
            assignment_source: res.source,
            specification_id: res.specification&.id,
            specification_code: res.specification&.code,
            specification_version: res.specification&.version,
            rule_id: res.rule&.id,
            rule_name: res.rule&.name,
            locked: ov&.locked? || false,
            conflict: res.conflict || false,
            anomalies: anomalies
          }
        end

        {
          totals: totals,
          variants: matched,
          meta: {
            page: page,
            per_page: per_page,
            total_count: totals[:total],
            total_pages: (totals[:total].to_f / per_page).ceil
          }
        }
      end

      private

      def matches_common_filters?(variant, ctx, res, bucket, anomalies, filters)
        return false if filters[:specification_id].present? && res.specification&.id != filters[:specification_id].to_i
        return false if filters[:status].present? && bucket != filters[:status].to_s
        return false if filters[:readiness_status].present? && bucket != filters[:readiness_status].to_s
        return false if filters[:assignment_source].present? && res.source.to_s != filters[:assignment_source].to_s
        return false if ActiveModel::Type::Boolean.new.cast(filters[:conflict_only]) && !res.conflict
        return false if ActiveModel::Type::Boolean.new.cast(filters[:locked_only]) && !res.override&.locked?
        return false if ActiveModel::Type::Boolean.new.cast(filters[:anomaly_only]) && anomalies.empty?

        if filters[:measurement_status].present?
          has_pos = positive_measurements?(variant)
          return false if filters[:measurement_status] == 'measured' && !has_pos
          return false if filters[:measurement_status] == 'missing' && has_pos
        end

        if filters[:option_type].present? && filters[:option_value].present?
          actual = ctx[:option_values][filters[:option_type].to_s.downcase]
          return false unless actual.to_s.casecmp(filters[:option_value].to_s).zero?
        end

        true
      end

      def positive_measurements?(variant)
        variant.weight.to_d.positive? &&
          variant.depth.to_d.positive? &&
          variant.width.to_d.positive? &&
          variant.height.to_d.positive? &&
          variant.weight_unit.present? &&
          variant.dimensions_unit.present?
      end

      def detect_anomalies(variant)
        anomalies = []
        w = variant.weight.to_d
        d = variant.depth.to_d
        wi = variant.width.to_d
        h = variant.height.to_d

        if (w.positive? || d.positive? || wi.positive? || h.positive?) && !(w.positive? && d.positive? && wi.positive? && h.positive?)
          anomalies << 'partial_measurements'
        end

        if (w.positive? && variant.weight_unit.blank?) || ((d.positive? || wi.positive? || h.positive?) && variant.dimensions_unit.blank?)
          anomalies << 'missing_units'
        end

        if variant.dimensions_unit.to_s.downcase == 'mm' && h.positive? && h < BigDecimal('5') && (wi >= BigDecimal('300') || d >= BigDecimal('300'))
          anomalies << 'extreme_thin_height_mm'
        end

        anomalies
      end

      def resolve_dynamic_group_labels(opt_map, primary_opt, secondary_opt)
        return ['All Variants', '—', nil, nil] if opt_map.blank?

        keys = opt_map.keys.sort
        k1 = primary_opt.present? ? primary_opt.downcase : keys[0]
        k2 = secondary_opt.present? ? secondary_opt.downcase : keys[1]

        val1 = k1 && opt_map[k1].present? ? opt_map[k1] : 'Uncategorized'
        val2 = k2 && k2 != k1 && opt_map[k2].present? ? opt_map[k2] : '—'
        [val1, val2, k1, (k2 != k1 ? k2 : nil)]
      end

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

      def each_store_variant(product_type_id: nil, product_id: nil, search: nil)
        scope = Spree::Variant.joins(:product)
                              .where(spree_products: { store_id: @store.id, deleted_at: nil })
                              .where(deleted_at: nil)
        scope = scope.where(spree_products: { product_type_id: product_type_id }) if product_type_id.present?
        scope = scope.where(product_id: product_id) if product_id.present?
        if search.present?
          q = "%#{ActiveRecord::Base.sanitize_sql_like(search.to_s.strip)}%"
          scope = scope.where('spree_variants.sku ILIKE ? OR spree_products.name ILIKE ?', q, q)
        end

        multi_variant_product_ids = Spree::Variant.joins(:product)
                                                  .where(spree_products: { store_id: @store.id, deleted_at: nil })
                                                  .where(is_master: false, deleted_at: nil)
                                                  .distinct
                                                  .pluck(:product_id)
                                                  .to_set

        scope.includes(product: :product_type).find_in_batches(batch_size: 1000) do |batch|
          batch_ids = batch.map(&:id)
          opt_rows = if defined?(Spree::OptionValueVariant)
                       Spree::OptionValueVariant
                         .joins(option_value: :option_type)
                         .where(variant_id: batch_ids)
                         .pluck('spree_option_value_variants.variant_id', 'spree_option_types.name', 'spree_option_types.label', 'spree_option_values.name', 'spree_option_values.label')
                     else
                       []
                     end
          opts_by_vid = Hash.new { |h, k| h[k] = {} }
          opt_rows.each do |vid, ot_name, ot_label, ov_name, ov_label|
            key = (ot_label.presence || ot_name).to_s.downcase
            val = (ov_label.presence || ov_name).to_s
            opts_by_vid[vid][key] = val if key.present? && val.present?
          end

          batch.each do |variant|
            next if variant.is_master? && multi_variant_product_ids.include?(variant.product_id)

            ctx = {
              product: variant.product,
              option_values: opts_by_vid[variant.id],
              digital: (variant.respond_to?(:digital?) && variant.digital?) || (variant.product.respond_to?(:digital?) && variant.product.digital?)
            }
            yield variant, ctx
          end
        end
      end

      def variant_digital?(variant, context)
        return context[:digital] if context && context.key?(:digital)
        return true if variant.respond_to?(:digital?) && variant.digital?

        product = context&.dig(:product) || variant.try(:product)
        return true if product.respond_to?(:digital?) && product.digital?

        false
      end

      def classify_bucket(variant, res)
        return 'digital_excluded' if res.status == 'digital_excluded'
        return 'overridden' if res.status == 'override'
        return 'ready' if res.status == 'rule'

        vmeta = variant.metadata.is_a?(Hash) ? variant.metadata : {}
        return 'ready' if vmeta['delhivery_packaging_profile'].is_a?(Hash) || vmeta['delhivery_parcel_override'].is_a?(Hash)

        positive_measurements?(variant) ? 'bare_only' : 'missing'
      end
    end
  end
end
