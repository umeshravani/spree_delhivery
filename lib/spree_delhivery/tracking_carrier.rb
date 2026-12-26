# frozen_string_literal: true

require 'erb'

module SpreeDelhivery
  # Registers Delhivery in Spree's native tracking carrier registry (`Spree.tracking_carriers`)
  # when running on Spree versions that provide it (Spree 6.1+), while remaining a safe
  # feature-gated no-op on older Spree 6.0.x releases.
  module TrackingCarrier
    CARRIER_SLUG = 'delhivery'
    CARRIER_NAME = 'Delhivery'
    TRACKING_URL_TEMPLATE = 'https://www.delhivery.com/track/package/:tracking'

    module_function

    def registry_supported?
      defined?(Spree) && Spree.respond_to?(:tracking_carriers) && Spree.tracking_carriers.is_a?(Hash)
    end

    def register!
      return false unless registry_supported?

      desired = { name: CARRIER_NAME, url: TRACKING_URL_TEMPLATE }
      Spree.tracking_carriers[CARRIER_SLUG] = desired unless Spree.tracking_carriers[CARRIER_SLUG] == desired
      true
    end

    def tracking_url_for(tracking_number)
      tracking = tracking_number.to_s.strip
      return if tracking.empty?

      "https://www.delhivery.com/track/package/#{ERB::Util.url_encode(tracking)}"
    end
  end
end
