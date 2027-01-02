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
  Textarea,
} from '@spree/dashboard-ui'

interface AdvancedSectionProps {
  preferences: Record<string, unknown>
  onPrefChange: (key: string, value: unknown) => void
}

function isValidJsonOrBlank(value: unknown, expectArray = false): boolean {
  const str = String(value ?? '').trim()
  if (!str) return true
  try {
    const parsed = JSON.parse(str)
    return expectArray ? Array.isArray(parsed) : typeof parsed === 'object' && parsed !== null
  } catch {
    return false
  }
}

export function AdvancedSection({ preferences, onPrefChange }: AdvancedSectionProps) {
  const defaultProfileValid = isValidJsonOrBlank(preferences.default_package_profile_json, false)
  const fallbackTableValid = isValidJsonOrBlank(preferences.fallback_rate_table_json, true)

  return (
    <div className="flex flex-col gap-6">
      <Card>
        <CardHeader>
          <CardTitle className="text-base">Protective Allowances & Packing Rules</CardTitle>
          <CardDescription>
            Applied only when a variant lacks a verified native Spree Package Type carton or packed-parcel override.
          </CardDescription>
        </CardHeader>
        <CardContent className="flex flex-col gap-5">
          <div className="grid gap-4 md:grid-cols-4">
            <div className="flex flex-col gap-2">
              <Label htmlFor="prot-tare">Protective Tare Weight (g)</Label>
              <Input
                id="prot-tare"
                type="number"
                step="0.1"
                value={String(preferences.protective_tare_weight_grams ?? 0)}
                onChange={(e) => onPrefChange('protective_tare_weight_grams', Number(e.target.value || 0))}
              />
            </div>
            <div className="flex flex-col gap-2">
              <Label htmlFor="prot-l">Length Allowance (cm)</Label>
              <Input
                id="prot-l"
                type="number"
                step="0.1"
                value={String(preferences.protective_length_cm ?? 0)}
                onChange={(e) => onPrefChange('protective_length_cm', Number(e.target.value || 0))}
              />
            </div>
            <div className="flex flex-col gap-2">
              <Label htmlFor="prot-b">Breadth Allowance (cm)</Label>
              <Input
                id="prot-b"
                type="number"
                step="0.1"
                value={String(preferences.protective_breadth_cm ?? 0)}
                onChange={(e) => onPrefChange('protective_breadth_cm', Number(e.target.value || 0))}
              />
            </div>
            <div className="flex flex-col gap-2">
              <Label htmlFor="prot-h">Height Allowance (cm)</Label>
              <Input
                id="prot-h"
                type="number"
                step="0.1"
                value={String(preferences.protective_height_cm ?? 0)}
                onChange={(e) => onPrefChange('protective_height_cm', Number(e.target.value || 0))}
              />
            </div>
          </div>

          <div className="grid gap-4 md:grid-cols-3">
            <div className="flex flex-col gap-2">
              <Label>Missing Measurement Policy</Label>
              <Select
                value={String(preferences.missing_measurement_policy ?? 'strict')}
                onValueChange={(v) => onPrefChange('missing_measurement_policy', v)}
              >
                <SelectTrigger>
                  <SelectValue />
                </SelectTrigger>
                <SelectContent>
                  <SelectItem value="strict">Strict (Fail Unmeasured Items)</SelectItem>
                  <SelectItem value="default_package_profile">Use Approved Default Profile</SelectItem>
                </SelectContent>
              </Select>
            </div>

            <div className="flex flex-col gap-2">
              <Label>Default Packaging Type</Label>
              <Select
                value={String(preferences.default_packaging_type ?? 'Box')}
                onValueChange={(v) => onPrefChange('default_packaging_type', v)}
              >
                <SelectTrigger>
                  <SelectValue />
                </SelectTrigger>
                <SelectContent>
                  <SelectItem value="Box">Box</SelectItem>
                  <SelectItem value="Flyer">Flyer</SelectItem>
                </SelectContent>
              </Select>
            </div>

            <div className="flex flex-col gap-2">
              <Label>Multi-Item Packing Strategy</Label>
              <Select
                value={String(preferences.multi_item_packing_strategy ?? 'one_item_per_box')}
                onValueChange={(v) => onPrefChange('multi_item_packing_strategy', v)}
              >
                <SelectTrigger>
                  <SelectValue />
                </SelectTrigger>
                <SelectContent>
                  <SelectItem value="one_item_per_box">One Item Per Box</SelectItem>
                  <SelectItem value="single_consolidated_parcel">Single Consolidated Parcel</SelectItem>
                </SelectContent>
              </Select>
            </div>
          </div>

          <div className="grid gap-4 md:grid-cols-2">
            <div className="flex items-center justify-between gap-3 rounded-md border p-3">
              <div>
                <Label className="text-sm font-medium">Require Packed Measurements for Bare Products</Label>
                <p className="text-muted-foreground text-xs">
                  Block quoting bare products that have no carton profile or protective allowance.
                </p>
              </div>
              <Switch
                checked={Boolean(preferences.require_packed_for_bare_products)}
                onCheckedChange={(v) => onPrefChange('require_packed_for_bare_products', v)}
              />
            </div>

            <div className="flex items-center justify-between gap-3 rounded-md border p-3">
              <div>
                <Label className="text-sm font-medium">Consistent Integer Dimensions</Label>
                <p className="text-muted-foreground text-xs">
                  Round parcel L/B/H consistently with Delhivery Kinko ceiling rules.
                </p>
              </div>
              <Switch
                checked={preferences.consistent_integer_dimensions !== false}
                onCheckedChange={(v) => onPrefChange('consistent_integer_dimensions', v)}
              />
            </div>
          </div>
        </CardContent>
      </Card>

      <Card>
        <CardHeader>
          <CardTitle className="text-base">Technical JSON Configuration (Optional)</CardTitle>
          <CardDescription>
            For advanced fallback rate tables and default package profile overrides.
          </CardDescription>
        </CardHeader>
        <CardContent className="flex flex-col gap-4">
          <div className="flex flex-col gap-2">
            <Label htmlFor="json-default-profile">Default Package Profile JSON</Label>
            <Textarea
              id="json-default-profile"
              rows={4}
              className="font-mono text-xs"
              value={String(preferences.default_package_profile_json ?? '')}
              onChange={(e) => onPrefChange('default_package_profile_json', e.target.value)}
            />
            {!defaultProfileValid && (
              <p className="text-destructive text-xs">Invalid JSON object syntax.</p>
            )}
          </div>

          <div className="flex flex-col gap-2">
            <Label htmlFor="json-fallback-table">Fallback Rate Table JSON</Label>
            <Textarea
              id="json-fallback-table"
              rows={4}
              className="font-mono text-xs"
              value={String(preferences.fallback_rate_table_json ?? '[]')}
              onChange={(e) => onPrefChange('fallback_rate_table_json', e.target.value)}
            />
            {!fallbackTableValid && (
              <p className="text-destructive text-xs">Must be a valid JSON array.</p>
            )}
          </div>
        </CardContent>
      </Card>
    </div>
  )
}
