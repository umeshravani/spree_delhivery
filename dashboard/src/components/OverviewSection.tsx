import {
  Alert,
  AlertDescription,
  AlertTitle,
  Badge,
  Button,
  Card,
  CardContent,
  CardDescription,
  CardHeader,
  CardTitle,
} from '@spree/dashboard-ui'
import type {
  DelhiveryDiagnosticsResponse,
  DelhiveryMeasurementCoverageResponse,
  DelhiveryMetadataResponse,
} from '../hooks/use-delhivery'

interface OverviewSectionProps {
  configured: boolean
  active: boolean
  testMode: boolean
  preferences: Record<string, unknown>
  metadata?: DelhiveryMetadataResponse
  coverage?: DelhiveryMeasurementCoverageResponse
  diagnostics?: DelhiveryDiagnosticsResponse
  ensuringProfiles: boolean
  profileMessage: string | null
  onEnsureProfiles: () => void
  onNavigateTab: (tab: string) => void
  onNavigateToCoverage: (filterValue: string) => void
}

const COD_MODE_LABELS: Record<string, string> = {
  fixed: 'Fixed Surcharge',
  contract_rate: 'Contract Formula',
  carrier_quote: 'Carrier Quote',
  merchant_absorbed: 'Merchant Absorbed (₹0)',
}

