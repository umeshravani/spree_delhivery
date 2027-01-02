# frozen_string_literal: true

require 'spec_helper'
require_relative '../../../lib/spree_delhivery/errors'
require_relative '../../../lib/spree_delhivery/rate_quote'
require_relative '../../../lib/spree_delhivery/cod_pricing/calculator'
require_relative '../../../lib/spree_delhivery/live_quote_verifier'

RSpec.describe SpreeDelhivery::LiveQuoteVerifier do
  it 'computes R1001 volumetric weight and returns structured Surface/Express Pre-paid and COD breakdown without mutating data' do
    client_double = double('SpreeDelhivery::Client')
    allow(client_double).to receive(:serviceability_details).with(pin: '505001').and_return(serviceable: true, pickup_available: true)
    allow(client_double).to receive(:serviceability_details).with(pin: '421311').and_return(serviceable: true, cod_serviceable: true)

    allow(client_double).to receive(:calculate_rate_quote) do |mode:, payment_type:, **|
      total = case [mode, payment_type]
              when %w[S Pre-paid] then BigDecimal('692.09')
              when %w[S COD] then BigDecimal('791.09')
              when %w[E Pre-paid] then BigDecimal('2205.43')
              else BigDecimal('2304.43')
              end
      SpreeDelhivery::RateQuote.new(
        mode: mode,
        service_level: mode == 'S' ? 'Surface' : 'Express',
        payment_type: payment_type,
        origin_pin: '505001',
        destination_pin: '421311',
        chargeable_weight_grams: 11_643,
        total_amount: total,
        base_freight: total,
        cod_fee: payment_type == 'COD' ? BigDecimal('99') : BigDecimal('0'),
        available: true,
        source: 'kinko_live'
      )
    end

    cod_calc = SpreeDelhivery::CodPricing::Calculator.new(
      mode: 'contract_rate',
      min_flat_fee: 40,
      percentage_rate: 1.5,
      calculation_rule: 'higher_of_flat_or_percentage',
      tax_inclusive: true
    )

    integration = double(
      'SpreeDelhivery::Integration',
      packaging_config: { volumetric_divisor: 5000, default_packaging_type: 'Box' },
      preferred_cod_contract_version: 'v1',
      client: client_double,
      cod_pricing_calculator: cod_calc
    )

    report = described_class.new(integration: integration).verify(
      origin_pin: '505001',
      destination_pin: '421311',
      actual_weight_grams: 3800,
      length_cm: 126,
      breadth_cm: 66,
      height_cm: 7,
      cod_order_amount: 5942.36
    )

    expect(report[:origin_serviceable]).to be(true)
    expect(report[:destination_serviceable]).to be(true)
    expect(report[:volumetric_weight_grams]).to eq(11_643)
    expect(report[:chargeable_weight_grams]).to eq(11_643)
    expect(report[:merchant_cod_fee_inr]).to eq(89.14)
    expect(report[:quotes]['surface_pre_paid'][:total_amount]).to eq(692.09)
    expect(report[:quotes]['express_pre_paid'][:total_amount]).to eq(2205.43)
  end
end
