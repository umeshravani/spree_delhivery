# frozen_string_literal: true

require 'spec_helper'
require_relative '../../../lib/spree_delhivery/cod_pricing/calculator'
require_relative '../../../lib/spree_delhivery/cod_pricing/quote_provider'

RSpec.describe SpreeDelhivery::CodPricing::Calculator do
  describe 'fixed mode (backward compatibility)' do
    it 'uses configured preferred_cod_surcharge without hardcoded defaults' do
      calc = described_class.new(mode: 'fixed', cod_surcharge: '99.0')
      res = calc.calculate(order_total_before_cod: '6753.50')

      expect(res.eligible).to be(true)
      expect(res.customer_cod_fee).to eq(BigDecimal('99.00'))
      expect(res.collectible_amount).to eq(BigDecimal('6852.50'))
      expect(res.quote_source).to eq('fixed_surcharge')
    end

    it 'defaults to 0 when unconfigured' do
      calc = described_class.new(mode: 'fixed')
      res = calc.calculate(order_total_before_cod: '1000.00')
      expect(res.customer_cod_fee).to eq(BigDecimal('0.00'))
    end
  end

  describe 'contract_rate mode' do
    it 'computes higher_of_flat_or_percentage accurately using BigDecimal' do
      calc = described_class.new(
        mode: 'contract_rate',
        min_flat_fee: '40.00',
        percentage_rate: '2.0',
        calculation_rule: 'higher_of_flat_or_percentage',
        percentage_base: 'order_total_before_cod',
        tax_inclusive: true
      )

      low = calc.calculate(order_total_before_cod: '1000.00')
      expect(low.customer_cod_fee).to eq(BigDecimal('40.00')) # max(40, 20)

      high = calc.calculate(order_total_before_cod: '5000.00')
      expect(high.customer_cod_fee).to eq(BigDecimal('100.00')) # max(40, 100)
      expect(high.collectible_amount).to eq(BigDecimal('5100.00'))
    end

    it 'solves F = r * (B + F) cleanly in collectible_including_cod mode without under-recovery' do
      calc = described_class.new(
        mode: 'contract_rate',
        min_flat_fee: '0.00',
        percentage_rate: '2.0',
        calculation_rule: 'higher_of_flat_or_percentage',
        percentage_base: 'collectible_including_cod',
        tax_inclusive: true
      )

      res = calc.calculate(order_total_before_cod: '9800.00')
      # 2% of (9800 + 200) = 200.00 exact!
      expect(res.customer_cod_fee).to eq(BigDecimal('200.00'))
      expect(res.collectible_amount).to eq(BigDecimal('10000.00'))
      expect((res.collectible_amount * BigDecimal('0.02')).round(2)).to eq(res.customer_cod_fee)
    end

    it 'applies exclusive tax and optional handling fee accurately' do
      calc = described_class.new(
        mode: 'contract_rate',
        min_flat_fee: '50.00',
        percentage_rate: '0',
        handling_fee: '10.00',
        tax_inclusive: false,
        tax_rate_percent: '18.0'
      )

      res = calc.calculate(order_total_before_cod: '1000.00')
      expect(res.estimated_carrier_cod_fee).to eq(BigDecimal('50.00'))
      expect(res.handling_fee).to eq(BigDecimal('10.00'))
      expect(res.tax_amount).to eq(BigDecimal('10.80')) # 18% of 60
      expect(res.customer_cod_fee).to eq(BigDecimal('70.80'))
      expect(res.collectible_amount).to eq(BigDecimal('1070.80'))
    end
  end

  describe 'merchant_absorbed mode' do
    it 'charges customer 0 while recording estimated carrier COD cost' do
      calc = described_class.new(
        mode: 'merchant_absorbed',
        min_flat_fee: '45.00',
        percentage_rate: '1.5',
        calculation_rule: 'higher_of_flat_or_percentage'
      )

      res = calc.calculate(order_total_before_cod: '4000.00')
      expect(res.customer_cod_fee).to eq(BigDecimal('0.00'))
      expect(res.estimated_carrier_cod_fee).to eq(BigDecimal('60.00'))
      expect(res.collectible_amount).to eq(BigDecimal('4000.00'))
    end
  end

  describe 'carrier_quote mode & fallback' do
    it 'falls back deterministically when live quote provider is not amount-aware' do
      provider = SpreeDelhivery::CodPricing::QuoteProvider.new(client: nil, amount_aware: false)
      calc = described_class.new(
        mode: 'carrier_quote',
        quote_fallback_mode: 'contract_rate',
        min_flat_fee: '50.00',
        percentage_rate: '2.0'
      )

      res = calc.calculate(order_total_before_cod: '5000.00', quote_provider: provider)
      expect(res.eligible).to be(true)
      expect(res.quote_source).to eq('fallback_contract_rate')
      expect(res.customer_cod_fee).to eq(BigDecimal('100.00'))
    end

    it 'uses verified amount-aware quote when supported and falls back on error' do
      client = double('QuoteClient')
      allow(client).to receive(:calculate_cod_fee).and_return('75.50')
      provider = SpreeDelhivery::CodPricing::QuoteProvider.new(client: client, amount_aware: true)
      calc = described_class.new(mode: 'carrier_quote', quote_fallback_mode: 'fixed', cod_surcharge: '50.00')

      res = calc.calculate(order_total_before_cod: '3000.00', quote_provider: provider)
      expect(res.quote_source).to eq('verified_carrier_quote')
      expect(res.customer_cod_fee).to eq(BigDecimal('75.50'))

      failing_client = double('FailingClient')
      allow(failing_client).to receive(:calculate_cod_fee).and_raise(StandardError, 'timeout')
      failing_provider = SpreeDelhivery::CodPricing::QuoteProvider.new(client: failing_client, amount_aware: true)
      fallback_res = calc.calculate(order_total_before_cod: '3000.00', quote_provider: failing_provider)
      expect(fallback_res.quote_source).to eq('fallback_fixed_surcharge')
      expect(fallback_res.customer_cod_fee).to eq(BigDecimal('50.00'))
    end
  end

  describe 'eligibility limits' do
    it 'rejects orders below min_order_amount or above max_collectible_amount' do
      calc = described_class.new(mode: 'fixed', cod_surcharge: '50', min_order_amount: '500', max_collectible_amount: '50000')
      expect(calc.calculate(order_total_before_cod: '400').eligible).to be(false)
      expect(calc.calculate(order_total_before_cod: '55000').eligible).to be(false)
      expect(calc.calculate(order_total_before_cod: '1000').eligible).to be(true)
    end
  end
end
