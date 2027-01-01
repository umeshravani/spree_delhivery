# frozen_string_literal: true

require 'spec_helper'
require_relative '../../../lib/spree_delhivery/reconciliation/provenance_report'

RSpec.describe SpreeDelhivery::Reconciliation::ProvenanceReport do
  OrderStub = Struct.new(:number, :currency, :delivery_total, :metadata, keyword_init: true)

  it 'captures exact R1001 logistics shortfall without altering historical order amounts' do
    order = OrderStub.new(
      number: 'R1001',
      currency: 'INR',
      delivery_total: BigDecimal('211.36'),
      metadata: {
        'delhivery_rate_snapshot' => { 'estimated_carrier_cost' => '692.09' },
        'delhivery_cod_pricing' => { 'customer_cod_fee' => '99.00' }
      }
    )

    report = described_class.analyze_order(order)
    expect(report[:customer_logistics_paid]).to eq('310.36')
    expect(report[:estimated_carrier_cost]).to eq('692.09')
    expect(report[:shipping_variance]).to eq('-381.73')
    expect(report[:merchant_shipping_subsidy]).to eq('381.73')
    expect(report[:undercharged]).to be(true)
  end
end
