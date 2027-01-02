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
import { useEffect, useMemo, useState } from 'react'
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
  const [packagingSubTab, setPackagingSubTab] = useState<'specs' | 'library' | 'rules' | 'coverage'>('specs')
  const [packagingFilter, setPackagingFilter] = useState('all')
  const [packagingSearch, setPackagingSearch] = useState('')
  const [profileMessage, setProfileMessage] = useState<string | null>(null)
  const [saveMessage, setSaveMessage] = useState<string | null>(null)
  const [saveError, setSaveError] = useState<string | null>(null)
  const [pendingTab, setPendingTab] = useState<string | null>(null)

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

  const isDirty = useMemo(() => {
    if (!integration) {
      return active || Object.values(preferences).some((v) => v !== '' && v !== null && v !== undefined && v !== false)
    }
    if (Boolean(integration.active) !== active) return true
    const orig = (integration.preferences ?? {}) as Record<string, unknown>
    const allKeys = new Set([...Object.keys(orig), ...Object.keys(preferences)])
    for (const k of allKeys) {
      if (JSON.stringify(orig[k] ?? null) !== JSON.stringify(preferences[k] ?? null)) {
        return true
      }
    }
    return false
  }, [integration, active, preferences])

  const metadataQuery = useDelhiveryMetadata(!integrationQuery.isLoading)
  const coverageQuery = useDelhiveryMeasurementCoverage(packagingFilter, packagingSearch)
  const diagnosticsQuery = useDelhiveryDiagnostics()

  const saveMutation = useSaveDelhiveryIntegration()
  const testMutation = useTestDelhiveryConnection()
  const ensureMutation = useEnsureDelhiveryProfiles()

  function handlePrefChange(key: string, value: unknown) {
    setSaveMessage(null)
    setPreferences((prev) => ({ ...prev, [key]: value }))
  }

  function handleDiscardChanges() {
    if (integration) {
      setActive(Boolean(integration.active))
      setPreferences({ ...(integration.preferences as Record<string, unknown>) })
    } else {
      setActive(false)
      setPreferences({})
    }
    setPendingTab(null)
    setSaveError(null)
  }

  function handleTabChange(nextTab: string) {
    const settingsTabs = new Set(['connection', 'shipping', 'cod', 'advanced'])
    if (isDirty && settingsTabs.has(activeTab) && nextTab !== activeTab) {
      setPendingTab(nextTab)
      return
    }
    setPendingTab(null)
    setActiveTab(nextTab)
  }

  function handleNavigateToCoverage(filterValue: string) {
    setPackagingFilter(filterValue)
    setPackagingSubTab('coverage')
    setActiveTab('packaging')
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
      setSaveMessage('Delhivery settings saved.')
      if (pendingTab) {
        setActiveTab(pendingTab)
        setPendingTab(null)
      }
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

  const showSaveAction = isDirty && activeTab !== 'packaging'

  return (
    <div className="flex flex-col gap-6">
      <PageHeader
        title="Delhivery"
        description="Carrier connection, Surface & Express rates, COD pricing, reusable shipping specifications, and diagnostics."
        actions={
          showSaveAction ? (
            <div className="flex items-center gap-2">
              <Button type="button" variant="outline" size="sm" onClick={handleDiscardChanges}>
                Discard
              </Button>
              <Button type="button" size="sm" disabled={saveMutation.isPending} onClick={handleSave}>
                {saveMutation.isPending ? 'Saving...' : 'Save Settings'}
              </Button>
            </div>
          ) : undefined
        }
      />

      {pendingTab && isDirty && (
        <Alert>
          <AlertTitle>Unsaved Settings Changes</AlertTitle>
          <AlertDescription className="flex flex-wrap items-center justify-between gap-2">
            <span>You have unsaved integration changes. Save or discard before switching sections.</span>
            <div className="flex gap-2">
              <Button
                type="button"
                variant="outline"
                size="sm"
                onClick={() => {
                  const dest = pendingTab
                  handleDiscardChanges()
                  setActiveTab(dest)
                }}
              >
                Discard &amp; Switch
              </Button>
              <Button type="button" size="sm" disabled={saveMutation.isPending} onClick={handleSave}>
                Save &amp; Switch
              </Button>
            </div>
          </AlertDescription>
        </Alert>
      )}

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

      <Tabs value={activeTab} onValueChange={handleTabChange} className="flex flex-col gap-6">
        <TabsList className="flex flex-wrap justify-start">
          <TabsTrigger value="overview">Overview</TabsTrigger>
          <TabsTrigger value="connection">Connection</TabsTrigger>
          <TabsTrigger value="shipping">Shipping &amp; Rates</TabsTrigger>
          <TabsTrigger value="cod">COD Pricing</TabsTrigger>
          <TabsTrigger value="packaging">Packaging</TabsTrigger>
          <TabsTrigger value="advanced">Diagnostics &amp; Advanced</TabsTrigger>
        </TabsList>

        <TabsContent value="overview">
          <OverviewSection
            configured={Boolean(integration)}
            active={active}
            testMode={Boolean(preferences.test_mode)}
            preferences={preferences}
            metadata={metadataQuery.data}
            coverage={coverageQuery.data}
            diagnostics={diagnosticsQuery.data}
            ensuringProfiles={ensureMutation.isPending}
            profileMessage={profileMessage}
            onEnsureProfiles={handleEnsureProfiles}
            onNavigateTab={handleTabChange}
            onNavigateToCoverage={handleNavigateToCoverage}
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
            onActiveChange={(val) => {
              setSaveMessage(null)
              setActive(val)
            }}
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
            activeSubTab={packagingSubTab}
            onSubTabChange={setPackagingSubTab}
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
