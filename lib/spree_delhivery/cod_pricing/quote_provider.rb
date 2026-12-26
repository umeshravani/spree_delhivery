# frozen_string_literal: true

module SpreeDelhivery
  module CodPricing
    # Extensible COD quote provider interface.
    # Delhivery's documented B2C /api/kinko/v1/invoice/charges.json endpoint does not
    # expose an explicit COD collectible amount parameter, so live amount-aware quoting
    # is disabled by default unless a verified amount-aware adapter is explicitly injected.
    class QuoteProvider
      DEFAULT_TTL_SECONDS = 300
      MAX_RETRIES = 1

      def initialize(client: nil, amount_aware: false, ttl_seconds: DEFAULT_TTL_SECONDS)
        @client = client
        @amount_aware = amount_aware
        @ttl_seconds = ttl_seconds
        @cache = {}
      end

      def amount_aware_supported?
        @amount_aware == true && !@client.nil?
      end

      def fetch_cod_fee(base_order:, context: {})
        return nil unless amount_aware_supported?

        key = [base_order.to_s('F'), context[:origin_pin], context[:destination_pin], context[:mode]].join(':')
        cached = @cache[key]
        if cached && cached[:expires_at] > Time.now
          return cached[:fee]
        end

        attempts = 0
        begin
          attempts += 1
          fee = @client.calculate_cod_fee(amount: base_order, **context)
          return nil if fee.nil?

          @cache[key] = { fee: BigDecimal(fee.to_s), expires_at: Time.now + @ttl_seconds }
          @cache[key][:fee]
        rescue StandardError
          retry if attempts <= MAX_RETRIES
          nil
        end
      end
    end
  end
end
