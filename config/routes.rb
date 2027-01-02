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

        get 'delhivery/packaging/specifications', to: 'delhivery_packaging#specifications'
        post 'delhivery/packaging/specifications', to: 'delhivery_packaging#create_specification'
        patch 'delhivery/packaging/specifications/:id', to: 'delhivery_packaging#update_specification'
        delete 'delhivery/packaging/specifications/:id', to: 'delhivery_packaging#destroy_specification'
        post 'delhivery/packaging/rules', to: 'delhivery_packaging#create_rule'
        patch 'delhivery/packaging/rules/:id', to: 'delhivery_packaging#update_rule'
        delete 'delhivery/packaging/rules/:id', to: 'delhivery_packaging#destroy_rule'
        post 'delhivery/packaging/impact_preview', to: 'delhivery_packaging#impact_preview'
        get 'delhivery/packaging/coverage_grouped', to: 'delhivery_packaging#coverage_grouped'
        post 'delhivery/packaging/bulk_assign', to: 'delhivery_packaging#bulk_assign'
        get 'delhivery/packaging/export_portable', to: 'delhivery_packaging#export_portable'
        post 'delhivery/packaging/import_portable', to: 'delhivery_packaging#import_portable'
      end
    end
  end
end
