import { PageHeader } from '@spree/dashboard-core'
import {
  Alert,
  AlertDescription,
  AlertTitle,
  Button,
  Skeleton,
  Tabs,
  TabsContent,
  TabsList,
  TabsTrigger,
} from '@spree/dashboard-ui'
import { useEffect, useState } from 'react'
import { AdvancedSection } from '../components/AdvancedSection'
import { CodPricingSection } from '../components/CodPricingSection'
import { ConnectionSection } from '../components/ConnectionSection'
import { OverviewSection } from '../components/OverviewSection'
import { PackagingProfilesSection } from '../components/PackagingProfilesSection'
import { ShippingRatesSection } from '../components/ShippingRatesSection'
import {
  useDelhiveryDiagnostics,
  useDelhiveryIntegration,
  useDelhiveryMeasurementCoverage,
  useDelhiveryMetadata,
  useEnsureDelhiveryProfiles,
  useSaveDelhiveryIntegration,
  useTestDelhiveryConnection,
} from '../hooks/use-delhivery'

export function DelhiverySettingsPage() {
  const [activeTab, setActiveTab] = useState('overview')
  const [packagingFilter, setPackagingFilter] = useState('all')
  const [packagingSearch, setPackagingSearch] = useState('')
  const [profileMessage, setProfileMessage] = useState<string | null>(null)
  const [saveMessage, setSaveMessage] = useState<string | null>(null)
  const [saveError, setSaveError] = useState<string | null>(null)

  const integrationQuery = useDelhiveryIntegration()
  const integration = integrationQuery.data ?? null

  const [active, setActive] = useState(false)
  const [preferences, setPreferences] = useState<Record<string, unknown>>({})

  useEffect(() => {
    if (integration) {
      setActive(Boolean(integration.active))
      setPreferences({ ...(integration.preferences as Record<string, unknown>) })
    }
  }, [integration])

  const metadataQuery = useDelhiveryMetadata(!integrationQuery.isLoading)
  const coverageQuery = useDelhiveryMeasurementCoverage(packagingFilter, packagingSearch)
  const diagnosticsQuery = useDelhiveryDiagnostics()

  const saveMutation = useSaveDelhiveryIntegration()
  const testMutation = useTestDelhiveryConnection()
  const ensureMutation = useEnsureDelhiveryProfiles()

  function handlePrefChange(key: string, value: unknown) {
    setPreferences((prev) => ({ ...prev, [key]: value }))
  }

  async function handleSave() {
    setSaveError(null)
    setSaveMessage(null)
    try {
      await saveMutation.mutateAsync({
        integration,
        active,
        preferences,
      })
      setSaveMessage('Delhivery settings saved successfully.')
    } catch (err) {
      setSaveError(err instanceof Error ? err.message : 'Failed to save Delhivery settings.')
    }
  }

  async function handleEnsureProfiles() {
    setProfileMessage(null)
    try {
      const res = await ensureMutation.mutateAsync()
      setProfileMessage(
        `Delhivery profile '${res.delhivery_info.profile_name}' verified (${res.delhivery_info.methods.join(', ')}).`,
      )
    } catch (err) {
      setProfileMessage(err instanceof Error ? err.message : 'Failed to provision Delhivery profiles.')
    }
  }

  if (integrationQuery.isLoading) {
    return (
      <div className="flex flex-col gap-4">
        <Skeleton className="h-10 w-64" />
        <Skeleton className="h-96 w-full" />
      </div>
    )
  }

  return (
    <div className="flex flex-col gap-6">
      <PageHeader
        title="Delhivery Shipping & COD"
        description="Configure Delhivery One credentials, Surface/Express shipping rates, COD pricing, packaging profiles, and live carrier rate previews."
        actions={
          <Button type="button" disabled={saveMutation.isPending} onClick={handleSave}>
            {saveMutation.isPending ? 'Saving...' : 'Save Settings'}
          </Button>
        }
      />

      {saveError && (
        <Alert variant="destructive">
          <AlertTitle>Unable to Save Settings</AlertTitle>
          <AlertDescription>{saveError}</AlertDescription>
        </Alert>
      )}

      {saveMessage && (
        <Alert>
          <AlertTitle>Saved</AlertTitle>
          <AlertDescription>{saveMessage}</AlertDescription>
        </Alert>
      )}

      <Tabs value={activeTab} onValueChange={setActiveTab} className="flex flex-col gap-6">
        <TabsList className="flex flex-wrap justify-start">
          <TabsTrigger value="overview">Overview</TabsTrigger>
          <TabsTrigger value="connection">Connection</TabsTrigger>
          <TabsTrigger value="shipping">Shipping & Rates</TabsTrigger>
          <TabsTrigger value="cod">COD Pricing</TabsTrigger>
          <TabsTrigger value="packaging">Packaging Profiles</TabsTrigger>
          <TabsTrigger value="advanced">Advanced</TabsTrigger>
        </TabsList>

        <TabsContent value="overview">
          <OverviewSection
            configured={Boolean(integration)}
            active={active}
            testMode={Boolean(preferences.test_mode)}
            metadata={metadataQuery.data}
            coverage={coverageQuery.data}
            diagnostics={diagnosticsQuery.data}
            ensuringProfiles={ensureMutation.isPending}
            profileMessage={profileMessage}
            onEnsureProfiles={handleEnsureProfiles}
            onNavigateTab={setActiveTab}
          />
        </TabsContent>

        <TabsContent value="connection">
          <ConnectionSection
            configured={Boolean(integration)}
            active={active}
            preferences={preferences}
            metadata={metadataQuery.data}
            testing={testMutation.isPending}
            testResult={testMutation.data}
            onActiveChange={setActive}
            onPrefChange={handlePrefChange}
            onTestConnection={() => {
              if (integration) testMutation.mutate(integration.id)
            }}
          />
        </TabsContent>

        <TabsContent value="shipping">
          <ShippingRatesSection
            configured={Boolean(integration)}
            preferences={preferences}
            stockLocations={coverageQuery.data?.stock_locations ?? []}
            variants={coverageQuery.data?.variants ?? []}
            onPrefChange={handlePrefChange}
          />
        </TabsContent>

        <TabsContent value="cod">
          <CodPricingSection preferences={preferences} onPrefChange={handlePrefChange} />
        </TabsContent>

        <TabsContent value="packaging">
          <PackagingProfilesSection
            coverage={coverageQuery.data}
            filter={packagingFilter}
            searchQuery={packagingSearch}
            onFilterChange={setPackagingFilter}
            onSearchChange={setPackagingSearch}
          />
        </TabsContent>

        <TabsContent value="advanced">
          <AdvancedSection preferences={preferences} onPrefChange={handlePrefChange} />
        </TabsContent>
      </Tabs>
    </div>
  )
}
