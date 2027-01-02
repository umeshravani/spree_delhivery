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
  metadata?: DelhiveryMetadataResponse
  coverage?: DelhiveryMeasurementCoverageResponse
  diagnostics?: DelhiveryDiagnosticsResponse
  ensuringProfiles: boolean
  profileMessage: string | null
  onEnsureProfiles: () => void
  onNavigateTab: (tab: string) => void
}

export function OverviewSection({
  configured,
  active,
  testMode,
  metadata,
  coverage,
  diagnostics,
  ensuringProfiles,
  profileMessage,
  onEnsureProfiles,
  onNavigateTab,
}: OverviewSectionProps) {
  const info = metadata?.delhivery_info
  const assigned = Boolean(metadata?.has_delhivery_profile)
  const totalVariants = coverage?.total_variants ?? 0
  const completeCount = coverage?.complete_count ?? 0
  const readinessPct = totalVariants > 0 ? Math.round((completeCount / totalVariants) * 100) : 0

  return (
    <div className="flex flex-col gap-6">
      <div className="grid gap-4 md:grid-cols-2 lg:grid-cols-4">
        <Card>
          <CardHeader className="pb-2">
            <CardDescription>Integration Status</CardDescription>
            <CardTitle className="flex items-center justify-between text-base">
              <span>{configured ? (active ? 'Active' : 'Inactive') : 'Not Connected'}</span>
              <Badge variant={active ? 'default' : 'secondary'}>
                {testMode ? 'Staging / Test' : 'Production'}
              </Badge>
            </CardTitle>
          </CardHeader>
          <CardContent>
            <p className="text-muted-foreground text-xs">
              {metadata?.connected
                ? 'Delhivery API credentials verified.'
                : metadata?.error || 'Configure your API token and client name in Connection.'}
            </p>
          </CardContent>
        </Card>

        <Card>
          <CardHeader className="pb-2">
            <CardDescription>Delivery Profile & Methods</CardDescription>
            <CardTitle className="flex items-center justify-between text-base">
              <span>{assigned ? 'Assigned' : 'Not Provisioned'}</span>
              <Badge variant={assigned ? 'default' : 'outline'}>
                {info?.methods?.length ?? 0} methods
              </Badge>
            </CardTitle>
          </CardHeader>
          <CardContent className="flex flex-col gap-2">
            <p className="text-muted-foreground text-xs">
              {assigned
                ? `Profile: ${info?.profile_name || 'Delhivery'} (${info?.methods?.join(', ') || 'Surface, Express'})`
                : 'Provision default Surface & Express carrier methods.'}
            </p>
            <Button
              type="button"
              size="sm"
              variant="outline"
              disabled={assigned || ensuringProfiles}
              onClick={onEnsureProfiles}
            >
              {assigned
                ? 'Already Assigned'
                : ensuringProfiles
                  ? 'Provisioning...'
                  : 'Add Default Delhivery Profiles'}
            </Button>
          </CardContent>
        </Card>

        <Card>
          <CardHeader className="pb-2">
            <CardDescription>Cash on Delivery</CardDescription>
            <CardTitle className="flex items-center justify-between text-base">
              <span>{info?.cod_configured ? 'Available' : 'Not Added'}</span>
              <Badge variant={info?.cod_configured ? 'default' : 'secondary'}>COD</Badge>
            </CardTitle>
          </CardHeader>
          <CardContent className="flex flex-col gap-2">
            <p className="text-muted-foreground text-xs">
              Merchant-controlled COD surcharge rules never overwrite disabled payment methods.
            </p>
            <Button type="button" size="sm" variant="ghost" onClick={() => onNavigateTab('cod')}>
              Configure COD Pricing
            </Button>
          </CardContent>
        </Card>

        <Card>
          <CardHeader className="pb-2">
            <CardDescription>Packaging Readiness</CardDescription>
            <CardTitle className="flex items-center justify-between text-base">
              <span>{readinessPct}% Complete</span>
              <Badge variant={readinessPct === 100 ? 'default' : 'outline'}>
                {completeCount}/{totalVariants}
              </Badge>
            </CardTitle>
          </CardHeader>
          <CardContent className="flex flex-col gap-2">
            <p className="text-muted-foreground text-xs">
              {coverage
                ? `${coverage.missing_weight_count} missing weight, ${coverage.missing_dimensions_count} missing dimensions.`
                : 'Loading store catalog measurement coverage...'}
            </p>
            <Button type="button" size="sm" variant="ghost" onClick={() => onNavigateTab('packaging')}>
              Open Packaging Profiles
            </Button>
          </CardContent>
        </Card>
      </div>

      {profileMessage && (
        <Alert>
          <AlertTitle>Delivery Profile Provisioning</AlertTitle>
          <AlertDescription>{profileMessage}</AlertDescription>
        </Alert>
      )}

      {coverage && coverage.stock_locations_missing_pin.length > 0 && (
        <Alert variant="destructive">
          <AlertTitle>Stock Locations Missing Origin PIN Code</AlertTitle>
          <AlertDescription>
            Delhivery live rate quotes require a 6-digit origin PIN code on each warehouse:{' '}
            {coverage.stock_locations_missing_pin.map((loc) => loc.name).join(', ')}.
          </AlertDescription>
        </Alert>
      )}

      <Card>
        <CardHeader>
          <CardTitle className="text-base">Recent Diagnostics</CardTitle>
          <CardDescription>
            Live quotation health and recent carrier error events for the active store.
          </CardDescription>
        </CardHeader>
        <CardContent>
          {diagnostics?.recent_quote_errors && diagnostics.recent_quote_errors.length > 0 ? (
            <div className="flex flex-col gap-2">
              {diagnostics.recent_quote_errors.slice(0, 5).map((err, idx) => (
                <div
                  key={`${err.at ?? idx}-${idx}`}
                  className="flex items-start justify-between gap-4 rounded-md border p-3 text-sm"
                >
                  <div>
                    <div className="font-medium">{err.code || 'quote_error'}</div>
                    <div className="text-muted-foreground text-xs">{err.message}</div>
                  </div>
                  {err.at && <span className="text-muted-foreground text-xs">{err.at}</span>}
                </div>
              ))}
            </div>
          ) : (
            <p className="text-muted-foreground text-sm">
              No recent quotation errors recorded.
            </p>
          )}
        </CardContent>
      </Card>
    </div>
  )
}
