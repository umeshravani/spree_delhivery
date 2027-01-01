# frozen_string_literal: true

require 'base64'

module Spree
  class PaymentMethod < Spree::Base
    class DelhiveryCod < Spree::PaymentMethod
      self.accepts_money_amounts = true

      DELHIVERY_COD_SVG_PATH = File.expand_path('../../../assets/images/spree_delhivery/delhivery_cod.svg', __dir__)
      DELHIVERY_SVG_PATH = File.expand_path('../../../assets/images/spree_delhivery/delhivery-icon.svg', __dir__)
      DELHIVERY_PNG_PATH = File.expand_path('../../../assets/images/spree_delhivery/delhivery-icon.png', __dir__)

      def self.logo_url
        if File.exist?(DELHIVERY_COD_SVG_PATH)
          "data:image/svg+xml;base64,#{Base64.strict_encode64(File.read(DELHIVERY_COD_SVG_PATH))}"
        elsif File.exist?(DELHIVERY_SVG_PATH)
          "data:image/svg+xml;base64,#{Base64.strict_encode64(File.read(DELHIVERY_SVG_PATH))}"
        elsif File.exist?(DELHIVERY_PNG_PATH)
          "data:image/png;base64,#{Base64.strict_encode64(File.read(DELHIVERY_PNG_PATH))}"
        else
          'https://www.delhivery.com/assets/images/logo.png'
        end
      end

      def self.docs_url
        'https://www.delhivery.com'
      end

      def logo_url
        self.class.logo_url
      end

      def docs_url
        self.class.docs_url
      end

      def actions
        %w{capture void}
      end

      def can_capture?(payment)
        ['checkout', 'pending'].include?(payment.status)
      end

      def can_void?(payment)
        payment.status != 'void'
      end

      def authorize(*)
        simulated_successful_billing_response
      end

      def purchase(*)
        simulated_successful_billing_response
      end

      def capture(*)
        simulated_successful_billing_response
      end

      def cancel(*, **)
        simulated_successful_billing_response
      end

      def void(*)
        simulated_successful_billing_response
      end

      def credit(*)
        simulated_successful_billing_response
      end

      def source_required?
        false
      end

      def payment_source_class
        nil
      end

      def auto_capture?
        false
      end

      def method_type
        'spree_delhivery_cod'
      end

      def session_required?
        false
      end

      def available_for_order?(order)
        return true if order.nil? || !order.respond_to?(:store) || order.store.nil?

        integration = order.store.integrations.active.find_by(type: 'SpreeDelhivery::Integration')
        return false unless integration

        amount = order.respond_to?(:total) ? order.total.to_d : BigDecimal('0')
        min_amt = integration.preferred_cod_min_order_amount.to_d
        max_amt = integration.preferred_cod_max_collectible_amount.to_d
        return false if min_amt.positive? && amount < min_amt
        return false if max_amt.positive? && amount > max_amt

        ship_pin = order.respond_to?(:ship_address) ? (order.ship_address&.postal_code || order.ship_address&.zipcode) : nil
        if ship_pin.present?
          svc = integration.client.serviceability_details(pin: ship_pin)
          return false unless svc[:serviceable] && svc[:cod_serviceable]
        end

        true
      rescue StandardError
        false
      end

      private

      def simulated_successful_billing_response
        Spree::PaymentResponse.new(true, '', {}, {})
      end
    end
  end
end
