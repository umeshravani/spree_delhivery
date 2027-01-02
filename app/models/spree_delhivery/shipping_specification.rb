# frozen_string_literal: true

module SpreeDelhivery
  class ShippingSpecification < ActiveRecord::Base
    self.table_name = 'spree_delhivery_shipping_specifications'

    MEASUREMENT_BASES = %w[packed_parcel bare_plus_carton].freeze
    VERSIONED_ATTRIBUTES = %w[
      packaging_type package_type_id packed_length_cm packed_breadth_cm
      packed_height_cm packed_weight_grams tare_weight_grams
      protective_length_cm protective_breadth_cm protective_height_cm
      units_per_parcel measurement_basis active
    ].freeze

    belongs_to :store, class_name: 'Spree::Store'
    belongs_to :package_type, class_name: 'Spree::PackageType', optional: true
    has_many :revisions,
             class_name: 'SpreeDelhivery::ShippingSpecificationRevision',
             foreign_key: :shipping_specification_id,
             dependent: :destroy
    has_many :packaging_rules,
             class_name: 'SpreeDelhivery::PackagingRule',
             foreign_key: :shipping_specification_id,
             dependent: :restrict_with_error
    has_many :variant_overrides,
             class_name: 'SpreeDelhivery::VariantPackagingOverride',
             foreign_key: :shipping_specification_id,
             dependent: :destroy

    validates :code, presence: true, uniqueness: { scope: :store_id }
    validates :name, presence: true
    validates :measurement_basis, inclusion: { in: MEASUREMENT_BASES }
    validates :units_per_parcel, numericality: { only_integer: true, greater_than: 0 }
    validate :validate_packaging_type_wire_value
    validate :validate_dimensions_and_weight
    validate :validate_store_isolation

    before_update :bump_version_if_physical_changed
    after_create :record_initial_revision!
    after_update :record_revision_if_version_bumped!

    scope :for_store, ->(store) { where(store_id: store.is_a?(Spree::Store) ? store.id : store) }
    scope :active, -> { where(active: true) }

    def effective_dimensions_cm
      if package_type.present? && (packed_length_cm.to_d <= 0 || packed_breadth_cm.to_d <= 0 || packed_height_cm.to_d <= 0)
        return {
          length_cm: SpreeDelhivery::MeasurementConverter.to_centimeters!(package_type.length, unit: package_type.dimensions_unit.presence || 'cm'),
          breadth_cm: SpreeDelhivery::MeasurementConverter.to_centimeters!(package_type.width, unit: package_type.dimensions_unit.presence || 'cm'),
          height_cm: SpreeDelhivery::MeasurementConverter.to_centimeters!(package_type.height, unit: package_type.dimensions_unit.presence || 'cm')
        }
      end

      return nil unless packed_length_cm.to_d.positive? && packed_breadth_cm.to_d.positive? && packed_height_cm.to_d.positive?

      {
        length_cm: packed_length_cm.to_d,
        breadth_cm: packed_breadth_cm.to_d,
        height_cm: packed_height_cm.to_d
      }
    end

    def effective_tare_weight_grams
      tare = tare_weight_grams.to_d
      return tare if tare.positive?

      if package_type&.weight.to_d.positive?
        return SpreeDelhivery::MeasurementConverter.to_grams!(
          package_type.weight,
          unit: package_type.weight_unit.presence || 'g'
        )
      end

      BigDecimal('0')
    end

    def volumetric_weight_grams(divisor: BigDecimal('5000'))
      dims = effective_dimensions_cm
      return BigDecimal('0') unless dims

      ((dims[:length_cm] * dims[:breadth_cm] * dims[:height_cm]) / divisor) * BigDecimal('1000')
    end

    def chargeable_weight_grams(divisor: BigDecimal('5000'))
      actual = packed_weight_grams.to_d
      vol = volumetric_weight_grams(divisor: divisor)
      [actual, vol].max.ceil
    end

    def to_snapshot
      {
        'code' => code,
        'name' => name,
        'active' => active,
        'version' => version,
        'packaging_type' => packaging_type,
        'package_type_id' => package_type_id,
        'package_type_name' => package_type&.name,
        'packed_length_cm' => packed_length_cm&.to_s('F'),
        'packed_breadth_cm' => packed_breadth_cm&.to_s('F'),
        'packed_height_cm' => packed_height_cm&.to_s('F'),
        'packed_weight_grams' => packed_weight_grams&.to_s('F'),
        'tare_weight_grams' => tare_weight_grams&.to_s('F'),
        'protective_length_cm' => protective_length_cm&.to_s('F'),
        'protective_breadth_cm' => protective_breadth_cm&.to_s('F'),
        'protective_height_cm' => protective_height_cm&.to_s('F'),
        'units_per_parcel' => units_per_parcel,
        'measurement_basis' => measurement_basis
      }
    end

    private

    def validate_packaging_type_wire_value
      self.packaging_type = SpreeDelhivery::Client.normalize_ipkg_type!(packaging_type)
    rescue SpreeDelhivery::InvalidPackagingTypeError => e
      errors.add(:packaging_type, e.message)
    end

    def validate_dimensions_and_weight
      if measurement_basis == 'packed_parcel'
        dims = effective_dimensions_cm
        if dims.nil? || dims[:length_cm] <= 0 || dims[:breadth_cm] <= 0 || dims[:height_cm] <= 0
          errors.add(:base, 'Packed parcel specification requires positive outer length, breadth, and height (or a linked PackageType)')
        end
        if packed_weight_grams.to_d <= 0
          errors.add(:packed_weight_grams, 'must be greater than 0 for packed_parcel specifications')
        end
      end
    end

    def validate_store_isolation
      return unless package_type.present? && store_id.present?
      return if package_type.store_id.nil? || package_type.store_id == store_id

      errors.add(:package_type_id, 'must belong to the same store')
    end

    def bump_version_if_physical_changed
      return unless (changed & VERSIONED_ATTRIBUTES).any?

      self.version = (version_in_database || 1) + 1
      @version_bumped = true
    end

    def record_initial_revision!
      revisions.create!(
        store_id: store_id,
        version: version,
        snapshot: to_snapshot,
        changed_by: metadata['changed_by'],
        change_reason: metadata['change_reason'] || 'initial_create',
        created_at: Time.current
      )
    end

    def record_revision_if_version_bumped!
      return unless @version_bumped

      @version_bumped = false
      revisions.create!(
        store_id: store_id,
        version: version,
        snapshot: to_snapshot,
        changed_by: metadata['changed_by'],
        change_reason: metadata['change_reason'] || 'specification_updated',
        created_at: Time.current
      )
    end
  end
end
