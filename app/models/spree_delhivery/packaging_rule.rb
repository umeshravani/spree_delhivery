# frozen_string_literal: true

module SpreeDelhivery
  class PackagingRule < ActiveRecord::Base
    self.table_name = 'spree_delhivery_packaging_rules'

    belongs_to :store, class_name: 'Spree::Store'
    belongs_to :shipping_specification,
               class_name: 'SpreeDelhivery::ShippingSpecification',
               foreign_key: :shipping_specification_id
    belongs_to :match_product_type, class_name: 'Spree::ProductType', optional: true
    belongs_to :match_product, class_name: 'Spree::Product', optional: true

    validates :name, presence: true
    validates :priority, numericality: { only_integer: true }
    validate :validate_at_least_one_matcher
    validate :validate_regex_syntax
    validate :validate_store_isolation

    scope :for_store, ->(store) { where(store_id: store.is_a?(Spree::Store) ? store.id : store) }
    scope :active, -> { where(active: true) }
    scope :ordered, -> { order(priority: :asc, id: :asc) }

    def specificity_score
      score = 0
      score += 100 if match_product_id.present?
      score += 40 if match_product_type_id.present?
      score += (match_option_values.is_a?(Hash) ? match_option_values.compact_blank.size * 20 : 0)
      score += 15 if match_sku_regex.present?
      score += 10 if match_sku_prefix.present?
      score += 5 if match_tag.present?
      score
    end

    def matches_variant?(variant, context: nil)
      return false unless active?
      return false if exclude_digital? && variant_digital?(variant, context)

      product = context&.dig(:product) || variant.try(:product)

      if match_product_id.present? && (product&.id || variant.try(:product_id)) != match_product_id
        return false
      end

      if match_product_type_id.present? && product&.try(:product_type_id) != match_product_type_id
        return false
      end

      if match_sku_prefix.present?
        sku = variant.try(:sku).to_s
        return false unless sku.start_with?(match_sku_prefix.to_s)
      end

      if match_sku_regex.present?
        sku = variant.try(:sku).to_s
        return false unless Regexp.new(match_sku_regex.to_s).match?(sku)
      end

      if match_tag.present?
        tags = extract_tags(product, variant)
        return false unless tags.any? { |t| t.casecmp(match_tag.to_s).zero? }
      end

      if match_option_values.is_a?(Hash) && match_option_values.compact_blank.any?
        opt_map = context&.dig(:option_values) || extract_option_values_map(variant)
        match_option_values.compact_blank.each do |opt_name, expected_val|
          actual_val = find_option_value(opt_map, opt_name)
          return false unless option_matches?(actual_val, expected_val)
        end
      end

      true
    end

    private

    def variant_digital?(variant, context)
      return context[:digital] if context && context.key?(:digital)
      return true if variant.respond_to?(:digital?) && variant.digital?

      product = context&.dig(:product) || variant.try(:product)
      return true if product.respond_to?(:digital?) && product.digital?

      false
    end

    def extract_tags(product, variant)
      raw = []
      raw.concat(Array(product.try(:tag_list))) if product.respond_to?(:tag_list)
      meta = product.try(:metadata)
      raw.concat(Array(meta['tags'])) if meta.is_a?(Hash) && meta['tags'].present?
      vmeta = variant.try(:metadata)
      raw.concat(Array(vmeta['tags'])) if vmeta.is_a?(Hash) && vmeta['tags'].present?
      raw.map(&:to_s).uniq
    end

    def extract_option_values_map(variant)
      return {} unless variant.respond_to?(:option_values)

      variant.option_values.each_with_object({}) do |ov, acc|
        name = ov.try(:option_type)&.presentation.presence || ov.try(:option_type)&.name.presence
        val = ov.try(:presentation).presence || ov.try(:name).presence
        acc[name.to_s.downcase] = val.to_s if name.present? && val.present?
      end
    end

    def find_option_value(opt_map, key)
      k = key.to_s.downcase.strip
      return opt_map[k] if opt_map.key?(k)

      matched_key = opt_map.keys.find { |mk| mk.include?(k) || k.include?(mk) }
      matched_key ? opt_map[matched_key] : nil
    end

    def option_matches?(actual, expected)
      return false if actual.blank?

      a = actual.to_s.downcase.strip
      if expected.is_a?(Array)
        expected.any? { |e| a == e.to_s.downcase.strip }
      else
        e = expected.to_s.downcase.strip
        a == e || a.gsub(/\s+/, '') == e.gsub(/\s+/, '')
      end
    end

    def validate_at_least_one_matcher
      has_matcher = match_product_id.present? ||
                    match_product_type_id.present? ||
                    match_sku_prefix.present? ||
                    match_sku_regex.present? ||
                    match_tag.present? ||
                    (match_option_values.is_a?(Hash) && match_option_values.compact_blank.any?)
      return if has_matcher

      errors.add(:base, 'Rule must specify at least one matching condition (product type, product, option values, SKU prefix/regex, or tag)')
    end

    def validate_regex_syntax
      return if match_sku_regex.blank?

      Regexp.new(match_sku_regex.to_s)
    rescue RegexpError => e
      errors.add(:match_sku_regex, "is invalid: #{e.message}")
    end

    def validate_store_isolation
      return if store_id.blank?

      if shipping_specification && shipping_specification.store_id != store_id
        errors.add(:shipping_specification_id, 'must belong to the same store')
      end
      if match_product && match_product.store_id != store_id
        errors.add(:match_product_id, 'must belong to the same store')
      end
      if match_product_type && match_product_type.respond_to?(:store_id) && match_product_type.store_id.present? && match_product_type.store_id != store_id
        errors.add(:match_product_type_id, 'must belong to the same store')
      end
    end
  end
end
