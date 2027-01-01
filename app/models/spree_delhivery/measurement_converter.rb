# frozen_string_literal: true

require 'bigdecimal'
require 'bigdecimal/util'

module SpreeDelhivery
  module MeasurementConverter
    DEFAULT_VOLUMETRIC_DIVISOR = BigDecimal('5000')

    WEIGHT_FACTORS_TO_GRAMS = {
      'g' => BigDecimal('1'),
      'gm' => BigDecimal('1'),
      'gms' => BigDecimal('1'),
      'gram' => BigDecimal('1'),
      'grams' => BigDecimal('1'),
      'kg' => BigDecimal('1000'),
      'kgs' => BigDecimal('1000'),
      'kilogram' => BigDecimal('1000'),
      'kilograms' => BigDecimal('1000'),
      'lb' => BigDecimal('453.59237'),
      'lbs' => BigDecimal('453.59237'),
      'pound' => BigDecimal('453.59237'),
      'pounds' => BigDecimal('453.59237'),
      'oz' => BigDecimal('28.349523125'),
      'ounce' => BigDecimal('28.349523125'),
      'ounces' => BigDecimal('28.349523125')
    }.freeze

    DIMENSION_FACTORS_TO_CM = {
      'mm' => BigDecimal('0.1'),
      'millimeter' => BigDecimal('0.1'),
      'millimeters' => BigDecimal('0.1'),
      'millimetre' => BigDecimal('0.1'),
      'millimetres' => BigDecimal('0.1'),
      'cm' => BigDecimal('1'),
      'centimeter' => BigDecimal('1'),
      'centimeters' => BigDecimal('1'),
      'centimetre' => BigDecimal('1'),
      'centimetres' => BigDecimal('1'),
      'm' => BigDecimal('100'),
      'meter' => BigDecimal('100'),
      'meters' => BigDecimal('100'),
      'metre' => BigDecimal('100'),
      'metres' => BigDecimal('100'),
      'in' => BigDecimal('2.54'),
      'inch' => BigDecimal('2.54'),
      'inches' => BigDecimal('2.54'),
      '"' => BigDecimal('2.54'),
      'ft' => BigDecimal('30.48'),
      'foot' => BigDecimal('30.48'),
      'feet' => BigDecimal('30.48'),
      "'" => BigDecimal('30.48')
    }.freeze

    class << self
      # Strictly converts a positive length value to BigDecimal centimeters.
      # Raises SpreeDelhivery::UnresolvedMeasurementError on missing, non-positive, or unknown-unit inputs.
      def to_centimeters!(value, unit: 'cm')
        bd = parse_positive_decimal!(value, field: 'dimension')
        norm_unit = normalize_unit(unit, default: 'cm')
        factor = DIMENSION_FACTORS_TO_CM[norm_unit]
        raise UnresolvedMeasurementError, "Unsupported dimension unit: '#{unit}'" unless factor

        (bd * factor).round(4)
      end

      # Strictly converts a positive weight value to BigDecimal grams.
      # Raises SpreeDelhivery::UnresolvedMeasurementError on missing, non-positive, or unknown-unit inputs.
      def to_grams!(value, unit: 'g')
        bd = parse_positive_decimal!(value, field: 'weight')
        norm_unit = normalize_unit(unit, default: 'g')
        factor = WEIGHT_FACTORS_TO_GRAMS[norm_unit]
        raise UnresolvedMeasurementError, "Unsupported weight unit: '#{unit}'" unless factor

        (bd * factor).round(4)
      end

      # Backwards-compatible wrappers that still raise on invalid inputs rather than inventing 500g / 10cm.
      def to_centimeters(value, unit: 'cm')
        to_centimeters!(value, unit: unit)
      end

      def to_grams(value, unit: 'g')
        to_grams!(value, unit: unit)
      end

      # Volumetric weight in grams: ((L_cm * B_cm * H_cm) / divisor) * 1000
      # Example (R1001): (126 * 66 * 7) / 5000 * 1000 = 11642.4 g
      def volumetric_weight_grams(length_cm:, breadth_cm:, height_cm:, divisor: DEFAULT_VOLUMETRIC_DIVISOR)
        l = parse_positive_decimal!(length_cm, field: 'length_cm')
        b = parse_positive_decimal!(breadth_cm, field: 'breadth_cm')
        h = parse_positive_decimal!(height_cm, field: 'height_cm')
        div = parse_positive_decimal!(divisor, field: 'volumetric_divisor')

        ((l * b * h) / div) * BigDecimal('1000')
      end

      # Chargeable weight in integer grams.
      # For Box shipments: max(actual_grams, volumetric_grams), rounded up (ceil) by default.
      # For Flyer shipments: actual_grams (unless carrier contract applies volumetric).
      def chargeable_weight_grams(actual_grams:, volumetric_grams:, rounding: :ceil, packaging_type: 'Box')
        actual = parse_positive_decimal!(actual_grams, field: 'actual_grams')
        vol = volumetric_grams.nil? ? BigDecimal('0') : BigDecimal(volumetric_grams.to_s)
        basis = packaging_type.to_s.casecmp('flyer').zero? ? actual : [actual, vol].max

        case rounding.to_sym
        when :ceil
          basis.ceil
        when :round
          basis.round(0).to_i
        else
          basis.ceil
        end
      end

      # Delegates package calculation to Packaging::ParcelCalculator.
      def package_dead_weight_in_grams(package, config = {})
        Packaging::ParcelCalculator.new(config).calculate(package).total_actual_weight_grams.ceil
      end

      def package_dimensions_in_cm(package, config = {})
        parcel = Packaging::ParcelCalculator.new(config).calculate(package).primary_parcel
        [parcel.length_cm.ceil, parcel.breadth_cm.ceil, parcel.height_cm.ceil]
      end

      def chargeable_weight_in_grams(package, config = {})
        Packaging::ParcelCalculator.new(config).calculate(package).total_chargeable_weight_grams
      end

      private

      def parse_positive_decimal!(value, field:)
        raise UnresolvedMeasurementError, "Missing #{field}" if value.nil? || value.to_s.strip.empty?

        bd = BigDecimal(value.to_s)
        raise UnresolvedMeasurementError, "#{field} must be positive (got #{value})" unless bd.positive?

        bd
      rescue ArgumentError
        raise UnresolvedMeasurementError, "Invalid numeric #{field}: '#{value}'"
      end

      def normalize_unit(unit, default:)
        u = unit.to_s.strip.downcase
        u.empty? ? default : u
      end
    end
  end
end
