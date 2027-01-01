# frozen_string_literal: true

require 'bigdecimal'
require 'bigdecimal/util'

module SpreeDelhivery
  module Reconciliation
    # Financial provenance and loss-prevention analyzer compatible with P2 COD remittance.
    # Never auto-captures COD payments based on elapsed days or treats delivery as settlement.
    class ProvenanceReport
      def self.analyze_order(order, actual_carrier_invoice_amount: nil, actual_carrier_cod_charge: nil, wallet_deduction: nil, remittance_amount: nil)
        meta = order.respond_to?(:metadata) && order.metadata.is_a?(Hash) ? order.metadata : {}
        rate_snap = meta['delhivery_rate_snapshot'].is_a?(Hash) ? meta['delhivery_rate_snapshot'] : {}
        cod_snap = meta['delhivery_cod_pricing'].is_a?(Hash) ? meta['delhivery_cod_pricing'] : {}

        estimated_carrier_cost = to_bd(rate_snap['estimated_carrier_cost'] || rate_snap['total_amount'])
        customer_shipping_charge = to_bd(order.respond_to?(:delivery_total) ? order.delivery_total : rate_snap['customer_shipping_charge'])
        customer_cod_surcharge = to_bd(cod_snap['customer_cod_fee'])
        actual_invoice = to_bd(actual_carrier_invoice_amount)
        actual_cod = to_bd(actual_carrier_cod_charge)
        wallet_ded = to_bd(wallet_deduction)
        remittance = to_bd(remittance_amount)

        customer_logistics_paid = customer_shipping_charge + customer_cod_surcharge
        comparison_cost = actual_invoice.positive? ? actual_invoice : estimated_carrier_cost
        shipping_variance = (customer_logistics_paid - comparison_cost).round(2)
        merchant_subsidy = shipping_variance.negative? ? shipping_variance.abs : BigDecimal('0')

        {
          order_number: order.respond_to?(:number) ? order.number : nil,
          currency: order.respond_to?(:currency) ? order.currency : 'INR',
          estimated_carrier_cost: estimated_carrier_cost.round(2).to_s('F'),
          customer_shipping_charge: customer_shipping_charge.round(2).to_s('F'),
          customer_cod_surcharge: customer_cod_surcharge.round(2).to_s('F'),
          customer_logistics_paid: customer_logistics_paid.round(2).to_s('F'),
          actual_carrier_invoice_amount: actual_invoice.round(2).to_s('F'),
          actual_carrier_cod_charge: actual_cod.round(2).to_s('F'),
          wallet_deduction: wallet_ded.round(2).to_s('F'),
          remittance_amount: remittance.round(2).to_s('F'),
          merchant_shipping_subsidy: merchant_subsidy.round(2).to_s('F'),
          shipping_variance: shipping_variance.to_s('F'),
          undercharged: shipping_variance.negative?
        }
      end

      def self.to_bd(val)
        return BigDecimal('0') if val.nil? || val.to_s.strip.empty?

        BigDecimal(val.to_s)
      rescue ArgumentError
        BigDecimal('0')
      end
    end
  end
end
