# frozen_string_literal: true

class EnsureDelhiveryStockLocationsAndProfiles < ActiveRecord::Migration[7.2]
  def up
    # 1. Log warning for stock locations missing origin zipcode (do not invent a default PIN)
    missing = Spree::StockLocation.where(zipcode: [nil, '']).pluck(:id, :name)
    Rails.logger.warn("[SpreeDelhivery] StockLocations missing origin zipcode: #{missing.inspect}") if missing.any?

    # 2. Ensure each store has Delhivery integration (inactive until credentials are supplied)
    Spree::Store.all.each do |store|
      integ = store.integrations.find_or_initialize_by(type: 'SpreeDelhivery::Integration')
      integ.name = 'Delhivery' if integ.name.blank?
      if integ.new_record?
        if ENV['DELHIVERY_API_TOKEN'].present? && ENV['DELHIVERY_CLIENT_NAME'].present?
          integ.preferred_api_token = ENV['DELHIVERY_API_TOKEN']
          integ.preferred_client_name = ENV['DELHIVERY_CLIENT_NAME']
          integ.active = true
        else
          integ.active = false
        end
        integ.save!
      end
      integ.ensure_delivery_profile_and_methods! if integ.active?
    end

    # 3. Clean payment method name
    Spree::PaymentMethod::DelhiveryCod.update_all(name: 'Cash on Delivery')
  end

  def down
    # Reversible no-op
  end
end

