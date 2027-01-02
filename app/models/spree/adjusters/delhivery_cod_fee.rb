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
        cod_payments = active_payments.select do |p|
          p.payment_method&.type == 'Spree::PaymentMethod::DelhiveryCod'
        end

        # If an active non-COD payment session exists (e.g. Razorpay, Stripe), COD is not active
        if order.respond_to?(:payment_sessions) && order.payment_sessions.where(status: %w[pending processing completed]).exists?
          cod_payments = []
        end

        existing_fees = order.fees.where(label: FEE_LABEL).to_a
        fee = existing_fees.first || order.fees.build(label: FEE_LABEL)
        existing_fees.drop(1).each(&:destroy!)

        if cod_payments.any?
          integration = order.store&.integrations&.active&.find_by(type: 'SpreeDelhivery::Integration')
          unless integration
            fee.destroy! if fee.persisted?
            return
          end

          existing_fee_amount = fee.persisted? ? fee.amount.to_d : BigDecimal('0')
          order_total_before_cod = [order.total.to_d - existing_fee_amount, BigDecimal('0')].max
          prepaid_credits = paid_non_cod_amount(active_payments, order)
          collectible_before_cod = [order_total_before_cod - prepaid_credits, BigDecimal('0')].max

          # Prevent duplicated carrier COD charges only when amount-aware carrier_quote mode already embedded carrier COD
          rate_already_includes_cod = integration.preferred_cod_pricing_mode == 'carrier_quote' &&
                                      integration.amount_aware_carrier_quote? &&
                                      order.respond_to?(:fulfillments) && order.fulfillments.any? do |f|
                                        rate_meta = f.selected_delivery_rate&.metadata
                                        rate_meta.is_a?(Hash) && rate_meta['carrier_cod_fee'].to_d.positive?
                                      end

          if rate_already_includes_cod
            fee.destroy! if fee.persisted?
            sync_uncaptured_cod_payments!(cod_payments, collectible_before_cod)
            return
          end

          if item_disallows_cod?(order)
            fee.destroy! if fee.persisted?
            mark_uncaptured_cod_payments_ineligible!(cod_payments, 'Cash on Delivery is not eligible for one or more items in your cart')
            return
          end

          result = integration.cod_pricing_calculator.calculate(
            order_total_before_cod: collectible_before_cod,
            item_total: order.item_total.to_d,
            quote_provider: SpreeDelhivery::CodPricing::QuoteProvider.new(client: nil, amount_aware: false)
          )

          record_provenance!(result)

          if !result.eligible
            fee.destroy! if fee.persisted?
            mark_uncaptured_cod_payments_ineligible!(cod_payments, result.ineligible_reason)
            return
          end

          if result.customer_cod_fee.positive?
            fee.kind = FEE_KIND
            fee.amount = result.customer_cod_fee
            fee.cart_id = order.id if order.is_a?(Spree::Cart) && fee.respond_to?(:cart_id=)
            fee.order_id = order.id if order.is_a?(Spree::Order) && fee.respond_to?(:order_id=)
            fee.save! if fee.changed? || fee.new_record?
          else
            fee.destroy! if fee.persisted?
          end

          sync_uncaptured_cod_payments!(cod_payments, collectible_before_cod + result.customer_cod_fee)
        else
          fee.destroy! if fee.persisted?
        end
      end

      private

      def paid_non_cod_amount(active_payments, order)
        non_cod_paid = active_payments.sum do |p|
          next BigDecimal('0') if p.payment_method&.type == 'Spree::PaymentMethod::DelhiveryCod'
          %w[completed paid captured].include?(p.status.to_s) ? p.amount.to_d : BigDecimal('0')
        end
        store_credit = order.respond_to?(:total_applied_store_credit) ? order.total_applied_store_credit.to_d : BigDecimal('0')
        gift_card = order.respond_to?(:gift_card_total) ? order.gift_card_total.to_d : BigDecimal('0')
        non_cod_paid + store_credit + gift_card
      end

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
        meta['delhivery_cod_ineligible'] = result.eligible ? nil : result.ineligible_reason
        order.update_column(:metadata, meta.compact) if order.persisted?
      end

      def item_disallows_cod?(order)
        return false unless order.respond_to?(:line_items)

        order.line_items.any? do |li|
          v = li.variant
          next false unless v

          vm = v.metadata.is_a?(Hash) ? v.metadata : {}
          pm = v.product&.metadata.is_a?(Hash) ? v.product.metadata : {}
          v_ship = (vm['delhivery_shipping_defaults'] || {}).stringify_keys
          p_ship = (pm['delhivery_shipping_defaults'] || {}).stringify_keys

          v_elig = v_ship['cod_eligibility'].presence || 'inherit'
          effective = v_elig == 'inherit' ? (p_ship['cod_eligibility'].presence || 'inherit') : v_elig
          effective == 'disallow'
        end
      end

      def mark_uncaptured_cod_payments_ineligible!(cod_payments, _reason)
        cod_payments.each do |p|
          next unless %w[checkout pending].include?(p.status.to_s)

          p.update_columns(status: 'invalid', updated_at: Time.current)
        end
      end

      def sync_uncaptured_cod_payments!(cod_payments, target_collectible)
        uncaptured = cod_payments.select { |p| %w[checkout pending].include?(p.status.to_s) }
        return if uncaptured.empty?

        # Reconcile uncaptured COD payments while never mutating completed/captured payments
        captured_cod = cod_payments.sum { |p| %w[completed paid captured].include?(p.status.to_s) ? p.amount.to_d : BigDecimal('0') }
        remaining = [target_collectible.round(2) - captured_cod, BigDecimal('0')].max

        primary = uncaptured.first
        primary.update_columns(amount: remaining, updated_at: Time.current) if primary.amount.to_d != remaining
        uncaptured.drop(1).each do |extra|
          extra.update_columns(amount: BigDecimal('0'), updated_at: Time.current) if extra.amount.to_d != BigDecimal('0')
        end
      end
    end
  end
end
