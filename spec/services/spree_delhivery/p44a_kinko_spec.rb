# frozen_string_literal: true

require 'spec_helper'
require 'ostruct'
require_relative '../../../lib/spree_delhivery/errors'
require_relative '../../../lib/spree_delhivery/rate_quote'
require_relative '../../../app/services/spree_delhivery/client'

RSpec.describe 'SpreeDelhivery::Client P4.4A Kinko Live Quotation' do
  let(:client) { SpreeDelhivery::Client.new(api_token: 'tok_test_123', client_name: 'THEWALLX', test_mode: false, store_key: 'p44a') }

  it 'maps legacy display names to lowercase wire ipkg_type values and rejects unsupported types' do
    expect(SpreeDelhivery::Client.normalize_ipkg_type!('Box')).to eq('box')
    expect(SpreeDelhivery::Client.normalize_ipkg_type!('Flyer')).to eq('flyer')
    expect(SpreeDelhivery::Client.normalize_ipkg_type!('Empty')).to eq('empty')
    expect(SpreeDelhivery::Client.normalize_ipkg_type!('Bagl Box')).to eq('bagl_box')

    expect {
      SpreeDelhivery::Client.normalize_ipkg_type!('WoodenCrate')
    }.to raise_error(SpreeDelhivery::InvalidPackagingTypeError, /Unsupported Delhivery ipkg_type/)
  end

  it 'parses verified R1001 Surface Pre-paid response with charge_DPH, gross_amount, CGST/SGST, and total_amount' do
    body = [
      {
        'charge_DL' => 425,
        'charge_DPH' => 15.66,
        'charge_LM' => 25,
        'charge_PEAK' => 2,
        'charge_CUSTOM_TEST' => 0.0,
        'gross_amount' => 467.66,
        'tax_data' => { 'SGST' => 42.09, 'CGST' => 42.09 },
        'total_amount' => 551.84,
        'charged_weight' => 11_643,
        'zone' => 'D'
      }
    ].to_json

    captured_params = nil
    conn_double = instance_double(Faraday::Connection)
    allow(client).to receive(:connection).and_return(conn_double)
    allow(conn_double).to receive(:get).with('/api/kinko/v1/invoice/charges/.json') do |&blk|
      req = OpenStruct.new(params: {})
      blk.call(req)
      captured_params = req.params
      OpenStruct.new(success?: true, status: 200, body: body)
    end

    quote = client.calculate_rate_quote(
      origin_pin: '505001',
      destination_pin: '421311',
      weight_in_grams: 11_643,
      mode: 'S',
      payment_type: 'Pre-paid',
      length_cm: 126,
      breadth_cm: 66,
      height_cm: 7,
      packaging_type: 'Box'
    )

    expect(captured_params['ipkg_type']).to eq('box')
    expect(quote.available?).to be(true)
    expect(quote.http_status).to eq(200)
    expect(quote.base_freight).to eq(BigDecimal('425'))
    expect(quote.diesel_surcharge).to eq(BigDecimal('15.66'))
    expect(quote.last_mile_surcharge).to eq(BigDecimal('25'))
    expect(quote.peak_surcharge).to eq(BigDecimal('2'))
    expect(quote.gross_amount).to eq(BigDecimal('467.66'))
    expect(quote.sgst).to eq(BigDecimal('42.09'))
    expect(quote.cgst).to eq(BigDecimal('42.09'))
    expect(quote.tax).to eq(BigDecimal('84.18'))
    expect(quote.total_amount).to eq(BigDecimal('551.84'))
    expect(quote.reconciled_difference).to eq(BigDecimal('0'))
    expect(quote.cod_amount_aware).to be(false)
    expect(quote.other_charges).to eq('charge_CUSTOM_TEST' => '0.0')
  end

  it 'parses verified R1001 Express COD response and captures sanitized HTTP 400 errors' do
    cod_body = [
      {
        'charge_DL' => 1660,
        'charge_DPH' => 61.17,
        'charge_LM' => 25,
        'charge_PEAK' => 4,
        'charge_COD' => 40,
        'gross_amount' => 1790.17,
        'tax_data' => { 'SGST' => 161.12, 'CGST' => 161.12 },
        'total_amount' => 2112.41
      }
    ].to_json

    conn_double = instance_double(Faraday::Connection)
    allow(client).to receive(:connection).and_return(conn_double)
    allow(conn_double).to receive(:get).and_return(
      OpenStruct.new(success?: true, status: 200, body: cod_body)
    )

    quote = client.calculate_rate_quote(
      origin_pin: '505001',
      destination_pin: '421311',
      weight_in_grams: 11_643,
      mode: 'E',
      payment_type: 'COD',
      packaging_type: 'Box'
    )
    expect(quote.cod_fee).to eq(BigDecimal('40'))
    expect(quote.diesel_surcharge).to eq(BigDecimal('61.17'))
    expect(quote.total_amount).to eq(BigDecimal('2112.41'))

    allow(conn_double).to receive(:get).and_return(
      OpenStruct.new(success?: false, status: 400, body: { error: 'ipkg_type is mandatory field' }.to_json)
    )
    bad = client.calculate_rate_quote(
      origin_pin: '505001',
      destination_pin: '421311',
      weight_in_grams: 11_643,
      mode: 'S',
      packaging_type: 'Box'
    )
    expect(bad.available?).to be(false)
    expect(bad.http_status).to eq(400)
    expect(bad.error_message).to include('HTTP 400: ipkg_type is mandatory field')
  end
end
