# frozen_string_literal: true

require 'bigdecimal'
require 'bigdecimal/util'

module Spree
  module Adjusters
    class DelhiveryCodFee < Base
      FEE_LABEL = 'COD Surcharge'
      FEE_KIND = 'cod'

      def update
        return unless order.persisted?
        # Freeze accepted COD fee once order is placed/completed
        return if order.is_a?(Spree::Order) && (order.completed_at.present? || frozen_pricing_provenance?)

        active_payments = order.payments.reset.valid.to_a
        cod_payment = active_payments.find do |p|
          p.payment_method&.type == 'Spree::PaymentMethod::DelhiveryCod'
        end

        # If an active non-COD payment session exists (e.g. Razorpay, Stripe), COD is not active
        if order.respond_to?(:payment_sessions) && order.payment_sessions.where(status: %w[pending processing]).exists?
          cod_payment = nil
        end

        existing_fees = order.fees.where(label: FEE_LABEL).to_a
        fee = existing_fees.first || order.fees.build(label: FEE_LABEL)
        # Ensure at most one COD fee exists
        existing_fees.drop(1).each(&:destroy!)

        if cod_payment
          integration = order.store&.integrations&.active&.find_by(type: 'SpreeDelhivery::Integration')
          unless integration
            fee.destroy! if fee.persisted?
            return
          end

          existing_fee_amount = fee.persisted? ? fee.amount.to_d : BigDecimal('0')
          order_total_before_cod = [order.total.to_d - existing_fee_amount, BigDecimal('0')].max
          store_credit_used = order.respond_to?(:total_applied_store_credit) ? order.total_applied_store_credit.to_d : BigDecimal('0')
          collectible_before_cod = [order_total_before_cod - store_credit_used, BigDecimal('0')].max

          # Prevent duplicated carrier COD charges when selected shipping rate already embeds carrier COD fee
          rate_already_includes_cod = order.respond_to?(:fulfillments) && order.fulfillments.any? do |f|
            rate_meta = f.selected_delivery_rate&.metadata
            rate_meta.is_a?(Hash) && rate_meta['carrier_cod_fee'].to_d.positive? &&
              integration.preferred_cod_pricing_mode == 'carrier_quote'
          end

          if rate_already_includes_cod
            fee.destroy! if fee.persisted?
            sync_uncaptured_cod_payment!(cod_payment, collectible_before_cod)
            return
          end

          result = integration.cod_pricing_calculator.calculate(
            order_total_before_cod: collectible_before_cod,
            item_total: order.item_total.to_d,
            quote_provider: SpreeDelhivery::CodPricing::QuoteProvider.new(client: nil, amount_aware: false)
          )

          record_provenance!(result)

          if result.eligible && result.customer_cod_fee > 0
            fee.kind = FEE_KIND
            fee.amount = result.customer_cod_fee
            fee.cart_id = order.id if order.is_a?(Spree::Cart) && fee.respond_to?(:cart_id=)
            fee.order_id = order.id if order.is_a?(Spree::Order) && fee.respond_to?(:order_id=)
            fee.save! if fee.changed? || fee.new_record?
          else
            fee.destroy! if fee.persisted?
          end

          sync_uncaptured_cod_payment!(cod_payment, collectible_before_cod + (result.eligible ? result.customer_cod_fee : BigDecimal('0')))
        else
          fee.destroy! if fee.persisted?
        end
      end

      private

      def frozen_pricing_provenance?
        order.respond_to?(:metadata) &&
          order.metadata.is_a?(Hash) &&
          order.metadata.dig('delhivery_cod_pricing', 'frozen') == true
      end

      def record_provenance!(result)
        return unless order.respond_to?(:metadata) && order.respond_to?(:update_column)

        meta = (order.metadata.is_a?(Hash) ? order.metadata.dup : {})
        meta['delhivery_cod_pricing'] = result.to_h.merge(
          'currency' => order.currency,
          'frozen' => false
        )
        order.update_column(:metadata, meta) if order.persisted?
      end

      def sync_uncaptured_cod_payment!(cod_payment, target_collectible)
        return unless %w[checkout pending].include?(cod_payment.status.to_s)
        return if cod_payment.amount.to_d == target_collectible.round(2)

        cod_payment.update_columns(amount: target_collectible.round(2), updated_at: Time.current)
      end
    end
  end
end
