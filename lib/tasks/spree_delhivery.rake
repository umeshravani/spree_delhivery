# frozen_string_literal: true

namespace :spree_delhivery do
  desc 'Verify live Delhivery Surface/Express Pre-paid and COD quotes (read-only, no shipment booking)'
  task verify_live_quote: :environment do
    store = if ENV['TARGET_STORE_ID'].present?
              Spree::Store.find_by_param!(ENV['TARGET_STORE_ID'])
            elsif ENV['STORE_CODE'].present?
              Spree::Store.find_by!(code: ENV['STORE_CODE'])
            else
              Spree::Store.default || raise('No Spree::Store found. Set STORE_CODE or TARGET_STORE_ID.')
            end
    integration = SpreeDelhivery::Integration.active.find_by(store: store)
    abort "No active SpreeDelhivery::Integration found for store '#{store.code}'." if integration.nil?

    verifier = SpreeDelhivery::LiveQuoteVerifier.new(integration: integration)
    result = verifier.verify(
      origin_pin: ENV.fetch('ORIGIN_PIN', SpreeDelhivery::LiveQuoteVerifier::DEFAULT_BENCHMARK[:origin_pin]),
      destination_pin: ENV.fetch('DEST_PIN', SpreeDelhivery::LiveQuoteVerifier::DEFAULT_BENCHMARK[:destination_pin]),
      actual_weight_grams: ENV.fetch('WEIGHT_GRAMS', SpreeDelhivery::LiveQuoteVerifier::DEFAULT_BENCHMARK[:actual_weight_grams]).to_i,
      length_cm: ENV.fetch('LENGTH_CM', SpreeDelhivery::LiveQuoteVerifier::DEFAULT_BENCHMARK[:length_cm]).to_i,
      breadth_cm: ENV.fetch('BREADTH_CM', SpreeDelhivery::LiveQuoteVerifier::DEFAULT_BENCHMARK[:breadth_cm]).to_i,
      height_cm: ENV.fetch('HEIGHT_CM', SpreeDelhivery::LiveQuoteVerifier::DEFAULT_BENCHMARK[:height_cm]).to_i,
      cod_order_amount: ENV.fetch('COD_AMOUNT', SpreeDelhivery::LiveQuoteVerifier::DEFAULT_BENCHMARK[:cod_order_amount]).to_f
    )

    puts JSON.pretty_generate(result)
  end
end
