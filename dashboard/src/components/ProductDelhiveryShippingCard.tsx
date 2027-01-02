import {
  Alert,
  AlertDescription,
  Badge,
  Button,
  Card,
  CardContent,
  CardDescription,
  CardHeader,
  CardTitle,
  Checkbox,
  Dialog,
  DialogContent,
  DialogDescription,
  DialogFooter,
  DialogHeader,
  DialogTitle,
  Input,
  Label,
  Select,
  SelectContent,
  SelectItem,
  SelectTrigger,
  SelectValue,
  Switch,
} from '@spree/dashboard-ui'
import { useState } from 'react'
import {
  useDelhiveryProductShipping,
  useDelhiveryRatePreview,
  useUpdateDelhiveryProductShipping,
} from '../hooks/use-delhivery'

export function ProductDelhiveryShippingCard({
  product,
}: {
  product?: { id?: string; name?: string }
}) {
  const productId = product?.id
  const shippingQuery = useDelhiveryProductShipping(productId)
  const updateMutation = useUpdateDelhiveryProductShipping(productId)
  const ratePreview = useDelhiveryRatePreview()

  const [modalOpen, setModalOpen] = useState(false)
  const [previewPin, setPreviewPin] = useState('')
  const [previewVariantId, setPreviewVariantId] = useState<string>('')
  const [saveMsg, setSaveMsg] = useState<string | null>(null)

  if (!productId) return null

  const data = shippingQuery.data
  const variants = data?.variants ?? []
  const specs = data?.specifications ?? []
  const readyCount = variants.filter((v) => v.readiness_bucket === 'ready' || v.readiness_bucket === 'overridden').length
  const missingCount = variants.filter((v) => v.readiness_bucket === 'missing').length
  const conflictCount = variants.filter((v) => v.conflict).length

  async function handleUpdateProductDefaults(patch: Partial<{ cod_eligibility: string; surface_enabled: boolean; express_enabled: boolean }>) {
    if (!data) return
    setSaveMsg(null)
    await updateMutation.mutateAsync({
      product_defaults: {
        ...data.product_defaults,
        ...patch,
      },
    })
    setSaveMsg('Product shipping defaults saved.')
  }

  async function handleVariantUpdate(variantId: number, patch: { shipping_specification_id?: number | null; locked?: boolean; cod_eligibility?: string }) {
    setSaveMsg(null)
    await updateMutation.mutateAsync({
      variants: [{ id: variantId, ...patch }],
    })
    setSaveMsg('Variant shipping configuration updated.')
  }

  function handleRunQuotePreview() {
    const targetId = Number(previewVariantId || variants[0]?.id)
    if (!targetId || !previewPin.trim()) return
    ratePreview.mutate({
      variant_id: targetId,
      destination_pin: previewPin.trim(),
      quantity: 1,
      payment_type: 'Pre-paid',
    })
  }

  return (
    <>
      <Card>
        <CardHeader className="pb-2">
          <CardTitle className="flex items-center justify-between text-sm">
            <span>Shipping &amp; Packaging</span>
            <Badge variant={missingCount > 0 ? 'secondary' : 'default'}>
              {readyCount} / {variants.length} Ready
            </Badge>
          </CardTitle>
          <CardDescription className="text-xs">
            Delhivery specifications, service eligibility, and COD policy.
          </CardDescription>
        </CardHeader>
        <CardContent className="flex flex-col gap-3 text-xs">
          {shippingQuery.isLoading ? (
            <p className="text-muted-foreground">Loading shipping status...</p>
          ) : data ? (
            <>
              <div className="flex flex-wrap gap-1.5">
                <Badge variant="outline">COD: {data.product_defaults.cod_eligibility}</Badge>
                <Badge variant="outline">
                  {[data.product_defaults.surface_enabled && 'Surface', data.product_defaults.express_enabled && 'Express']
                    .filter(Boolean)
                    .join(' + ') || 'No services'}
                </Badge>
                {conflictCount > 0 && <Badge variant="destructive">{conflictCount} conflict(s)</Badge>}
              </div>
              <div className="text-muted-foreground">
                Store COD strategy: <strong>{data.store_cod_strategy.mode}</strong>
                {data.store_cod_strategy.mode === 'fixed' ? ` (₹${data.store_cod_strategy.cod_surcharge})` : ''}
              </div>
              <Button type="button" size="sm" variant="outline" onClick={() => setModalOpen(true)}>
                Configure Variants &amp; Preview Rate
              </Button>
            </>
          ) : (
            <p className="text-muted-foreground">Delhivery shipping details unavailable.</p>
          )}
        </CardContent>
      </Card>

      <Dialog open={modalOpen} onOpenChange={setModalOpen}>
        <DialogContent className="max-w-4xl">
          <DialogHeader>
            <DialogTitle>Shipping &amp; Packaging — {data?.product.name ?? product?.name}</DialogTitle>
            <DialogDescription>
              Manage product-level service &amp; COD defaults, variant packaging overrides, and live carrier quote previews.
            </DialogDescription>
          </DialogHeader>

          {saveMsg && (
            <Alert>
              <AlertDescription>{saveMsg}</AlertDescription>
            </Alert>
          )}

          {data && (
            <div className="flex flex-col gap-4">
              <div className="grid gap-3 rounded-md border p-3 md:grid-cols-3">
                <div className="flex flex-col gap-1">
                  <Label className="text-xs">Product COD Eligibility</Label>
                  <Select
                    value={data.product_defaults.cod_eligibility}
                    onValueChange={(v) => handleUpdateProductDefaults({ cod_eligibility: v })}
                  >
                    <SelectTrigger>
                      <SelectValue />
                    </SelectTrigger>
                    <SelectContent>
                      <SelectItem value="inherit">Inherit Store Policy</SelectItem>
                      <SelectItem value="allow">Allow COD</SelectItem>
                      <SelectItem value="disallow">Disallow COD</SelectItem>
                    </SelectContent>
                  </Select>
                </div>
                <label className="flex items-center justify-between rounded-md border px-3 py-2 text-xs">
                  <span>Surface Eligible</span>
                  <Switch
                    checked={data.product_defaults.surface_enabled}
                    onCheckedChange={(v) => handleUpdateProductDefaults({ surface_enabled: v })}
                  />
                </label>
                <label className="flex items-center justify-between rounded-md border px-3 py-2 text-xs">
                  <span>Express Eligible</span>
                  <Switch
                    checked={data.product_defaults.express_enabled}
                    onCheckedChange={(v) => handleUpdateProductDefaults({ express_enabled: v })}
                  />
                </label>
              </div>

              <div className="max-h-72 overflow-y-auto rounded-md border">
                <table className="w-full text-left text-xs">
                  <thead className="border-b bg-muted/50">
                    <tr>
                      <th className="p-2">Variant / SKU</th>
                      <th className="p-2">Measurements</th>
                      <th className="p-2">Specification</th>
                      <th className="p-2">Lock</th>
                      <th className="p-2">COD</th>
                    </tr>
                  </thead>
                  <tbody className="divide-y">
                    {variants.map((v) => (
                      <tr key={v.id}>
                        <td className="p-2">
                          <div className="font-mono font-medium">{v.sku || `#${v.id}`}</div>
                          <div className="text-muted-foreground">{v.options_text || 'Default'}</div>
                        </td>
                        <td className="p-2 font-mono">
                          {v.weight ? `${v.weight} ${v.weight_unit}` : '—'} ·{' '}
                          {v.depth && v.width && v.height ? `${v.depth}×${v.width}×${v.height} ${v.dimensions_unit}` : '—'}
                        </td>
                        <td className="p-2">
                          <Select
                            value={v.specification_id ? String(v.specification_id) : 'auto'}
                            onValueChange={(val) =>
                              handleVariantUpdate(v.id, {
                                shipping_specification_id: val === 'auto' ? null : Number(val),
                                locked: val === 'auto' ? false : v.locked,
                              })
                            }
                          >
                            <SelectTrigger className="h-8 w-44 text-xs">
                              <SelectValue>
                                {v.specification_code ? `${v.specification_code} (${v.assignment_source})` : 'Automatic (Rules)'}
                              </SelectValue>
                            </SelectTrigger>
                            <SelectContent>
                              <SelectItem value="auto">Automatic (Rules)</SelectItem>
                              {specs.map((s) => (
                                <SelectItem key={s.id} value={String(s.id)}>
                                  {s.code} — {s.name}
                                </SelectItem>
                              ))}
                            </SelectContent>
                          </Select>
                        </td>
                        <td className="p-2">
                          <Checkbox
                            checked={v.locked}
                            disabled={!v.specification_id}
                            onCheckedChange={(checked) => handleVariantUpdate(v.id, { locked: Boolean(checked) })}
                          />
                        </td>
                        <td className="p-2">
                          <Select
                            value={v.cod_eligibility}
                            onValueChange={(val) => handleVariantUpdate(v.id, { cod_eligibility: val })}
                          >
                            <SelectTrigger className="h-8 w-28 text-xs">
                              <SelectValue />
                            </SelectTrigger>
                            <SelectContent>
                              <SelectItem value="inherit">Inherit</SelectItem>
                              <SelectItem value="allow">Allow</SelectItem>
                              <SelectItem value="disallow">Disallow</SelectItem>
                            </SelectContent>
                          </Select>
                        </td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              </div>

              <div className="flex flex-wrap items-end gap-2 rounded-md border p-3">
                <div className="flex flex-col gap-1">
                  <Label className="text-xs">Variant</Label>
                  <Select value={previewVariantId || String(variants[0]?.id ?? '')} onValueChange={setPreviewVariantId}>
                    <SelectTrigger className="w-48">
                      <SelectValue placeholder="Select variant">
                        {variants.find((v) => String(v.id) === (previewVariantId || String(variants[0]?.id ?? '')))?.sku || 'Variant'}
                      </SelectValue>
                    </SelectTrigger>
                    <SelectContent>
                      {variants.map((v) => (
                        <SelectItem key={v.id} value={String(v.id)}>
                          {v.sku || `#${v.id}`}
                        </SelectItem>
                      ))}
                    </SelectContent>
                  </Select>
                </div>
                <div className="flex flex-col gap-1">
                  <Label className="text-xs">Destination PIN</Label>
                  <Input
                    placeholder="e.g. 400001"
                    value={previewPin}
                    onChange={(e) => setPreviewPin(e.target.value)}
                    className="w-36"
                  />
                </div>
                <Button type="button" size="sm" disabled={!previewPin.trim() || ratePreview.isPending} onClick={handleRunQuotePreview}>
                  {ratePreview.isPending ? 'Checking...' : 'Preview Live Rate'}
                </Button>
                {ratePreview.data && (
                  <div className="w-full text-xs text-muted-foreground">
                    Chargeable: <strong>{ratePreview.data.parcel.total_chargeable_weight_grams} g</strong> · Surface:{' '}
                    <strong>{ratePreview.data.surface?.available ? `₹${ratePreview.data.surface.total_amount}` : 'Unavailable'}</strong> · Express:{' '}
                    <strong>{ratePreview.data.express?.available ? `₹${ratePreview.data.express.total_amount}` : 'Unavailable'}</strong>
                  </div>
                )}
              </div>
            </div>
          )}

          <DialogFooter>
            <Button type="button" variant="outline" onClick={() => setModalOpen(false)}>
              Close
            </Button>
          </DialogFooter>
        </DialogContent>
      </Dialog>
    </>
  )
}
