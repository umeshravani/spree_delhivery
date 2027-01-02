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
  Textarea,
} from '@spree/dashboard-ui'
import { useState } from 'react'
import {
  type DelhiveryMeasurementCoverageResponse,
  useAssignDelhiveryPackaging,
  useImportDelhiveryPackagingCsv,
} from '../hooks/use-delhivery'

interface PackagingProfilesSectionProps {
  coverage?: DelhiveryMeasurementCoverageResponse
  filter: string
  searchQuery: string
  onFilterChange: (next: string) => void
  onSearchChange: (next: string) => void
}

const READINESS_LABELS: Record<string, { label: string; variant: 'default' | 'secondary' | 'outline' | 'destructive' }> = {
  fully_packed_parcel: { label: 'Verified Packed Parcel', variant: 'default' },
  verified_carton_profile: { label: 'Verified Carton Profile', variant: 'default' },
  estimated_packaging: { label: 'Estimated Packaging', variant: 'secondary' },
  bare_product: { label: 'Bare Product', variant: 'outline' },
  unresolved: { label: 'Unresolved', variant: 'destructive' },
}

export function PackagingProfilesSection({
  coverage,
  filter,
  searchQuery,
  onFilterChange,
  onSearchChange,
}: PackagingProfilesSectionProps) {
  const [selectedIds, setSelectedIds] = useState<number[]>([])
  const [bulkCartonId, setBulkCartonId] = useState<string>('none')
  const [bulkBasis, setBulkBasis] = useState<string>('keep')
  const [bulkMsg, setBulkMsg] = useState<string | null>(null)
  const [csvOpen, setCsvOpen] = useState(false)
  const [csvContent, setCsvContent] = useState('')

  const assignMutation = useAssignDelhiveryPackaging()
  const csvMutation = useImportDelhiveryPackagingCsv()

  const variants = coverage?.variants ?? []
  const packageTypes = coverage?.package_types ?? []
  const breakdown = coverage?.readiness_breakdown ?? {}

  function toggleSelect(id: number) {
    setSelectedIds((prev) => (prev.includes(id) ? prev.filter((x) => x !== id) : [...prev, id]))
  }

  function toggleAll() {
    if (selectedIds.length === variants.length) {
      setSelectedIds([])
    } else {
      setSelectedIds(variants.map((v) => v.id))
    }
  }

  async function handleBulkAssign() {
    if (selectedIds.length === 0) return
    setBulkMsg(null)
    const res = await assignMutation.mutateAsync({
      variant_ids: selectedIds,
      carton_package_type_id: bulkCartonId === 'none' ? null : Number(bulkCartonId),
      shipping_measurement_basis: bulkBasis === 'keep' ? undefined : bulkBasis,
      dry_run: false,
    })
    setBulkMsg(`Updated packaging configuration for ${res.updated_count} variants.`)
    setSelectedIds([])
  }

  async function handleCsvValidate(dryRun: boolean) {
    if (!csvContent.trim()) return
    await csvMutation.mutateAsync({ csv_content: csvContent, dry_run: dryRun })
  }

  return (
    <div className="flex flex-col gap-6">
      <div className="grid gap-3 md:grid-cols-5">
        {Object.entries(READINESS_LABELS).map(([key, meta]) => (
          <Card key={key}>
            <CardHeader className="pb-2">
              <CardDescription className="text-xs">{meta.label}</CardDescription>
              <CardTitle className="text-xl">{breakdown[key] ?? 0}</CardTitle>
            </CardHeader>
          </Card>
        ))}
      </div>

      <Card>
        <CardHeader>
          <CardTitle className="text-base">Native Spree Carton Package Types</CardTitle>
          <CardDescription>
            Outer carton dimensions and tare weights configured in Spree Package Types are applied automatically without double-counting protective allowances.
          </CardDescription>
        </CardHeader>
        <CardContent>
          {packageTypes.length === 0 ? (
            <p className="text-muted-foreground text-sm">
              No Spree Package Types configured for this store yet. Create carton profiles in Settings → Package Types.
            </p>
          ) : (
            <div className="overflow-x-auto">
              <table className="w-full text-sm">
                <thead>
                  <tr className="border-b text-left text-muted-foreground text-xs">
                    <th className="py-2 pr-4">Name</th>
                    <th className="py-2 pr-4">Kind</th>
                    <th className="py-2 pr-4">Outer Dimensions</th>
                    <th className="py-2 pr-4">Tare Weight</th>
                    <th className="py-2">Max Weight</th>
                  </tr>
                </thead>
                <tbody>
                  {packageTypes.map((pt) => (
                    <tr key={pt.id} className="border-b last:border-0">
                      <td className="py-2 pr-4 font-medium">
                        {pt.name} {pt.default && <Badge variant="secondary">Default</Badge>}
                      </td>
                      <td className="py-2 pr-4">{pt.kind}</td>
                      <td className="py-2 pr-4">
                        {pt.length && pt.width && pt.height
                          ? `${pt.length} × ${pt.width} × ${pt.height} ${pt.dimensions_unit || 'cm'}`
                          : 'Incomplete'}
                      </td>
                      <td className="py-2 pr-4">
                        {pt.weight != null ? `${pt.weight} ${pt.weight_unit || 'g'}` : '0 g'}
                      </td>
                      <td className="py-2">
                        {pt.max_weight != null ? `${pt.max_weight} ${pt.weight_unit || 'g'}` : '—'}
                      </td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          )}
        </CardContent>
      </Card>

      <Card>
        <CardHeader className="flex flex-col gap-3 md:flex-row md:items-center md:justify-between">
          <div>
            <CardTitle className="text-base">Variant Measurement & Carton Assignment</CardTitle>
            <CardDescription>
              Inspect measured vs estimated vs unresolved variants, bulk-assign cartons, or export/import CSV.
            </CardDescription>
          </div>
          <div className="flex flex-wrap gap-2">
            <Button
              type="button"
              variant="outline"
              size="sm"
              onClick={() => window.open('/api/v3/admin/delhivery/export_packaging_csv', '_blank')}
            >
              Export CSV
            </Button>
            <Button type="button" variant="outline" size="sm" onClick={() => setCsvOpen(true)}>
              Import CSV
            </Button>
          </div>
        </CardHeader>
        <CardContent className="flex flex-col gap-4">
          <div className="flex flex-wrap items-center gap-3">
            <Input
              className="max-w-xs"
              placeholder="Search SKU or product..."
              value={searchQuery}
              onChange={(e) => onSearchChange(e.target.value)}
            />
            <Select value={filter} onValueChange={onFilterChange}>
              <SelectTrigger className="w-48">
                <SelectValue />
              </SelectTrigger>
              <SelectContent>
                <SelectItem value="all">All Variants</SelectItem>
                <SelectItem value="unresolved">Unresolved Only</SelectItem>
                <SelectItem value="bare_product">Bare Product Only</SelectItem>
                <SelectItem value="verified">Verified Only</SelectItem>
              </SelectContent>
            </Select>
          </div>

          {selectedIds.length > 0 && (
            <div className="flex flex-wrap items-end gap-3 rounded-md border bg-muted/40 p-3">
              <div className="text-sm font-medium">{selectedIds.length} selected</div>
              <div className="flex flex-col gap-1">
                <Label className="text-xs">Carton Package Type</Label>
                <Select value={bulkCartonId} onValueChange={setBulkCartonId}>
                  <SelectTrigger className="w-52">
                    <SelectValue />
                  </SelectTrigger>
                  <SelectContent>
                    <SelectItem value="none">Clear Carton Assignment</SelectItem>
                    {packageTypes.map((pt) => (
                      <SelectItem key={pt.id} value={String(pt.id)}>
                        {pt.name}
                      </SelectItem>
                    ))}
                  </SelectContent>
                </Select>
              </div>
              <div className="flex flex-col gap-1">
                <Label className="text-xs">Measurement Basis</Label>
                <Select value={bulkBasis} onValueChange={setBulkBasis}>
                  <SelectTrigger className="w-52">
                    <SelectValue />
                  </SelectTrigger>
                  <SelectContent>
                    <SelectItem value="keep">Keep Existing Basis</SelectItem>
                    <SelectItem value="bare_product_measurements">Bare Product Measurements</SelectItem>
                    <SelectItem value="packed_parcel">Fully Packed Parcel</SelectItem>
                  </SelectContent>
                </Select>
              </div>
              <Button
                type="button"
                size="sm"
                disabled={assignMutation.isPending}
                onClick={handleBulkAssign}
              >
                {assignMutation.isPending ? 'Applying...' : 'Apply Bulk Assignment'}
              </Button>
            </div>
          )}

          {bulkMsg && (
            <Alert>
              <AlertTitle>Bulk Packaging Updated</AlertTitle>
              <AlertDescription>{bulkMsg}</AlertDescription>
            </Alert>
          )}

          <div className="overflow-x-auto">
            <table className="w-full text-sm">
              <thead>
                <tr className="border-b text-left text-muted-foreground text-xs">
                  <th className="py-2 pr-3">
                    <Checkbox
                      checked={variants.length > 0 && selectedIds.length === variants.length}
                      onCheckedChange={toggleAll}
                    />
                  </th>
                  <th className="py-2 pr-4">Product / Variant</th>
                  <th className="py-2 pr-4">SKU</th>
                  <th className="py-2 pr-4">Weight</th>
                  <th className="py-2 pr-4">Dimensions</th>
                  <th className="py-2">Readiness</th>
                </tr>
              </thead>
              <tbody>
                {variants.map((v) => {
                  const meta = READINESS_LABELS[v.readiness_status] ?? READINESS_LABELS.unresolved
                  return (
                    <tr key={v.id} className="border-b last:border-0">
                      <td className="py-2 pr-3">
                        <Checkbox
                          checked={selectedIds.includes(v.id)}
                          onCheckedChange={() => toggleSelect(v.id)}
                        />
                      </td>
                      <td className="py-2 pr-4">
                        <div className="font-medium">{v.product_name}</div>
                        <div className="text-muted-foreground text-xs">{v.options_text || 'Default'}</div>
                      </td>
                      <td className="py-2 pr-4 font-mono text-xs">{v.sku || '—'}</td>
                      <td className="py-2 pr-4">
                        {v.weight != null && v.weight > 0 ? `${v.weight} ${v.weight_unit}` : 'Missing'}
                      </td>
                      <td className="py-2 pr-4">
                        {v.depth && v.width && v.height
                          ? `${v.depth} × ${v.width} × ${v.height} ${v.dimensions_unit}`
                          : 'Missing'}
                      </td>
                      <td className="py-2">
                        <Badge variant={meta.variant}>{meta.label}</Badge>
                      </td>
                    </tr>
                  )
                })}
              </tbody>
            </table>
          </div>
        </CardContent>
      </Card>

      <Dialog open={csvOpen} onOpenChange={setCsvOpen}>
        <DialogContent className="max-w-2xl">
          <DialogHeader>
            <DialogTitle>Import Packaging Measurements CSV</DialogTitle>
            <DialogDescription>
              Paste CSV exported from Delhivery Packaging Profiles. Run Dry-Run Validation before applying changes.
            </DialogDescription>
          </DialogHeader>
          <div className="flex flex-col gap-3">
            <Textarea
              rows={8}
              placeholder="variant_id,sku,product_name,options_text,weight,weight_unit,height,width,depth,dimensions_unit,carton_package_type_id,measurement_basis"
              value={csvContent}
              onChange={(e) => setCsvContent(e.target.value)}
            />
            {csvMutation.data && (
              <Alert variant={csvMutation.data.valid ? 'default' : 'destructive'}>
                <AlertTitle>
                  {csvMutation.data.valid
                    ? csvMutation.data.dry_run
                      ? `Dry-Run Passed (${csvMutation.data.candidate_count} variants ready)`
                      : `Imported ${csvMutation.data.updated_count} variants`
                    : 'CSV Validation Failed'}
                </AlertTitle>
                {csvMutation.data.errors.length > 0 && (
                  <AlertDescription>
                    <ul className="list-disc pl-4 text-xs">
                      {csvMutation.data.errors.slice(0, 8).map((err, i) => (
                        <li key={i}>{err}</li>
                      ))}
                    </ul>
                  </AlertDescription>
                )}
              </Alert>
            )}
          </div>
          <DialogFooter>
            <Button
              type="button"
              variant="outline"
              disabled={csvMutation.isPending || !csvContent.trim()}
              onClick={() => handleCsvValidate(true)}
            >
              Dry-Run Validate
            </Button>
            <Button
              type="button"
              disabled={csvMutation.isPending || !csvContent.trim()}
              onClick={() => handleCsvValidate(false)}
            >
              Apply CSV Import
            </Button>
          </DialogFooter>
        </DialogContent>
      </Dialog>
    </div>
  )
}