export function OverviewSection({
  configured,
  active,
  testMode,
  preferences,
  metadata,
  coverage,
  diagnostics,
  ensuringProfiles,
  profileMessage,
  onEnsureProfiles,
  onNavigateTab,
  onNavigateToCoverage,
}: OverviewSectionProps) {
  const info = metadata?.delhivery_info
  const assigned = Boolean(metadata?.has_delhivery_profile)

  const eligible = coverage?.eligible_variants ?? coverage?.total_variants ?? 0
  const measuredCount = coverage?.measurement_coverage_count ?? coverage?.complete_count ?? 0
  const verifiedPackagingCount = coverage?.verified_packaging_count ?? 0
  const bareCount = coverage?.bare_product_count ?? coverage?.readiness_breakdown?.bare_product ?? 0
  const estimatedCount = coverage?.estimated_packaging_count ?? coverage?.readiness_breakdown?.estimated_packaging ?? 0
  const unresolvedCount = coverage?.unresolved_count ?? coverage?.readiness_breakdown?.unresolved ?? 0

  const measurementPct = eligible > 0 ? Math.round((measuredCount / eligible) * 100) : 0
  const verifiedPct = eligible > 0 ? Math.round((verifiedPackagingCount / eligible) * 100) : 0

  const surfaceEnabled = preferences.enable_surface !== false
  const expressEnabled = preferences.enable_express !== false
  const codMode = String(preferences.cod_pricing_mode || 'fixed')
  const connVerified = metadata?.last_connection_ok === true
  const quoteVerified = metadata?.last_quote_ok === true

  return (
    <div className="flex flex-col gap-6">
      <div className="grid gap-4 md:grid-cols-2 lg:grid-cols-4">
        <Card>
          <CardHeader className="pb-2">
            <CardDescription>Connection &amp; Environment</CardDescription>
            <CardTitle className="flex items-center justify-between text-base">
              <span>{configured ? (active ? 'Enabled' : 'Disabled') : 'Not Configured'}</span>
              <Badge variant={testMode ? 'secondary' : 'default'}>
                {testMode ? 'Staging' : 'Production'}
              </Badge>
            </CardTitle>
          </CardHeader>
          <CardContent className="flex flex-col gap-1 text-xs text-muted-foreground">
            <div>
              Carrier check:{' '}
              <strong>
                {connVerified ? 'Verified' : metadata?.last_connection_ok === false ? 'Failed' : 'Unverified'}
              </strong>
            </div>
            {metadata?.last_connection_check_at && (
              <div>Last checked: {new Date(metadata.last_connection_check_at).toLocaleString()}</div>
            )}
            <div className="pt-1">
              <Button type="button" size="sm" variant="link" className="h-auto p-0 text-xs" onClick={() => onNavigateTab('connection')}>
                Manage Connection →
              </Button>
            </div>
          </CardContent>
        </Card>

        <Card>
          <CardHeader className="pb-2">
            <CardDescription>Quote Verification &amp; Services</CardDescription>
            <CardTitle className="flex items-center justify-between text-base">
              <span>{quoteVerified ? 'Quote Verified' : 'Not Yet Verified'}</span>
              <Badge variant="outline">
                {[surfaceEnabled && 'Surface', expressEnabled && 'Express'].filter(Boolean).join(' + ') || 'None'}
              </Badge>
            </CardTitle>
          </CardHeader>
          <CardContent className="flex flex-col gap-1 text-xs text-muted-foreground">
            <div>
              {metadata?.last_quote_verified_at
                ? `Last live quote: ${new Date(metadata.last_quote_verified_at).toLocaleString()}`
                : 'Run a live quote in Shipping & Rates to verify.'}
            </div>
            <div>
              Profile: <strong>{assigned ? info?.profile_name || 'Delhivery' : 'Not assigned'}</strong>
            </div>
            {!assigned && (
              <div className="pt-1">
                <Button type="button" size="sm" variant="outline" disabled={ensuringProfiles} onClick={onEnsureProfiles}>
                  {ensuringProfiles ? 'Provisioning...' : 'Provision Profiles'}
                </Button>
              </div>
            )}
          </CardContent>
        </Card>

        <Card>
          <CardHeader className="pb-2">
            <CardDescription>Active COD Strategy</CardDescription>
            <CardTitle className="flex items-center justify-between text-base">
              <span>{COD_MODE_LABELS[codMode] ?? codMode}</span>
              <Badge variant={info?.cod_configured ? 'default' : 'secondary'}>
                {info?.cod_configured ? 'COD Ready' : 'Not Ready'}
              </Badge>
            </CardTitle>
          </CardHeader>
          <CardContent className="flex flex-col gap-1 text-xs text-muted-foreground">
            {codMode === 'fixed' && (
              <div>Fixed surcharge: ₹{String(preferences.cod_surcharge_amount ?? 0)}</div>
            )}
            <div>Rate failure policy: {diagnostics?.rate_failure_policy || 'fail_closed'}</div>
            <div className="pt-1">
              <Button type="button" size="sm" variant="link" className="h-auto p-0 text-xs" onClick={() => onNavigateTab('cod')}>
                Configure COD →
              </Button>
            </div>
          </CardContent>
        </Card>

        <Card>
          <CardHeader className="pb-2">
            <CardDescription>Catalog Measurement vs. Verified Packaging</CardDescription>
            <CardTitle className="flex items-center justify-between text-base">
              <span>{verifiedPackagingCount} / {eligible} Verified</span>
              <Badge variant={verifiedPct === 100 && eligible > 0 ? 'default' : 'secondary'}>
                {verifiedPct}%
              </Badge>
            </CardTitle>
          </CardHeader>
          <CardContent className="flex flex-col gap-1 text-xs text-muted-foreground">
            <div>
              Measurements present: <strong>{measuredCount} / {eligible}</strong> ({measurementPct}%)
            </div>
            <div>
              Bare only: <strong>{bareCount}</strong> · Estimated: <strong>{estimatedCount}</strong> · Unresolved: <strong>{unresolvedCount}</strong>
            </div>
          </CardContent>
        </Card>
      </div>

      {profileMessage && (
        <Alert>
          <AlertTitle>Profile Status</AlertTitle>
          <AlertDescription>{profileMessage}</AlertDescription>
        </Alert>
      )}

      {unresolvedCount > 0 && (
        <Alert>
          <AlertTitle>{unresolvedCount} Eligible Variants Missing Measurements</AlertTitle>
          <AlertDescription className="flex flex-wrap items-center justify-between gap-2">
            <span>
              Variants without positive weight and dimensions fail closed when strict measurement policy is active.
            </span>
            <Button type="button" size="sm" variant="outline" onClick={() => onNavigateToCoverage('unresolved')}>
              Review Unresolved Variants
            </Button>
          </AlertDescription>
        </Alert>
      )}

      {(coverage?.stock_locations_missing_pin?.length ?? 0) > 0 && (
        <Alert variant="destructive">
          <AlertTitle>Stock Locations Missing Origin PIN Code</AlertTitle>
          <AlertDescription>
            Add PIN codes to: {coverage?.stock_locations_missing_pin.map((l) => l.name).join(', ')}.
          </AlertDescription>
        </Alert>
      )}

      <Card>
        <CardHeader className="pb-2">
          <div className="flex items-center justify-between">
            <div>
              <CardTitle className="text-base">Recent Diagnostics</CardTitle>
              <CardDescription>Recent carrier quote or serviceability events.</CardDescription>
            </div>
            <Button type="button" size="sm" variant="outline" onClick={() => onNavigateTab('advanced')}>
              Open Diagnostics
            </Button>
          </div>
        </CardHeader>
        <CardContent>
          {(diagnostics?.recent_quote_errors?.length ?? 0) === 0 ? (
            <p className="text-xs text-muted-foreground">No recent carrier errors recorded.</p>
          ) : (
            <ul className="space-y-1 text-xs">
              {diagnostics?.recent_quote_errors.slice(-5).reverse().map((err, idx) => (
                <li key={idx} className="flex items-center justify-between border-b py-1 last:border-b-0">
                  <span>
                    <Badge variant="outline" className="mr-2 font-mono">{err.code || 'ERROR'}</Badge>
                    {err.message}
                  </span>
                  <span className="text-muted-foreground">{err.at ? new Date(err.at).toLocaleString() : ''}</span>
                </li>
              ))}
            </ul>
          )}
        </CardContent>
      </Card>
    </div>
  )
}
