import { defineDashboardPlugin } from '@spree/dashboard-core'
import { ProductDelhiveryShippingCard } from './components/ProductDelhiveryShippingCard'
import { DelhiverySettingsPage } from './pages/DelhiverySettingsPage'

defineDashboardPlugin({
  settingsNavGroups: [
    {
      key: 'integrations',
      label: 'Integrations',
      position: 500,
    },
  ],
  settingsNav: [
    {
      key: 'delhivery',
      label: 'Delhivery',
      path: '/integrations/delhivery',
      group: 'integrations',
      position: 100,
      subject: 'integration',
    },
  ],
  routes: [
    {
      key: 'delhivery-settings',
      path: '/settings/integrations/delhivery',
      component: DelhiverySettingsPage,
      subject: 'integration',
    },
  ],
  slots: {
    'product.form_sidebar': [
      {
        id: 'spree-delhivery-product-shipping',
        component: ProductDelhiveryShippingCard as never,
        position: 280,
      },
    ],
  },
})

export { DelhiverySettingsPage, ProductDelhiveryShippingCard }
export { sanitizeDelhiveryPreferencesForSave } from './hooks/use-delhivery'
