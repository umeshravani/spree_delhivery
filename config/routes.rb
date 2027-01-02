# frozen_string_literal: true

Spree::Core::Engine.add_routes do
  namespace :api, defaults: { format: 'json' } do
    namespace :v3 do
      namespace :store do
        get 'delhivery/serviceability', to: 'delhivery#serviceability'
        get 'delhivery/check', to: 'delhivery#serviceability'
      end

      namespace :admin do
        get 'delhivery/metadata', to: 'delhivery#metadata'
        post 'delhivery/ensure_profiles', to: 'delhivery#ensure_profiles'
        post 'delhivery/rate_preview', to: 'delhivery#rate_preview'
        get 'delhivery/measurement_coverage', to: 'delhivery#measurement_coverage'
        post 'delhivery/assign_packaging', to: 'delhivery#assign_packaging'
        get 'delhivery/export_packaging_csv', to: 'delhivery#export_packaging_csv'
        post 'delhivery/import_packaging_csv', to: 'delhivery#import_packaging_csv'
        get 'delhivery/diagnostics', to: 'delhivery#diagnostics'
      end
    end
  end
end
