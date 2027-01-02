# frozen_string_literal: true

require 'bigdecimal'
require 'bigdecimal/util'
require_relative 'carrier_capability'

module SpreeDelhivery
  module CodPricing
    # Pure BigDecimal COD pricing engine supporting:
    # - fixed: legacy flat preferred_cod_surcharge
    # - contract_rate: flat / percentage / higher_of / flat_plus_percentage / lower_of with inclusive math
    # - carrier_quote: extensible verified quote provider with deterministic fallback
    # - merchant_absorbed: 0 customer fee while tracking estimated merchant COD cost
    class Calculator
      MODES = %w[fixed contract_rate carrier_quote merchant_absorbed].freeze
      RULES = %w[higher_of_flat_or_percentage flat_plus_percentage lower_of_flat_or_percentage].freeze
      BASES = %w[order_total_before_cod collectible_including_cod item_total].freeze
      FALLBACK_MODES = %w[contract_rate fixed reject].freeze

      ROUNDING_POLICIES = {
        'half_up' => BigDecimal::ROUND_HALF_UP,
        'ceil' => BigDecimal::ROUND_CEILING,
        'floor' => BigDecimal::ROUND_FLOOR,
        'half_even' => BigDecimal::ROUND_HALF_EVEN
      }.freeze

      Result = Struct.new(
        :mode,
        :policy_version,
        :quote_source,
        :capability_status,
        :formula_summary,
        :base_amount,
        :estimated_carrier_cod_fee,
        :handling_fee,
        :tax_amount,
        :customer_cod_fee,
        :collectible_amount,
        :eligible,
        :ineligible_reason,
        keyword_init: true
      ) do
        def to_h
          members.each_with_object({}) { |k, h| h[k] = self[k]&.is_a?(BigDecimal) ? self[k].to_s('F') : self[k] }
        end
      end

      def initialize(config)
        @config = config
      end

      def calculate(order_total_before_cod:, item_total: nil, quote_provider: nil, quote_context: {})
        base_order = to_bd(order_total_before_cod)
        base_items = item_total.nil? ? base_order : to_bd(item_total)

        mode = normalized_mode
        policy_version = (@config[:contract_version].presence || 'v1').to_s

        unless effective_date_valid?
          return Result.new(
            mode: mode,
            policy_version: policy_version,
            quote_source: 'effective_window_check',
            capability_status: 'unavailable_cod_pricing',
            formula_summary: 'Contract outside effective date window',
            base_amount: base_order,
            estimated_carrier_cod_fee: BigDecimal('0'),
            handling_fee: BigDecimal('0'),
            tax_amount: BigDecimal('0'),
            customer_cod_fee: BigDecimal('0'),
            collectible_amount: base_order,
            eligible: false,
            ineligible_reason: 'COD contract is outside its configured effective date window'
          )
        end

        unless eligible_for_amount?(base_order)
          return Result.new(
            mode: mode,
            policy_version: policy_version,
            quote_source: 'eligibility_check',
            capability_status: 'unavailable_cod_pricing',
            formula_summary: eligibility_error(base_order),
            base_amount: base_order,
            estimated_carrier_cod_fee: BigDecimal('0'),
            handling_fee: BigDecimal('0'),
            tax_amount: BigDecimal('0'),
            customer_cod_fee: BigDecimal('0'),
            collectible_amount: base_order,
            eligible: false,
            ineligible_reason: eligibility_error(base_order)
          )
        end

        case mode
        when 'merchant_absorbed'
          carrier_fee, = compute_contract_fee(base_order: base_order, base_items: base_items)
          Result.new(
            mode: mode,
            policy_version: policy_version,
            quote_source: 'merchant_absorbed',
            base_amount: base_order,
            estimated_carrier_cod_fee: carrier_fee,
            handling_fee: BigDecimal('0'),
            tax_amount: BigDecimal('0'),
            customer_cod_fee: BigDecimal('0'),
            collectible_amount: base_order,
            eligible: true
          )
        when 'fixed'
          fixed_fee = [to_bd(@config[:cod_surcharge]), BigDecimal('0')].max.round(2)
          build_taxed_result(
            mode: mode,
            policy_version: policy_version,
            quote_source: 'fixed_surcharge',
            base_order: base_order,
            carrier_fee: fixed_fee,
            handling_fee: BigDecimal('0')
          )
        when 'contract_rate'
          carrier_fee, = compute_contract_fee(base_order: base_order, base_items: base_items)
          handling = [to_bd(@config[:handling_fee]), BigDecimal('0')].max.round(2)
          build_taxed_result(
            mode: mode,
            policy_version: policy_version,
            quote_source: 'merchant_contract_rate',
            base_order: base_order,
            carrier_fee: carrier_fee,
            handling_fee: handling
          )
        when 'carrier_quote'
          compute_carrier_quote_result(
            policy_version: policy_version,
            base_order: base_order,
            base_items: base_items,
            quote_provider: quote_provider,
            quote_context: quote_context
          )
        end
      end

      private

      def normalized_mode
        m = @config[:mode].to_s
        MODES.include?(m) ? m : 'fixed'
      end

      def compute_carrier_quote_result(policy_version:, base_order:, base_items:, quote_provider:, quote_context:)
        if quote_provider&.amount_aware_supported?
          quoted = quote_provider.fetch_cod_fee(base_order: base_order, context: quote_context)
          if quoted
            handling = [to_bd(@config[:handling_fee]), BigDecimal('0')].max.round(2)
            return build_taxed_result(
              mode: 'carrier_quote',
              policy_version: policy_version,
              quote_source: 'verified_carrier_quote',
              base_order: base_order,
              carrier_fee: to_bd(quoted).round(2),
              handling_fee: handling
            )
          end
        end

        fallback = @config[:quote_fallback_mode].to_s
        fallback = 'contract_rate' unless FALLBACK_MODES.include?(fallback)

        case fallback
        when 'reject'
          Result.new(
            mode: 'carrier_quote',
            policy_version: policy_version,
            quote_source: 'quote_unavailable',
            base_amount: base_order,
            estimated_carrier_cod_fee: BigDecimal('0'),
            handling_fee: BigDecimal('0'),
            tax_amount: BigDecimal('0'),
            customer_cod_fee: BigDecimal('0'),
            collectible_amount: base_order,
            eligible: false,
            ineligible_reason: 'Live COD quote unavailable'
          )
        when 'fixed'
          fixed_fee = [to_bd(@config[:cod_surcharge]), BigDecimal('0')].max.round(2)
          build_taxed_result(
            mode: 'carrier_quote',
            policy_version: policy_version,
            quote_source: 'fallback_fixed_surcharge',
            base_order: base_order,
            carrier_fee: fixed_fee,
            handling_fee: BigDecimal('0')
          )
        else
          carrier_fee, = compute_contract_fee(base_order: base_order, base_items: base_items)
          handling = [to_bd(@config[:handling_fee]), BigDecimal('0')].max.round(2)
          build_taxed_result(
            mode: 'carrier_quote',
            policy_version: policy_version,
            quote_source: 'fallback_contract_rate',
            base_order: base_order,
            carrier_fee: carrier_fee,
            handling_fee: handling
          )
        end
      end

      def compute_contract_fee(base_order:, base_items:)
        flat = [to_bd(@config[:min_flat_fee]), BigDecimal('0')].max
        pct_rate = [to_bd(@config[:percentage_rate]), BigDecimal('0')].max / BigDecimal('100')
        rule = @config[:calculation_rule].to_s
        rule = 'higher_of_flat_or_percentage' unless RULES.include?(rule)
        pct_base = @config[:percentage_base].to_s
        pct_base = 'order_total_before_cod' unless BASES.include?(pct_base)

        if pct_rate >= BigDecimal('1')
          raise ArgumentError, 'COD percentage rate must be less than 100%'
        end

        base_for_pct = pct_base == 'item_total' ? base_items : base_order

        if pct_base == 'collectible_including_cod' && pct_rate > 0
          # Solve F = r * (B + F)  =>  F = (r * B) / (1 - r)
          # Solve F = flat + r * (B + F) => F = (flat + r * B) / (1 - r)
          denom = BigDecimal('1') - pct_rate
          pct_only = ((pct_rate * base_for_pct) / denom).round(2)
          combined = ((flat + pct_rate * base_for_pct) / denom).round(2)
          fee = case rule
                when 'flat_plus_percentage' then combined
                when 'lower_of_flat_or_percentage' then [flat, pct_only].min.round(2)
                else [flat, pct_only].max.round(2)
                end
        else
          pct_only = (pct_rate * base_for_pct).round(2)
          fee = case rule
                when 'flat_plus_percentage' then (flat + pct_only).round(2)
                when 'lower_of_flat_or_percentage' then [flat, pct_only].min.round(2)
                else [flat, pct_only].max.round(2)
                end
        end

        [fee, pct_only]
      end

      def build_taxed_result(mode:, policy_version:, quote_source:, base_order:, carrier_fee:, handling_fee:)
        rmode = rounding_mode
        pre_tax_fee = (carrier_fee + handling_fee).round(2, rmode)
        tax_inclusive = @config[:tax_inclusive] != false
        tax_rate = [to_bd(@config[:tax_rate_percent]), BigDecimal('0')].max

        tax_amount = if !tax_inclusive && tax_rate > 0 && pre_tax_fee > 0
                       (pre_tax_fee * tax_rate / BigDecimal('100')).round(2, rmode)
                     else
                       BigDecimal('0')
                     end

        customer_fee = (pre_tax_fee + tax_amount).round(2, rmode)
        cap = SpreeDelhivery::CodPricing::CarrierCapability.classify(
          mode: mode,
          amount_aware_verified: quote_source.to_s == 'verified_carrier_quote',
          quote_source: quote_source,
          eligible: true
        )
        formula = "#{quote_source} (carrier=#{carrier_fee.to_s('F')}, handling=#{handling_fee.to_s('F')}, tax=#{tax_amount.to_s('F')}, inclusive=#{tax_inclusive})"

        Result.new(
          mode: mode,
          policy_version: policy_version,
          quote_source: quote_source,
          capability_status: cap,
          formula_summary: formula,
          base_amount: base_order.round(2, rmode),
          estimated_carrier_cod_fee: carrier_fee.round(2, rmode),
          handling_fee: handling_fee.round(2, rmode),
          tax_amount: tax_amount,
          customer_cod_fee: customer_fee,
          collectible_amount: (base_order + customer_fee).round(2, rmode),
          eligible: true
        )
      end

      def rounding_mode
        ROUNDING_POLICIES[@config[:rounding_policy].to_s] || BigDecimal::ROUND_HALF_UP
      end

      def effective_date_valid?
        now = @config[:now] || Time.current
        if @config[:effective_from].present?
          from_t = Time.parse(@config[:effective_from].to_s) rescue nil
          return false if from_t && now < from_t
        end
        if @config[:effective_to].present?
          to_t = Time.parse(@config[:effective_to].to_s) rescue nil
          return false if to_t && now > to_t
        end
        true
      end

      def eligible_for_amount?(base_order)
        min_amt = to_bd(@config[:min_order_amount])
        max_amt = to_bd(@config[:max_collectible_amount])
        return false if min_amt > 0 && base_order < min_amt
        return false if max_amt > 0 && base_order > max_amt

        true
      end

      def eligibility_error(base_order)
        min_amt = to_bd(@config[:min_order_amount])
        max_amt = to_bd(@config[:max_collectible_amount])
        return "Order total #{base_order.to_s('F')} is below minimum COD amount #{min_amt.to_s('F')}" if min_amt > 0 && base_order < min_amt

        "Order total #{base_order.to_s('F')} exceeds maximum COD amount #{max_amt.to_s('F')}"
      end

      def to_bd(val)
        return BigDecimal('0') if val.nil? || val.to_s.strip.empty?

        BigDecimal(val.to_s)
      end
    end
  end
end
