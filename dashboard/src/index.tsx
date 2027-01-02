import { defineDashboardPlugin } from '@spree/dashboard-core'
import { DelhiverySettingsPage } from './pages/DelhiverySettingsPage'

defineDashboardPlugin({
  settingsNav: {
    addGroups: [
      {
        key: 'integrations',
        label: 'Integrations',
        position: 500,
      },
    ],
    add: [
      {
        key: 'delhivery',
        label: 'Delhivery',
        path: '/integrations/delhivery',
        group: 'integrations',
        position: 100,
        subject: 'integration',
      },
    ],
  },
  routes: [
    {
      key: 'delhivery-settings',
      path: '/settings/integrations/delhivery',
      component: DelhiverySettingsPage,
      subject: 'integration',
    },
  ],
})

export { DelhiverySettingsPage }
export { sanitizeDelhiveryPreferencesForSave } from './hooks/use-delhivery'
