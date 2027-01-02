import {
  Alert,
  AlertDescription,
  AlertTitle,
  Button,
  Card,
  CardContent,
  CardDescription,
  CardHeader,
  CardTitle,
  Input,
  Label,
  Select,
  SelectContent,
  SelectItem,
  SelectTrigger,
  SelectValue,
  Switch,
} from '@spree/dashboard-ui'
import type { DelhiveryMetadataResponse } from '../hooks/use-delhivery'

interface ConnectionSectionProps {
  configured: boolean
  active: boolean
  preferences: Record<string, unknown>
  metadata?: DelhiveryMetadataResponse
  testing: boolean
  testResult?: { connected: boolean; error_message: string | null }
  onActiveChange: (next: boolean) => void
  onPrefChange: (key: string, value: unknown) => void
  onTestConnection: () => void
}

export function ConnectionSection({
  configured,
  active,
  preferences,
  metadata,
  testing,
  testResult,
  onActiveChange,
  onPrefChange,
  onTestConnection,
}: ConnectionSectionProps) {
  const clients = metadata?.clients ?? []
  const pickupLocations = metadata?.pickup_locations ?? []
  const clientName = String(preferences.client_name ?? '')
  const pickupName = String(preferences.pickup_location_name ?? '')
  const apiToken = typeof preferences.api_token === 'string' ? preferences.api_token : ''

  return (
    <div className="flex flex-col gap-6">
      <Card>
        <CardHeader>
          <CardTitle className="text-base">Delhivery API Credentials</CardTitle>
          <CardDescription>
            Connect your Delhivery One account. Existing API tokens are preserved safely when left blank or masked.
          </CardDescription>
        </CardHeader>
        <CardContent className="flex flex-col gap-5">
          <div className="flex items-center justify-between gap-4 rounded-md border p-3">
            <div>
              <Label className="font-medium text-sm">Enable Delhivery Integration</Label>
              <p className="text-muted-foreground text-xs">
                Allow live rate quotes, AWB label generation, and tracking updates for this store.
              </p>
            </div>
            <Switch checked={active} onCheckedChange={onActiveChange} />
          </div>

          <div className="grid gap-4 md:grid-cols-2">
            <div className="flex flex-col gap-2">
              <Label htmlFor="delhivery-api-token">API Token</Label>
              <Input
                id="delhivery-api-token"
                type="password"
                autoComplete="new-password"
                placeholder={configured ? '•••••••• (stored token preserved)' : 'Enter Delhivery API token'}
                value={apiToken}
                onChange={(e) => onPrefChange('api_token', e.target.value)}
              />
              <p className="text-muted-foreground text-xs">
                {configured
                  ? 'Leave blank or masked to keep the existing encrypted token.'
                  : 'Found in Delhivery One under Settings → API Setup.'}
              </p>
            </div>

            <div className="flex flex-col gap-2">
              <Label htmlFor="delhivery-client-name">Client Name</Label>
              {clients.length > 0 ? (
                <Select
                  value={clientName}
                  onValueChange={(val) => onPrefChange('client_name', val)}
                >
                  <SelectTrigger id="delhivery-client-name">
                    <SelectValue placeholder="Select Delhivery client" />
                  </SelectTrigger>
                  <SelectContent>
                    {clients.map((c) => (
                      <SelectItem key={c} value={c}>
                        {c}
                      </SelectItem>
                    ))}
                  </SelectContent>
                </Select>
              ) : (
                <Input
                  id="delhivery-client-name"
                  placeholder="e.g. THEWALLX"
                  value={clientName}
                  onChange={(e) => onPrefChange('client_name', e.target.value)}
                />
              )}
              <p className="text-muted-foreground text-xs">
                Exact client identifier registered on your Delhivery account.
              </p>
            </div>

            <div className="flex flex-col gap-2">
              <Label htmlFor="delhivery-pickup-location">Default Pickup Location Name</Label>
              {pickupLocations.length > 0 ? (
                <Select
                  value={pickupName}
                  onValueChange={(val) => onPrefChange('pickup_location_name', val)}
                >
                  <SelectTrigger id="delhivery-pickup-location">
                    <SelectValue placeholder="Select registered warehouse" />
                  </SelectTrigger>
                  <SelectContent>
                    {pickupLocations.map((loc) => (
                      <SelectItem key={loc} value={loc}>
                        {loc}
                      </SelectItem>
                    ))}
                  </SelectContent>
                </Select>
              ) : (
                <Input
                  id="delhivery-pickup-location"
                  placeholder="Registered Delhivery warehouse name"
                  value={pickupName}
                  onChange={(e) => onPrefChange('pickup_location_name', e.target.value)}
                />
              )}
              <p className="text-muted-foreground text-xs">
                Must match a registered pickup warehouse in Delhivery One.
              </p>
            </div>

            <div className="flex flex-col gap-2">
              <Label htmlFor="delhivery-gst-tin">Seller GSTIN (Optional)</Label>
              <Input
                id="delhivery-gst-tin"
                placeholder="15-character GSTIN"
                value={String(preferences.seller_gst_tin ?? '')}
                onChange={(e) => onPrefChange('seller_gst_tin', e.target.value)}
              />
              <p className="text-muted-foreground text-xs">
                Included on manifested shipment invoices when required.
              </p>
            </div>
          </div>

          <div className="flex items-center justify-between gap-4 rounded-md border p-3">
            <div>
              <Label className="font-medium text-sm">Test / Staging Mode</Label>
              <p className="text-muted-foreground text-xs">
                Route API calls to Delhivery staging endpoints instead of production.
              </p>
            </div>
            <Switch
              checked={Boolean(preferences.test_mode)}
              onCheckedChange={(checked) => onPrefChange('test_mode', checked)}
            />
          </div>

          {configured && (
            <div className="flex flex-col gap-3 rounded-md border p-3">
              <div className="flex items-center justify-between gap-3">
                <div>
                  <span className="font-medium text-sm">Connection Verification</span>
                  <p className="text-muted-foreground text-xs">
                    Verify live authentication with Delhivery using the saved store credentials.
                  </p>
                </div>
                <Button type="button" variant="outline" size="sm" disabled={testing} onClick={onTestConnection}>
                  {testing ? 'Testing...' : 'Test Connection'}
                </Button>
              </div>
              {testResult && (
                <Alert variant={testResult.connected ? 'default' : 'destructive'}>
                  <AlertTitle>{testResult.connected ? 'Connected' : 'Connection Failed'}</AlertTitle>
                  <AlertDescription>
                    {testResult.connected
                      ? 'Delhivery API responded successfully.'
                      : testResult.error_message || 'Unable to authenticate with Delhivery.'}
                  </AlertDescription>
                </Alert>
              )}
            </div>
          )}
        </CardContent>
      </Card>
    </div>
  )
}
