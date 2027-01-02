import {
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
import type { DelhiveryPackagingVariant, DelhiveryStockLocation } from '../hooks/use-delhivery'
import { RateCalculatorCard } from './RateCalculatorCard'

interface ShippingRatesSectionProps {
  configured: boolean
  preferences: Record<string, unknown>
  stockLocations: DelhiveryStockLocation[]
  variants: DelhiveryPackagingVariant[]
  onPrefChange: (key: string, value: unknown) => void
}

export function ShippingRatesSection({
  configured,
  preferences,
  stockLocations,
  variants,
  onPrefChange,
}: ShippingRatesSectionProps) {
  const failurePolicy = String(preferences.rate_failure_policy ?? 'fail_closed')

  return (
    <div className="flex flex-col gap-6">
      <Card>
        <CardHeader>
          <CardTitle className="text-base">Shipping Services & Quotation Policy</CardTitle>
          <CardDescription>
            Configure enabled Delhivery services, volumetric rules, quote TTL, and checkout fallback behavior.
          </CardDescription>
        </CardHeader>
        <CardContent className="flex flex-col gap-5">
          <div className="grid gap-4 md:grid-cols-2">
            <div className="flex items-center justify-between gap-3 rounded-md border p-3">
              <div>
                <Label className="text-sm font-medium">Delhivery Surface</Label>
                <p className="text-muted-foreground text-xs">Offer ground/surface parcel rates at checkout.</p>
              </div>
              <Switch
                checked={preferences.enable_surface !== false}
                onCheckedChange={(v) => onPrefChange('enable_surface', v)}
              />
            </div>

            <div className="flex items-center justify-between gap-3 rounded-md border p-3">
              <div>
                <Label className="text-sm font-medium">Delhivery Express (Air)</Label>
                <p className="text-muted-foreground text-xs">Offer priority air parcel rates at checkout.</p>
              </div>
              <Switch
                checked={preferences.enable_express !== false}
                onCheckedChange={(v) => onPrefChange('enable_express', v)}
              />
            </div>
          </div>

          <div className="grid gap-4 md:grid-cols-3">
            <div className="flex flex-col gap-2">
              <Label>Live Quote Policy</Label>
              <Select
                value={String(preferences.live_quote_policy ?? 'live_with_cache')}
                onValueChange={(v) => onPrefChange('live_quote_policy', v)}
              >
                <SelectTrigger>
                  <SelectValue />
                </SelectTrigger>
                <SelectContent>
                  <SelectItem value="live_with_cache">Live API with Short Cache</SelectItem>
                  <SelectItem value="live_only">Live API Only (No Cache)</SelectItem>
                  <SelectItem value="fallback_table">Merchant Fallback Rate Table</SelectItem>
                </SelectContent>
              </Select>
            </div>

            <div className="flex flex-col gap-2">
              <Label>Rate Failure Policy</Label>
              <Select
                value={failurePolicy}
                onValueChange={(v) => onPrefChange('rate_failure_policy', v)}
              >
                <SelectTrigger>
                  <SelectValue />
                </SelectTrigger>
                <SelectContent>
                  <SelectItem value="fail_closed">Fail Closed (Hide Unavailable Rates)</SelectItem>
                  <SelectItem value="merchant_fallback_table">Use Merchant Fallback Table</SelectItem>
                </SelectContent>
              </Select>
            </div>

            <div className="flex flex-col gap-2">
              <Label htmlFor="quote-ttl">Quote Validity TTL (Seconds)</Label>
              <Input
                id="quote-ttl"
                type="number"
                min="60"
                value={String(preferences.quote_ttl_seconds ?? 900)}
                onChange={(e) => onPrefChange('quote_ttl_seconds', Number(e.target.value || 900))}
              />
            </div>
          </div>

          {failurePolicy === 'merchant_fallback_table' && (
            <div className="grid gap-4 rounded-md border p-3 md:grid-cols-2">
              <div className="flex flex-col gap-2">
                <Label htmlFor="fallback-surface">Fallback Surface Rate (INR)</Label>
                <Input
                  id="fallback-surface"
                  type="number"
                  step="0.01"
                  value={String(preferences.fallback_surface_rate ?? 0)}
                  onChange={(e) => onPrefChange('fallback_surface_rate', Number(e.target.value || 0))}
                />
              </div>
              <div className="flex flex-col gap-2">
                <Label htmlFor="fallback-express">Fallback Express Rate (INR)</Label>
                <Input
                  id="fallback-express"
                  type="number"
                  step="0.01"
                  value={String(preferences.fallback_express_rate ?? 0)}
                  onChange={(e) => onPrefChange('fallback_express_rate', Number(e.target.value || 0))}
                />
              </div>
            </div>
          )}

          <div className="grid gap-4 md:grid-cols-3">
            <div className="flex flex-col gap-2">
              <Label htmlFor="vol-divisor">Volumetric Divisor</Label>
              <Input
                id="vol-divisor"
                type="number"
                value={String(preferences.volumetric_divisor ?? 5000)}
                onChange={(e) => onPrefChange('volumetric_divisor', Number(e.target.value || 5000))}
              />
            </div>

            <div className="flex flex-col gap-2">
              <Label>Volumetric Rounding</Label>
              <Select
                value={String(preferences.volumetric_rounding ?? 'ceil')}
                onValueChange={(v) => onPrefChange('volumetric_rounding', v)}
              >
                <SelectTrigger>
                  <SelectValue />
                </SelectTrigger>
                <SelectContent>
                  <SelectItem value="ceil">Round Up to Nearest Gram (Ceil)</SelectItem>
                  <SelectItem value="exact">Exact Decimal Grams</SelectItem>
                </SelectContent>
              </Select>
            </div>

            <div className="flex items-center justify-between gap-3 rounded-md border p-3">
              <div>
                <Label className="text-sm font-medium">Fetch Transit Days</Label>
                <p className="text-muted-foreground text-xs">Show estimated delivery days.</p>
              </div>
              <Switch
                checked={preferences.fetch_transit_time !== false}
                onCheckedChange={(v) => onPrefChange('fetch_transit_time', v)}
              />
            </div>
          </div>

          <div className="flex items-center justify-between gap-3 rounded-md border p-3">
            <div>
              <Label className="text-sm font-medium">Multi-Parcel Automated Manifestation</Label>
              <p className="text-muted-foreground text-xs">
                Keep disabled for initial production qualification unless multi-parcel booking is explicitly approved.
              </p>
            </div>
            <Switch
              checked={Boolean(preferences.enable_multi_parcel_manifestation)}
              onCheckedChange={(v) => onPrefChange('enable_multi_parcel_manifestation', v)}
            />
          </div>
        </CardContent>
      </Card>

      <RateCalculatorCard
        configured={configured}
        stockLocations={stockLocations}
        variants={variants}
      />
    </div>
  )
}
