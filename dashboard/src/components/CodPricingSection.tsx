import {
  Alert,
  AlertDescription,
  AlertTitle,
  Card,
  CardContent,
  CardDescription,
  CardHeader,
  CardTitle,
  Input,
  Label,
  RadioGroup,
  RadioGroupItem,
  Select,
  SelectContent,
  SelectItem,
  SelectTrigger,
  SelectValue,
  Switch,
} from '@spree/dashboard-ui'

interface CodPricingSectionProps {
  preferences: Record<string, unknown>
  onPrefChange: (key: string, value: unknown) => void
}

export function CodPricingSection({ preferences, onPrefChange }: CodPricingSectionProps) {
  const mode = String(preferences.cod_pricing_mode ?? 'fixed')

  return (
    <div className="flex flex-col gap-6">
      <Card>
        <CardHeader>
          <CardTitle className="text-base">COD Pricing Strategy</CardTitle>
          <CardDescription>
            Choose how Cash on Delivery fees are calculated for customers at checkout without duplicating carrier charges.
          </CardDescription>
        </CardHeader>
        <CardContent className="flex flex-col gap-5">
          <RadioGroup
            value={mode}
            onValueChange={(v) => onPrefChange('cod_pricing_mode', v)}
            className="grid gap-3 md:grid-cols-2"
          >
            <label
              htmlFor="cod-mode-fixed"
              className="flex cursor-pointer items-start gap-3 rounded-md border p-3"
            >
              <RadioGroupItem value="fixed" id="cod-mode-fixed" className="mt-1" />
              <div>
                <div className="font-medium text-sm">Fixed Flat Fee</div>
                <div className="text-muted-foreground text-xs">
                  Charge a constant INR surcharge on all eligible COD orders.
                </div>
              </div>
            </label>

            <label
              htmlFor="cod-mode-contract"
              className="flex cursor-pointer items-start gap-3 rounded-md border p-3"
            >
              <RadioGroupItem value="contract_rate" id="cod-mode-contract" className="mt-1" />
              <div>
                <div className="font-medium text-sm">Merchant Contract Rate</div>
                <div className="text-muted-foreground text-xs">
                  Flat minimum vs percentage rule matching your Delhivery commercial contract.
                </div>
              </div>
            </label>

            <label
              htmlFor="cod-mode-carrier"
              className="flex cursor-pointer items-start gap-3 rounded-md border p-3"
            >
              <RadioGroupItem value="carrier_quote" id="cod-mode-carrier" className="mt-1" />
              <div>
                <div className="font-medium text-sm">Carrier Quote with Fallback</div>
                <div className="text-muted-foreground text-xs">
                  Use amount-aware carrier COD quote when available, or fall back deterministically.
                </div>
              </div>
            </label>

            <label
              htmlFor="cod-mode-absorbed"
              className="flex cursor-pointer items-start gap-3 rounded-md border p-3"
            >
              <RadioGroupItem value="merchant_absorbed" id="cod-mode-absorbed" className="mt-1" />
              <div>
                <div className="font-medium text-sm">Merchant Absorbed (Free COD)</div>
                <div className="text-muted-foreground text-xs">
                  Customer pays ₹0 COD fee while estimated carrier COD cost is tracked internally.
                </div>
              </div>
            </label>
          </RadioGroup>

          {mode === 'fixed' && (
            <div className="grid gap-4 md:grid-cols-3">
              <div className="flex flex-col gap-2">
                <Label htmlFor="cod-surcharge">Flat COD Surcharge (INR)</Label>
                <Input
                  id="cod-surcharge"
                  type="number"
                  step="0.01"
                  value={String(preferences.cod_surcharge ?? 0)}
                  onChange={(e) => onPrefChange('cod_surcharge', Number(e.target.value || 0))}
                />
              </div>
            </div>
          )}

          {(mode === 'contract_rate' || mode === 'carrier_quote') && (
            <div className="flex flex-col gap-4 rounded-md border p-4">
              {mode === 'carrier_quote' && (
                <div className="grid gap-4 md:grid-cols-2">
                  <div className="flex flex-col gap-2">
                    <Label>Quote Fallback Mode</Label>
                    <Select
                      value={String(preferences.cod_quote_fallback_mode ?? 'contract_rate')}
                      onValueChange={(v) => onPrefChange('cod_quote_fallback_mode', v)}
                    >
                      <SelectTrigger>
                        <SelectValue />
                      </SelectTrigger>
                      <SelectContent>
                        <SelectItem value="contract_rate">Use Contract Rate Formula</SelectItem>
                        <SelectItem value="fixed">Use Fixed Flat Fee</SelectItem>
                        <SelectItem value="reject">Reject COD if Carrier Quote Unavailable</SelectItem>
                      </SelectContent>
                    </Select>
                  </div>
                </div>
              )}

              <div className="grid gap-4 md:grid-cols-3">
                <div className="flex flex-col gap-2">
                  <Label>Calculation Rule</Label>
                  <Select
                    value={String(preferences.cod_calculation_rule ?? 'higher_of_flat_or_percentage')}
                    onValueChange={(v) => onPrefChange('cod_calculation_rule', v)}
                  >
                    <SelectTrigger>
                      <SelectValue />
                    </SelectTrigger>
                    <SelectContent>
                      <SelectItem value="higher_of_flat_or_percentage">Higher of Flat or %</SelectItem>
                      <SelectItem value="flat_plus_percentage">Flat + Percentage</SelectItem>
                      <SelectItem value="lower_of_flat_or_percentage">Lower of Flat or %</SelectItem>
                    </SelectContent>
                  </Select>
                </div>

                <div className="flex flex-col gap-2">
                  <Label htmlFor="cod-min-flat">Minimum Flat Fee (INR)</Label>
                  <Input
                    id="cod-min-flat"
                    type="number"
                    step="0.01"
                    value={String(preferences.cod_min_flat_fee ?? 0)}
                    onChange={(e) => onPrefChange('cod_min_flat_fee', Number(e.target.value || 0))}
                  />
                </div>

                <div className="flex flex-col gap-2">
                  <Label htmlFor="cod-pct-rate">Percentage Rate (%)</Label>
                  <Input
                    id="cod-pct-rate"
                    type="number"
                    step="0.01"
                    value={String(preferences.cod_percentage_rate ?? 0)}
                    onChange={(e) => onPrefChange('cod_percentage_rate', Number(e.target.value || 0))}
                  />
                </div>

                <div className="flex flex-col gap-2">
                  <Label>Percentage Base</Label>
                  <Select
                    value={String(preferences.cod_percentage_base ?? 'order_total_before_cod')}
                    onValueChange={(v) => onPrefChange('cod_percentage_base', v)}
                  >
                    <SelectTrigger>
                      <SelectValue />
                    </SelectTrigger>
                    <SelectContent>
                      <SelectItem value="order_total_before_cod">Order Total Before COD</SelectItem>
                      <SelectItem value="collectible_including_cod">Collectible Including COD</SelectItem>
                      <SelectItem value="item_total">Item Subtotal Only</SelectItem>
                    </SelectContent>
                  </Select>
                </div>

                <div className="flex flex-col gap-2">
                  <Label htmlFor="cod-handling">Handling Fee (INR)</Label>
                  <Input
                    id="cod-handling"
                    type="number"
                    step="0.01"
                    value={String(preferences.cod_handling_fee ?? 0)}
                    onChange={(e) => onPrefChange('cod_handling_fee', Number(e.target.value || 0))}
                  />
                </div>

                <div className="flex flex-col gap-2">
                  <Label htmlFor="cod-tax-rate">GST Rate (%)</Label>
                  <Input
                    id="cod-tax-rate"
                    type="number"
                    step="0.01"
                    value={String(preferences.cod_tax_rate_percent ?? 0)}
                    onChange={(e) => onPrefChange('cod_tax_rate_percent', Number(e.target.value || 0))}
                  />
                </div>
              </div>

              <div className="grid gap-4 md:grid-cols-3">
                <div className="flex items-center justify-between gap-3 rounded-md border p-3">
                  <div>
                    <Label className="text-sm font-medium">Tax Inclusive Fee</Label>
                    <p className="text-muted-foreground text-xs">GST already included in fee.</p>
                  </div>
                  <Switch
                    checked={preferences.cod_tax_inclusive !== false}
                    onCheckedChange={(v) => onPrefChange('cod_tax_inclusive', v)}
                  />
                </div>

                <div className="flex flex-col gap-2">
                  <Label htmlFor="cod-contract-ver">Contract Version</Label>
                  <Input
                    id="cod-contract-ver"
                    value={String(preferences.cod_contract_version ?? 'v1')}
                    onChange={(e) => onPrefChange('cod_contract_version', e.target.value)}
                  />
                </div>

                <div className="flex flex-col gap-2">
                  <Label htmlFor="cod-effective-from">Effective Date</Label>
                  <Input
                    id="cod-effective-from"
                    type="date"
                    value={String(preferences.cod_contract_effective_from ?? '')}
                    onChange={(e) => onPrefChange('cod_contract_effective_from', e.target.value)}
                  />
                </div>
              </div>
            </div>
          )}

          {mode === 'merchant_absorbed' && (
            <Alert>
              <AlertTitle>Free COD Enabled</AlertTitle>
              <AlertDescription>
                Customers will not be charged a COD surcharge at checkout. Eligibility limits below still apply.
              </AlertDescription>
            </Alert>
          )}

          <div className="grid gap-4 md:grid-cols-2">
            <div className="flex flex-col gap-2">
              <Label htmlFor="cod-min-order">Minimum Order Amount for COD (INR)</Label>
              <Input
                id="cod-min-order"
                type="number"
                step="0.01"
                value={String(preferences.cod_min_order_amount ?? 0)}
                onChange={(e) => onPrefChange('cod_min_order_amount', Number(e.target.value || 0))}
              />
            </div>

            <div className="flex flex-col gap-2">
              <Label htmlFor="cod-max-collectible">Maximum Collectible COD Amount (INR, 0 = unlimited)</Label>
              <Input
                id="cod-max-collectible"
                type="number"
                step="0.01"
                value={String(preferences.cod_max_collectible_amount ?? 0)}
                onChange={(e) => onPrefChange('cod_max_collectible_amount', Number(e.target.value || 0))}
              />
            </div>
          </div>
        </CardContent>
      </Card>
    </div>
  )
}
