# frozen_string_literal: true

require 'spec_helper'
require_relative '../../../lib/spree_delhivery/errors'
require_relative '../../../app/models/spree_delhivery/measurement_converter'
require_relative '../../../lib/spree_delhivery/packaging/parcel_calculator'

RSpec.describe SpreeDelhivery::Packaging::ParcelCalculator do
  VariantStub = Struct.new(:sku, :weight, :weight_unit, :height, :width, :depth, :dimensions_unit, :metadata, :product, :carton_package_type, keyword_init: true)
  ProductStub = Struct.new(:metadata, keyword_init: true)
  ItemStub = Struct.new(:variant, :quantity, keyword_init: true)

  it 'calculates exact R1001 manual parcel fixture (3800g, 126x66x7 cm -> 11642.4g vol, 11643g chargeable)' do
    result = described_class.new.calculate(
      manual_parcel: {
        sku: 'TWX-10-459',
        weight: 3800,
        weight_unit: 'g',
        length: 126,
        breadth: 66,
        height: 7,
        dimensions_unit: 'cm',
        packaging_type: 'Box'
      }
    )

    expect(result.parcels.size).to eq(1)
    expect(result.total_actual_weight_grams).to eq(BigDecimal('3800'))
    expect(result.total_volumetric_weight_grams).to eq(BigDecimal('11642.4'))
    expect(result.total_chargeable_weight_grams).to eq(11_643)
  end

  it 'packs one item per box by default for multiple wall frames instead of taking max dimensions' do
    v = VariantStub.new(sku: 'FRAME-1', weight: 2000, weight_unit: 'g', height: 50, width: 60, depth: 80, dimensions_unit: 'cm', metadata: {})
    result = described_class.new.calculate([ItemStub.new(variant: v, quantity: 2)])

    expect(result.parcels.size).to eq(2)
    expect(result.total_actual_weight_grams).to eq(BigDecimal('4000'))
    expect(result.total_chargeable_weight_grams).to eq(96_000) # 2 * (80*60*50/5000*1000 = 48000g)
  end

  it 'raises UnresolvedMeasurementError when measurements are missing in strict mode' do
    v = VariantStub.new(sku: 'BROKEN-1', weight: 0, weight_unit: 'g', height: nil, width: nil, depth: nil, dimensions_unit: 'cm', metadata: {})
    expect {
      described_class.new(missing_measurement_policy: 'strict').calculate([ItemStub.new(variant: v, quantity: 1)])
    }.to raise_error(SpreeDelhivery::UnresolvedMeasurementError, /BROKEN-1/)
  end

  it 'applies explicit override precedence over native variant measurements' do
    v = VariantStub.new(
      sku: 'OVERRIDE-1',
      weight: 1000, weight_unit: 'g',
      height: 10, width: 10, depth: 10, dimensions_unit: 'cm',
      metadata: {
        'delhivery_parcel_override' => {
          'weight' => 3800, 'weight_unit' => 'g',
          'length' => 126, 'breadth' => 66, 'height' => 7, 'dimensions_unit' => 'cm'
        }
      }
    )
    result = described_class.new.calculate([ItemStub.new(variant: v, quantity: 1)])
    expect(result.primary_parcel.measurement_source).to eq('variant_parcel_override')
    expect(result.primary_parcel.readiness_status).to eq('fully_packed_parcel')
    expect(result.total_chargeable_weight_grams).to eq(11_643)
  end

  it 'distinguishes bare_product measurements and blocks them when require_packed_for_bare_products is enabled' do
    v = VariantStub.new(
      sku: 'BARE-1',
      weight: 840, weight_unit: 'g',
      height: 305, width: 457, depth: 35, dimensions_unit: 'mm',
      metadata: { 'shipping_measurement_basis' => 'bare_product_measurements' }
    )

    bare_res = described_class.new(require_packed_for_bare_products: false).calculate([ItemStub.new(variant: v, quantity: 1)])
    expect(bare_res.readiness_status).to eq('bare_product')

    expect {
      described_class.new(require_packed_for_bare_products: true).calculate([ItemStub.new(variant: v, quantity: 1)])
    }.to raise_error(SpreeDelhivery::UnresolvedMeasurementError, /bare_product/)
  end
end
