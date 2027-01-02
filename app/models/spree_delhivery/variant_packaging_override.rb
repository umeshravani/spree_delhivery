# frozen_string_literal: true

module SpreeDelhivery
  class VariantPackagingOverride < ActiveRecord::Base
    self.table_name = 'spree_delhivery_variant_packaging_overrides'

    RESOLUTION_MODES = %w[specification custom_packed inherit_rules].freeze

    belongs_to :store, class_name: 'Spree::Store'
    belongs_to :variant, class_name: 'Spree::Variant'
    belongs_to :shipping_specification,
               class_name: 'SpreeDelhivery::ShippingSpecification',
               optional: true

    validates :variant_id, uniqueness: { scope: :store_id }
    validates :resolution_mode, inclusion: { in: RESOLUTION_MODES }
    validate :validate_mode_requirements
    validate :validate_store_isolation

    scope :for_store, ->(store) { where(store_id: store.is_a?(Spree::Store) ? store.id : store) }

    private

    def validate_mode_requirements
      if resolution_mode == 'specification' && shipping_specification_id.blank?
        errors.add(:shipping_specification_id, 'is required when resolution_mode is specification')
      elsif resolution_mode == 'custom_packed'
        if custom_packed_length_cm.to_d <= 0 || custom_packed_breadth_cm.to_d <= 0 ||
           custom_packed_height_cm.to_d <= 0 || custom_packed_weight_grams.to_d <= 0
          errors.add(:base, 'Custom packed override requires positive length, breadth, height, and weight')
        end
        if custom_packaging_type.present?
          self.custom_packaging_type = SpreeDelhivery::Client.normalize_ipkg_type!(custom_packaging_type)
        end
      end
    rescue SpreeDelhivery::InvalidPackagingTypeError => e
      errors.add(:custom_packaging_type, e.message)
    end

    def validate_store_isolation
      return if store_id.blank?

      if shipping_specification && shipping_specification.store_id != store_id
        errors.add(:shipping_specification_id, 'must belong to the same store')
      end
      if variant&.product && variant.product.store_id != store_id
        errors.add(:variant_id, 'must belong to the same store')
      end
    end
  end
end
