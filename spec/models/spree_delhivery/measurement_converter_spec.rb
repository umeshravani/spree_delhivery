# frozen_string_literal: true

require 'spec_helper'
require_relative '../../../lib/spree_delhivery/errors'
require_relative '../../../app/models/spree_delhivery/measurement_converter'
require_relative '../../../lib/spree_delhivery/packaging/parcel_calculator'

RSpec.describe SpreeDelhivery::MeasurementConverter do
  describe '.to_grams!' do
    it 'converts g, kg, lb, oz using exact BigDecimal math' do
      expect(described_class.to_grams!(840, unit: 'g')).to eq(BigDecimal('840'))
      expect(described_class.to_grams!(3.8, unit: 'kg')).to eq(BigDecimal('3800'))
      expect(described_class.to_grams!(2, unit: 'lb')).to eq(BigDecimal('907.1847'))
      expect(described_class.to_grams!(16, unit: 'oz')).to eq(BigDecimal('453.5924'))
    end

    it 'raises UnresolvedMeasurementError on missing, zero, negative, or unknown unit' do
      expect { described_class.to_grams!(nil, unit: 'g') }.to raise_error(SpreeDelhivery::UnresolvedMeasurementError)
      expect { described_class.to_grams!(0, unit: 'g') }.to raise_error(SpreeDelhivery::UnresolvedMeasurementError)
      expect { described_class.to_grams!(-10, unit: 'g') }.to raise_error(SpreeDelhivery::UnresolvedMeasurementError)
      expect { described_class.to_grams!(100, unit: 'stone') }.to raise_error(SpreeDelhivery::UnresolvedMeasurementError)
    end
  end

  describe '.to_centimeters!' do
    it 'converts mm, cm, m, in, ft accurately' do
      expect(described_class.to_centimeters!(305, unit: 'mm')).to eq(BigDecimal('30.5'))
      expect(described_class.to_centimeters!(126, unit: 'cm')).to eq(BigDecimal('126'))
      expect(described_class.to_centimeters!(1.2, unit: 'm')).to eq(BigDecimal('120'))
      expect(described_class.to_centimeters!(48, unit: 'in')).to eq(BigDecimal('121.92'))
      expect(described_class.to_centimeters!(2, unit: 'ft')).to eq(BigDecimal('60.96'))
    end

    it 'raises UnresolvedMeasurementError on missing, zero, negative, or unknown unit' do
      expect { described_class.to_centimeters!(nil, unit: 'cm') }.to raise_error(SpreeDelhivery::UnresolvedMeasurementError)
      expect { described_class.to_centimeters!(0, unit: 'cm') }.to raise_error(SpreeDelhivery::UnresolvedMeasurementError)
      expect { described_class.to_centimeters!(-5, unit: 'cm') }.to raise_error(SpreeDelhivery::UnresolvedMeasurementError)
      expect { described_class.to_centimeters!(10, unit: 'cubits') }.to raise_error(SpreeDelhivery::UnresolvedMeasurementError)
    end
  end

  describe 'R1001 volumetric and chargeable weight' do
    it 'computes 11642.4g volumetric and 11643g ceil chargeable weight for 126x66x7 cm / 3800g' do
      vol = described_class.volumetric_weight_grams(length_cm: 126, breadth_cm: 66, height_cm: 7, divisor: 5000)
      expect(vol).to eq(BigDecimal('11642.4'))

      chg = described_class.chargeable_weight_grams(actual_grams: 3800, volumetric_grams: vol, rounding: :ceil, packaging_type: 'Box')
      expect(chg).to eq(11_643)
    end

    it 'uses actual weight for Flyer shipments' do
      vol = described_class.volumetric_weight_grams(length_cm: 126, breadth_cm: 66, height_cm: 7, divisor: 5000)
      chg = described_class.chargeable_weight_grams(actual_grams: 3800, volumetric_grams: vol, rounding: :ceil, packaging_type: 'Flyer')
      expect(chg).to eq(3800)
    end
  end
end
