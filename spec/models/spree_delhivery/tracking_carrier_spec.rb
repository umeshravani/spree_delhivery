# frozen_string_literal: true

require 'spec_helper'
require_relative '../../../lib/spree_delhivery/tracking_carrier'

unless defined?(Spree)
  module Spree
    class LabelPurchase
      attr_reader :external_id, :carrier, :service, :tracking_number, :tracking_url, :cost, :currency, :format, :file_url, :metadata

      def initialize(**kwargs)
        kwargs.each { |k, v| instance_variable_set("@#{k}", v) }
      end
    end

    module Core
      class FulfillmentProvider; end
    end
  end
end

require_relative '../../../app/models/spree_delhivery/fulfillment_provider'

RSpec.describe SpreeDelhivery::TrackingCarrier do
  describe '.register!' do
    context 'when Spree supports tracking_carriers registry' do
      let(:carriers) { { 'dhl' => { name: 'DHL Express', url: 'https://www.dhl.com/track?tracking-id=:tracking' } } }

      before do
        allow(Spree).to receive(:respond_to?).and_call_original
        allow(Spree).to receive(:respond_to?).with(:tracking_carriers).and_return(true)
        allow(Spree).to receive(:respond_to?).with(:tracking_carriers, true).and_return(true)
        allow(Spree).to receive(:tracking_carriers).and_return(carriers)
      end

      it 'registers delhivery with canonical slug, display name, and :tracking template' do
        expect(described_class.register!).to be(true)
        expect(carriers['delhivery']).to eq(
          name: 'Delhivery',
          url: 'https://www.delhivery.com/track/package/:tracking'
        )
        expect(carriers['dhl']).to eq(
          name: 'DHL Express',
          url: 'https://www.dhl.com/track?tracking-id=:tracking'
        )
      end

      it 'is idempotent across repeated initialization calls' do
        described_class.register!
        described_class.register!
        expect(carriers.keys).to eq(%w[dhl delhivery])
      end
    end

    context 'when Spree does not support tracking_carriers registry (older Spree 6.0.x)' do
      before do
        allow(Spree).to receive(:respond_to?).and_call_original
        allow(Spree).to receive(:respond_to?).with(:tracking_carriers).and_return(false)
      end

      it 'acts as a safe feature-gated no-op' do
        expect(described_class.register!).to be(false)
      end
    end
  end

  describe '.tracking_url_for' do
    it 'returns the Delhivery tracking URL without external requests' do
      expect(described_class.tracking_url_for('32966010000501')).to eq(
        'https://www.delhivery.com/track/package/32966010000501'
      )
      expect(described_class.tracking_url_for('  ')).to be_nil
    end
  end

  describe SpreeDelhivery::FulfillmentProvider do
    it 'emits canonical delhivery carrier slug in build_label_purchase' do
      provider = described_class.new
      fake_client = double('Client', fetch_packing_slip_url: 'https://example.test/slip.pdf')
      fake_integration = double('Integration', client: fake_client)
      fake_owner = double('Fulfillment', selected_delivery_rate: nil, order: nil, store: nil)

      label = provider.send(:build_label_purchase, fake_owner, fake_integration, 'Express', '32966010000501')
      expect(label.carrier).to eq('delhivery')
      expect(label.tracking_url).to eq('https://www.delhivery.com/track/package/32966010000501')
    end
  end
end
