# frozen_string_literal: true

require 'spec_helper'
require 'faraday'
require 'json'
require_relative '../../../lib/spree_delhivery/errors'
require_relative '../../../lib/spree_delhivery/rate_quote'
require_relative '../../../app/services/spree_delhivery/client'

RSpec.describe SpreeDelhivery::Client do
  before { described_class.reset_runtime_state! }

  def build_client(stubs:, test_mode: false, cache_ttl: 120)
    adapter = [:test, stubs]
    described_class.new(
      api_token: 'test_token_123',
      client_name: 'TESTCLIENT',
      test_mode: test_mode,
      store_key: 'store_1',
      cache_ttl: cache_ttl,
      adapter: adapter
    )
  end

  it 'sends documented Kinko B2C parameters including dimensions and ipkg_type and parses structured breakdown (R1001)' do
    captured_params = nil
    stubs = Faraday::Adapter::Test::Stubs.new do |stub|
      stub.get('/api/kinko/v1/invoice/charges/.json') do |env|
        captured_params = env.params
        [
          200,
          { 'Content-Type' => 'application/json' },
          [{
            'total_amount' => 692.08,
            'charge_DL' => 425.00,
            'charge_COD' => 118.84,
            'charge_LM' => 25.00,
            'charge_PEAK' => 2.00,
            'charge_DIESEL' => 15.66,
            'tax_data' => { 'CGST' => 52.79, 'SGST' => 52.79 },
            'zone' => 'Z3',
            'charged_weight' => 11643
          }].to_json
        ]
      end
    end

    client = build_client(stubs: stubs)
    quote = client.calculate_rate_quote(
      origin_pin: '505001',
      destination_pin: '421311',
      weight_in_grams: 11_643,
      mode: 'S',
      payment_type: 'COD',
      length_cm: 126,
      breadth_cm: 66,
      height_cm: 7,
      packaging_type: 'Box',
      actual_weight_grams: 3800,
      volumetric_weight_grams: 11_642.4
    )

    expect(captured_params).to include(
      'md' => 'S',
      'cgm' => '11643',
      'o_pin' => '505001',
      'd_pin' => '421311',
      'ss' => 'Delivered',
      'pt' => 'COD',
      'l' => '126',
      'b' => '66',
      'h' => '7',
      'ipkg_type' => 'box'
    )
    expect(quote.available?).to be(true)
    expect(quote.total_amount).to eq(BigDecimal('692.08'))
    expect(quote.base_freight).to eq(BigDecimal('425.0'))
    expect(quote.cod_fee).to eq(BigDecimal('118.84'))
    expect(quote.diesel_surcharge).to eq(BigDecimal('15.66'))
    expect(quote.tax).to eq(BigDecimal('105.58'))
    expect(quote.billing_zone).to eq('Z3')
  end

  it 'does not fall back from staging to live on 401 and returns unavailable quote' do
    stubs = Faraday::Adapter::Test::Stubs.new do |stub|
      stub.get('/api/kinko/v1/invoice/charges/.json') { [401, {}, { 'error' => 'Unauthorized' }.to_json] }
    end

    client = build_client(stubs: stubs, test_mode: true)
    quote = client.calculate_rate_quote(
      origin_pin: '505001',
      destination_pin: '421311',
      weight_in_grams: 11_643,
      mode: 'E',
      payment_type: 'Pre-paid'
    )

    expect(quote.available?).to be(false)
    expect(quote.error_message).to include('HTTP 401')
  end

  it 'retries HTTP 429 and caches successful quote' do
    calls = 0
    stubs = Faraday::Adapter::Test::Stubs.new do |stub|
      stub.get('/api/kinko/v1/invoice/charges/.json') do
        calls += 1
        if calls == 1
          [429, {}, 'Rate limit']
        else
          [200, {}, [{ 'total_amount' => 2205.43, 'charge_DL' => 1660.00 }].to_json]
        end
      end
    end

    client = build_client(stubs: stubs)
    q1 = client.calculate_rate_quote(origin_pin: '505001', destination_pin: '421311', weight_in_grams: 11_643, mode: 'E', payment_type: 'COD')
    q2 = client.calculate_rate_quote(origin_pin: '505001', destination_pin: '421311', weight_in_grams: 11_643, mode: 'E', payment_type: 'COD')

    expect(calls).to eq(2) # 1st failed 429 + 2nd succeeded + 3rd served from cache
    expect(q1.total_amount).to eq(BigDecimal('2205.43'))
    expect(q2.total_amount).to eq(BigDecimal('2205.43'))
  end

  it 'checks serviceability_details cleanly' do
    stubs = Faraday::Adapter::Test::Stubs.new do |stub|
      stub.get('/c/api/pin-codes/json/') do
        [200, {}, { 'delivery_codes' => [{ 'postal_code' => { 'pin' => '421311', 'cod' => 'Y', 'pre_paid' => 'Y', 'city' => 'Bhiwandi', 'state_code' => 'MH' } }] }.to_json]
      end
    end

    client = build_client(stubs: stubs)
    details = client.serviceability_details(pin: '421311')
    expect(details[:serviceable]).to be(true)
    expect(details[:cod_serviceable]).to be(true)
    expect(details[:city]).to eq('Bhiwandi')
  end
end
