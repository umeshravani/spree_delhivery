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
  Input,
  Label,
  RadioGroup,
  RadioGroupItem,
  Select,
  SelectContent,
  SelectItem,
  SelectTrigger,
  SelectValue,
} from '@spree/dashboard-ui'
import { useState } from 'react'
import {
  type DelhiveryPackagingVariant,
  type DelhiveryStockLocation,
  useDelhiveryRatePreview,
} from '../hooks/use-delhivery'

interface ManualParcel {
  weight: string
  weight_unit: string
  length: string
  breadth: string
  height: string
  dimensions_unit: string
  quantity: string
}

interface RateCalculatorCardProps {
  configured: boolean
  stockLocations: DelhiveryStockLocation[]
  variants: DelhiveryPackagingVariant[]
}

export function RateCalculatorCard({
  configured,
  stockLocations,
  variants,
}: RateCalculatorCardProps) {
  const defaultLoc = stockLocations.find((l) => l.default) ?? stockLocations[0]
  const [selectedLocId, setSelectedLocId] = useState<string>(defaultLoc ? String(defaultLoc.id) : '')
  const selectedLoc = stockLocations.find((l) => String(l.id) === selectedLocId)
  const [originPin, setOriginPin] = useState<string>(defaultLoc?.zipcode ?? '')
  const [destinationPin, setDestinationPin] = useState<string>('')
  const [inputMode, setInputMode] = useState<'manual' | 'variant'>('manual')
  const [variantSearch, setVariantSearch] = useState<string>('')
  const [variantId, setVariantId] = useState<string>('')
  const [variantQty, setVariantQty] = useState<string>('1')
  const [paymentType, setPaymentType] = useState<'Pre-paid' | 'COD'>('Pre-paid')
  const [codAmount, setCodAmount] = useState<string>('')
  const [parcels, setParcels] = useState<ManualParcel[]>([
    {
      weight: '',
      weight_unit: 'g',
      length: '',
      breadth: '',
      height: '',
      dimensions_unit: 'cm',
      quantity: '1',
    },
  ])

  const filteredVariants = variantSearch.trim()
    ? variants.filter((v) => {
        const hay = `${v.product_name ?? ''} ${v.sku ?? ''} ${v.options_text ?? ''}`.toLowerCase()
        return hay.includes(variantSearch.trim().toLowerCase())
      })
    : variants

  const ratePreview = useDelhiveryRatePreview()

  function handleLocationChange(locId: string) {
    setSelectedLocId(locId)
    const found = stockLocations.find((l) => String(l.id) === locId)
    if (found?.zipcode) setOriginPin(found.zipcode)
  }

  function updateParcel(index: number, key: keyof ManualParcel, value: string) {
    setParcels((prev) => prev.map((p, i) => (i === index ? { ...p, [key]: value } : p)))
  }

  function handleCalculate() {
    const payload: Record<string, unknown> = {
      stock_location_id: selectedLocId || undefined,
      origin_pin: originPin.trim(),
      destination_pin: destinationPin.trim(),
      payment_type: paymentType,
      cod_amount: paymentType === 'COD' ? Number(codAmount || 0) : 0,
    }

    if (inputMode === 'variant' && variantId) {
      payload.variant_id = Number(variantId)
      payload.quantity = Number(variantQty || 1)
    } else if (parcels.length === 1) {
      const p = parcels[0]
      payload.weight = Number(p.weight)
      payload.weight_unit = p.weight_unit
      payload.length = Number(p.length)
      payload.breadth = Number(p.breadth)
      payload.height = Number(p.height)
      payload.dimensions_unit = p.dimensions_unit
      payload.quantity = Number(p.quantity || 1)
    } else {
      payload.parcels = parcels.map((p) => ({
        weight: Number(p.weight),
        weight_unit: p.weight_unit,
        length: Number(p.length),
        breadth: Number(p.breadth),
        height: Number(p.height),
        dimensions_unit: p.dimensions_unit,
        quantity: Number(p.quantity || 1),
      }))
    }

    ratePreview.mutate(payload)
  }

  const res = ratePreview.data
  const errMessage = ratePreview.error instanceof Error ? ratePreview.error.message : null

  return (
    <Card>
      <CardHeader>
        <CardTitle className="text-base">Delhivery Rate Calculator (Read-Only)</CardTitle>
        <CardDescription>
          Compare Surface and Express carrier quotes, volumetric weight, and COD estimates without booking a shipment or mutating orders.
        </CardDescription>
      </CardHeader>
      <CardContent className="flex flex-col gap-5">
        <div className="grid gap-4 md:grid-cols-3">
          <div className="flex flex-col gap-2">
            <Label htmlFor="calc-pickup-loc">Pickup Location</Label>
            <Select value={selectedLocId} onValueChange={handleLocationChange}>
              <SelectTrigger id="calc-pickup-loc">
                <SelectValue placeholder="Select warehouse">
                  {selectedLoc
                    ? `${selectedLoc.name} ${selectedLoc.zipcode ? `(${selectedLoc.zipcode})` : '(No PIN)'}`
                    : 'Select warehouse'}
                </SelectValue>
              </SelectTrigger>
              <SelectContent>
                {stockLocations.map((loc) => (
                  <SelectItem key={loc.id} value={String(loc.id)}>
                    {loc.name} {loc.zipcode ? `(${loc.zipcode})` : '(No PIN)'}
                  </SelectItem>
                ))}
              </SelectContent>
            </Select>
          </div>

          <div className="flex flex-col gap-2">
            <Label htmlFor="calc-origin-pin">Origin PIN</Label>
            <Input
              id="calc-origin-pin"
              value={originPin}
              onChange={(e) => setOriginPin(e.target.value)}
              placeholder="e.g. 110001"
            />
          </div>

          <div className="flex flex-col gap-2">
            <Label htmlFor="calc-dest-pin">Destination PIN</Label>
            <Input
              id="calc-dest-pin"
              value={destinationPin}
              onChange={(e) => setDestinationPin(e.target.value)}
              placeholder="e.g. 400001"
            />
          </div>
        </div>

        <div className="grid gap-4 md:grid-cols-2">
          <div className="flex flex-col gap-2">
            <Label>Parcel Input Mode</Label>
            <RadioGroup
              value={inputMode}
              onValueChange={(v) => setInputMode(v as 'manual' | 'variant')}
              className="flex gap-4"
            >
              <div className="flex items-center gap-2">
                <RadioGroupItem value="manual" id="mode-manual" />
                <Label htmlFor="mode-manual">Custom / Multi-Parcel</Label>
              </div>
              <div className="flex items-center gap-2">
                <RadioGroupItem value="variant" id="mode-variant" />
                <Label htmlFor="mode-variant">Catalog Variant</Label>
              </div>
            </RadioGroup>
          </div>

          <div className="flex flex-col gap-2">
            <Label>Payment Mode</Label>
            <RadioGroup
              value={paymentType}
              onValueChange={(v) => setPaymentType(v as 'Pre-paid' | 'COD')}
              className="flex gap-4"
            >
              <div className="flex items-center gap-2">
                <RadioGroupItem value="Pre-paid" id="pay-prepaid" />
                <Label htmlFor="pay-prepaid">Pre-paid</Label>
              </div>
              <div className="flex items-center gap-2">
                <RadioGroupItem value="COD" id="pay-cod" />
                <Label htmlFor="pay-cod">Cash on Delivery (COD)</Label>
              </div>
            </RadioGroup>
          </div>
        </div>

        {paymentType === 'COD' && (
          <div className="grid gap-4 md:grid-cols-3">
            <div className="flex flex-col gap-2">
              <Label htmlFor="calc-cod-amount">Collectible Order Amount (INR)</Label>
              <Input
                id="calc-cod-amount"
                type="number"
                step="0.01"
                value={codAmount}
                onChange={(e) => setCodAmount(e.target.value)}
              />
            </div>
          </div>
        )}

        {inputMode === 'variant' ? (
          <div className="grid gap-4 md:grid-cols-3">
            <div className="flex flex-col gap-2 md:col-span-2">
              <Label htmlFor="calc-variant">Product Variant</Label>
              <Input
                placeholder="Search by product title or SKU..."
                value={variantSearch}
                onChange={(e) => setVariantSearch(e.target.value)}
              />
              <Select value={variantId} onValueChange={setVariantId}>
                <SelectTrigger id="calc-variant">
                  <SelectValue placeholder="Select a variant">
                    {(() => {
                      const sel = variants.find((v) => String(v.id) === variantId)
                      return sel ? `${sel.product_name} — ${sel.sku || sel.prefixed_id}` : 'Select a variant'
                    })()}
                  </SelectValue>
                </SelectTrigger>
                <SelectContent>
                  {filteredVariants.map((v) => (
                    <SelectItem key={v.id} value={String(v.id)}>
                      {v.product_name} — {v.sku || v.prefixed_id} ({v.options_text || 'Default'})
                    </SelectItem>
                  ))}
                </SelectContent>
              </Select>
            </div>
            <div className="flex flex-col gap-2">
              <Label htmlFor="calc-variant-qty">Quantity</Label>
              <Input
                id="calc-variant-qty"
                type="number"
                min="1"
                value={variantQty}
                onChange={(e) => setVariantQty(e.target.value)}
              />
            </div>
          </div>
        ) : (
          <div className="flex flex-col gap-3">
            {parcels.map((parcel, idx) => (
              <div key={idx} className="grid gap-3 rounded-md border p-3 md:grid-cols-7">
                <div className="flex flex-col gap-1">
                  <Label className="text-xs">Weight</Label>
                  <Input
                    type="number"
                    step="0.01"
                    value={parcel.weight}
                    onChange={(e) => updateParcel(idx, 'weight', e.target.value)}
                  />
                </div>
                <div className="flex flex-col gap-1">
                  <Label className="text-xs">Unit</Label>
                  <Select
                    value={parcel.weight_unit}
                    onValueChange={(v) => updateParcel(idx, 'weight_unit', v)}
                  >
                    <SelectTrigger>
                      <SelectValue />
                    </SelectTrigger>
                    <SelectContent>
                      <SelectItem value="g">g</SelectItem>
                      <SelectItem value="kg">kg</SelectItem>
                    </SelectContent>
                  </Select>
                </div>
                <div className="flex flex-col gap-1">
                  <Label className="text-xs">Length</Label>
                  <Input
                    type="number"
                    step="0.01"
                    value={parcel.length}
                    onChange={(e) => updateParcel(idx, 'length', e.target.value)}
                  />
                </div>
                <div className="flex flex-col gap-1">
                  <Label className="text-xs">Breadth</Label>
                  <Input
                    type="number"
                    step="0.01"
                    value={parcel.breadth}
                    onChange={(e) => updateParcel(idx, 'breadth', e.target.value)}
                  />
                </div>
                <div className="flex flex-col gap-1">
                  <Label className="text-xs">Height</Label>
                  <Input
                    type="number"
                    step="0.01"
                    value={parcel.height}
                    onChange={(e) => updateParcel(idx, 'height', e.target.value)}
                  />
                </div>
                <div className="flex flex-col gap-1">
                  <Label className="text-xs">Dim Unit</Label>
                  <Select
                    value={parcel.dimensions_unit}
                    onValueChange={(v) => updateParcel(idx, 'dimensions_unit', v)}
                  >
                    <SelectTrigger>
                      <SelectValue />
                    </SelectTrigger>
                    <SelectContent>
                      <SelectItem value="cm">cm</SelectItem>
                      <SelectItem value="mm">mm</SelectItem>
                      <SelectItem value="in">in</SelectItem>
                    </SelectContent>
                  </Select>
                </div>
                <div className="flex items-end gap-2">
                  <div className="flex flex-1 flex-col gap-1">
                    <Label className="text-xs">Qty</Label>
                    <Input
                      type="number"
                      min="1"
                      value={parcel.quantity}
                      onChange={(e) => updateParcel(idx, 'quantity', e.target.value)}
                    />
                  </div>
                  {parcels.length > 1 && (
                    <Button
                      type="button"
                      size="sm"
                      variant="ghost"
                      onClick={() => setParcels((prev) => prev.filter((_, i) => i !== idx))}
                    >
                      ×
                    </Button>
                  )}
                </div>
              </div>
            ))}
            <div>
              <Button
                type="button"
                variant="outline"
                size="sm"
                onClick={() =>
                  setParcels((prev) => [
                    ...prev,
                    {
                      weight: '1000',
                      weight_unit: 'g',
                      length: '30',
                      breadth: '20',
                      height: '10',
                      dimensions_unit: 'cm',
                      quantity: '1',
                    },
                  ])
                }
              >
                + Add Parcel
              </Button>
            </div>
          </div>
        )}

        <div className="flex items-center gap-3">
          <Button
            type="button"
            disabled={!configured || ratePreview.isPending}
            onClick={handleCalculate}
          >
            {ratePreview.isPending ? 'Calculating...' : 'Calculate Carrier Rates'}
          </Button>
          {!configured && (
            <span className="text-muted-foreground text-xs">
              Save your Delhivery connection first to enable live rate previews.
            </span>
          )}
        </div>

        {errMessage && (
          <Alert variant="destructive">
            <AlertTitle>Rate Calculation Error</AlertTitle>
            <AlertDescription>{errMessage}</AlertDescription>
          </Alert>
        )}

        {res && (
          <div className="flex flex-col gap-4 rounded-md border p-4">
            <div className="flex flex-wrap items-center gap-2 text-xs">
              <Badge variant={res.origin_serviceable ? 'default' : 'destructive'}>
                Origin {res.origin_pin}: {res.origin_serviceable ? 'Pickup OK' : 'Unserviceable'}
              </Badge>
              <Badge variant={res.destination_serviceable ? 'default' : 'destructive'}>
                Dest {res.destination_pin}: {res.destination_serviceable ? 'Serviceable' : 'Unserviceable'}
              </Badge>
              <Badge variant={res.destination_cod_serviceable ? 'secondary' : 'outline'}>
                COD: {res.destination_cod_serviceable ? 'Available' : 'Unavailable'}
              </Badge>
              <span className="text-muted-foreground">
                Actual: {res.parcel.total_actual_weight_grams}g · Volumetric: {res.parcel.total_volumetric_weight_grams}g · Chargeable: {res.parcel.total_chargeable_weight_grams}g (Divisor {res.volumetric_divisor})
              </span>
            </div>

            <div className="grid gap-4 md:grid-cols-2">
              {(['surface', 'express'] as const).map((mode) => {
                const quote = res[mode]
                const label = mode === 'surface' ? 'Delhivery Surface' : 'Delhivery Express (Air)'
                return (
                  <Card key={mode}>
                    <CardHeader className="pb-2">
                      <CardTitle className="flex items-center justify-between text-sm">
                        <span>{label}</span>
                        <Badge variant={quote?.available ? 'default' : 'secondary'}>
                          {quote?.available ? `₹${Number(quote.total_amount ?? 0).toFixed(2)}` : 'Unavailable'}
                        </Badge>
                      </CardTitle>
                      <CardDescription className="text-xs">
                        {quote?.source ? `Source: ${quote.source}` : 'Service disabled or unquoted'}
                        {quote?.http_status != null && ` · HTTP ${quote.http_status}`}
                        {quote?.packaging_type && ` · pkg=${quote.packaging_type}`}
                        {quote?.estimated_transit_days != null && ` · Est. ${quote.estimated_transit_days} days`}
                      </CardDescription>
                    </CardHeader>
                    {quote?.error_message && !quote?.available && (
                      <CardContent className="text-destructive text-xs">
                        {quote.error_message}
                      </CardContent>
                    )}
                    {quote?.available && (
                      <CardContent className="grid grid-cols-2 gap-1 text-xs">
                        {quote.base_freight != null && (
                          <>
                            <span className="text-muted-foreground">Base Freight (DL)</span>
                            <span className="text-right">₹{Number(quote.base_freight).toFixed(2)}</span>
                          </>
                        )}
                        {quote.diesel_surcharge != null && Number(quote.diesel_surcharge) > 0 && (
                          <>
                            <span className="text-muted-foreground">Diesel Surcharge (DPH)</span>
                            <span className="text-right">₹{Number(quote.diesel_surcharge).toFixed(2)}</span>
                          </>
                        )}
                        {quote.last_mile_surcharge != null && Number(quote.last_mile_surcharge) > 0 && (
                          <>
                            <span className="text-muted-foreground">Last Mile (LM)</span>
                            <span className="text-right">₹{Number(quote.last_mile_surcharge).toFixed(2)}</span>
                          </>
                        )}
                        {quote.peak_surcharge != null && Number(quote.peak_surcharge) > 0 && (
                          <>
                            <span className="text-muted-foreground">Peak Surcharge</span>
                            <span className="text-right">₹{Number(quote.peak_surcharge).toFixed(2)}</span>
                          </>
                        )}
                        {quote.cod_fee != null && Number(quote.cod_fee) > 0 && (
                          <>
                            <span className="text-muted-foreground">
                              Carrier COD ({quote.cod_amount_aware ? 'Amount-Aware' : 'Fixed B2C'})
                            </span>
                            <span className="text-right">₹{Number(quote.cod_fee).toFixed(2)}</span>
                          </>
                        )}
                        {quote.fuel_surcharge != null && Number(quote.fuel_surcharge) > 0 && (
                          <>
                            <span className="text-muted-foreground">Fuel Surcharge</span>
                            <span className="text-right">₹{Number(quote.fuel_surcharge).toFixed(2)}</span>
                          </>
                        )}
                        {quote.gross_amount != null && (
                          <>
                            <span className="text-muted-foreground">Gross Amount</span>
                            <span className="text-right">₹{Number(quote.gross_amount).toFixed(2)}</span>
                          </>
                        )}
                        {quote.tax != null && Number(quote.tax) > 0 && (
                          <>
                            <span className="text-muted-foreground">
                              GST{quote.cgst != null || quote.sgst != null ? ` (CGST ₹${Number(quote.cgst ?? 0).toFixed(2)} + SGST ₹${Number(quote.sgst ?? 0).toFixed(2)})` : ''}
                            </span>
                            <span className="text-right">₹{Number(quote.tax).toFixed(2)}</span>
                          </>
                        )}
                      </CardContent>
                    )}
                  </Card>
                )
              })}
            </div>

            {res.cod_pricing && (
              <div className="rounded-md bg-muted/50 p-3 text-xs">
                <strong>Merchant COD Policy Estimate ({res.cod_pricing.mode}):</strong>{' '}
                Customer COD Fee ₹{res.cod_pricing.customer_cod_fee ?? '0.00'} · Collectible Total ₹
                {res.cod_pricing.collectible_amount ?? '0.00'}
                {!res.cod_pricing.eligible && res.cod_pricing.ineligible_reason && (
                  <span className="text-destructive ml-2">({res.cod_pricing.ineligible_reason})</span>
                )}
              </div>
            )}

            <p className="text-muted-foreground text-xs">
              Quoted at {res.quote_timestamp} · Valid until {res.quote_expires_at} ({res.quote_ttl_seconds}s TTL)
            </p>
          </div>
        )}
      </CardContent>
    </Card>
  )
}
