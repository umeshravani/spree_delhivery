# frozen_string_literal: true

require 'spec_helper'
require 'ostruct'
require_relative '../../../lib/spree_delhivery/errors'
require_relative '../../../lib/spree_delhivery/packaging/parcel_calculator'

RSpec.describe 'SpreeDelhivery P4.4B ParcelCalculator Specification Versioning' do
  it 'changes allocation_fingerprint when specification version changes' do
    calc = SpreeDelhivery::Packaging::ParcelCalculator.new

    p1 = calc.send(
      :build_single_parcel,
      {
        sku: 'FRAME-18X12',
        unit_weight_grams: BigDecimal('2000'),
        tare_weight_grams: BigDecimal('400'),
        length_cm: BigDecimal('52'),
        breadth_cm: BigDecimal('36'),
        height_cm: BigDecimal('6'),
        packaging_type: 'box',
        source: 'packaging_rule',
        shipping_specification_id: 10,
        shipping_specification_version: 1
      },
      index: 0,
      quantity_in_box: 1
    )

    p2 = calc.send(
      :build_single_parcel,
      {
        sku: 'FRAME-18X12',
        unit_weight_grams: BigDecimal('2000'),
        tare_weight_grams: BigDecimal('400'),
        length_cm: BigDecimal('52'),
        breadth_cm: BigDecimal('36'),
        height_cm: BigDecimal('6'),
        packaging_type: 'box',
        source: 'packaging_rule',
        shipping_specification_id: 10,
        shipping_specification_version: 2
      },
      index: 0,
      quantity_in_box: 1
    )

    expect(p1.to_h[:shipping_specification_version]).to eq(1)
    expect(p2.to_h[:shipping_specification_version]).to eq(2)
    expect(Digest::SHA256.hexdigest([p1.to_h].to_json)).not_to eq(Digest::SHA256.hexdigest([p2.to_h].to_json))
  end
end
