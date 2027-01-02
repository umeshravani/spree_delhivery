# frozen_string_literal: true

Spree::Core::Engine.add_routes do
  namespace :api, defaults: { format: 'json' } do
    namespace :v3 do
      namespace :store do
        get 'delhivery/serviceability', to: 'delhivery#serviceability'
        get 'delhivery/check', to: 'delhivery#serviceability'
        get 'delhivery/estimate', to: 'delhivery#estimate'
        post 'delhivery/estimate', to: 'delhivery#estimate'
      end

      namespace :admin do
        get 'delhivery/metadata', to: 'delhivery#metadata'
        post 'delhivery/ensure_profiles', to: 'delhivery#ensure_profiles'
        post 'delhivery/rate_preview', to: 'delhivery#rate_preview'
        post 'delhivery/cod_simulate', to: 'delhivery#cod_simulate'
        post 'delhivery/qualify_cod_capability', to: 'delhivery#qualify_cod_capability'
        get 'delhivery/measurement_coverage', to: 'delhivery#measurement_coverage'
        post 'delhivery/assign_packaging', to: 'delhivery#assign_packaging'
        get 'delhivery/export_packaging_csv', to: 'delhivery#export_packaging_csv'
        post 'delhivery/import_packaging_csv', to: 'delhivery#import_packaging_csv'
        get 'delhivery/diagnostics', to: 'delhivery#diagnostics'

        get 'delhivery/packaging/specifications', to: 'delhivery_packaging#specifications'
        get 'delhivery/packaging/specifications/:id', to: 'delhivery_packaging#show_specification'
        post 'delhivery/packaging/specifications', to: 'delhivery_packaging#create_specification'
        patch 'delhivery/packaging/specifications/:id', to: 'delhivery_packaging#update_specification'
        post 'delhivery/packaging/specifications/:id/duplicate', to: 'delhivery_packaging#duplicate_specification'
        delete 'delhivery/packaging/specifications/:id', to: 'delhivery_packaging#destroy_specification'
        get 'delhivery/packaging/builder_context', to: 'delhivery_packaging#builder_context'
        post 'delhivery/packaging/rules', to: 'delhivery_packaging#create_rule'
        patch 'delhivery/packaging/rules/:id', to: 'delhivery_packaging#update_rule'
        delete 'delhivery/packaging/rules/:id', to: 'delhivery_packaging#destroy_rule'
        post 'delhivery/packaging/impact_preview', to: 'delhivery_packaging#impact_preview'
        get 'delhivery/packaging/coverage_grouped', to: 'delhivery_packaging#coverage_grouped'
        get 'delhivery/packaging/coverage_variants', to: 'delhivery_packaging#coverage_variants'
        post 'delhivery/packaging/bulk_assign', to: 'delhivery_packaging#bulk_assign'
        post 'delhivery/packaging/bulk_action', to: 'delhivery_packaging#bulk_action'
        get 'delhivery/packaging/export_portable', to: 'delhivery_packaging#export_portable'
        get 'delhivery/packaging/export_template', to: 'delhivery_packaging#export_template'
        post 'delhivery/packaging/import_portable', to: 'delhivery_packaging#import_portable'

        get 'delhivery/products/:product_id/shipping', to: 'delhivery_packaging#product_shipping'
        patch 'delhivery/products/:product_id/shipping', to: 'delhivery_packaging#update_product_shipping'
      end
    end
  end
end
