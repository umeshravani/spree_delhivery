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
  Tabs,
  TabsContent,
  TabsList,
  TabsTrigger,
  Textarea,
} from '@spree/dashboard-ui'
import { useState } from 'react'
import {
  type DelhiveryMeasurementCoverageResponse,
  type DelhiveryRuleImpactPreview,
  useAssignDelhiveryPackaging,
  useBulkAssignDelhiverySpecification,
  useCreateDelhiveryPackagingRule,
  useCreateDelhiverySpecification,
  useDeleteDelhiveryPackagingRule,
  useDelhiveryGroupedCoverage,
  useDelhiveryPackagingSpecs,
  useImportDelhiveryPackagingCsv,
  useImportDelhiveryPortablePackaging,
  usePreviewDelhiveryRuleImpact,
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
  const [subTab, setSubTab] = useState<'specs' | 'library' | 'rules' | 'coverage'>('specs')
  const [selectedIds, setSelectedIds] = useState<number[]>([])
  const [bulkCartonId, setBulkCartonId] = useState<string>('none')
  const [bulkBasis, setBulkBasis] = useState<string>('keep')
  const [bulkMsg, setBulkMsg] = useState<string | null>(null)
  const [csvOpen, setCsvOpen] = useState(false)
  const [csvContent, setCsvContent] = useState('')

  // P4.4B Specifications state
  const [specCode, setSpecCode] = useState('')
  const [specName, setSpecName] = useState('')
  const [specIpkgType, setSpecIpkgType] = useState('box')
  const [specPackageTypeId, setSpecPackageTypeId] = useState('none')
  const [specLength, setSpecLength] = useState('')
  const [specBreadth, setSpecBreadth] = useState('')
  const [specHeight, setSpecHeight] = useState('')
  const [specWeight, setSpecWeight] = useState('')
  const [specTare, setSpecTare] = useState('0')
  const [specMsg, setSpecMsg] = useState<string | null>(null)

  // P4.4B Rules state
  const [ruleName, setRuleName] = useState('')
  const [rulePriority, setRulePriority] = useState('100')
  const [ruleSpecId, setRuleSpecId] = useState('')
  const [ruleProductTypeId, setRuleProductTypeId] = useState('any')
  const [ruleOptMaterial, setRuleOptMaterial] = useState('')
  const [ruleOptSize, setRuleOptSize] = useState('')
  const [ruleSkuPrefix, setRuleSkuPrefix] = useState('')
  const [impactPreview, setImpactPreview] = useState<DelhiveryRuleImpactPreview | null>(null)
  const [ruleMsg, setRuleMsg] = useState<string | null>(null)

  // P4.4B Grouped Coverage filters
  const [groupProductTypeId, setGroupProductTypeId] = useState('all')
  const [groupStatus, setGroupStatus] = useState('all')
  const [groupSearch, setGroupSearch] = useState('')
  const [groupAssignSpecId, setGroupAssignSpecId] = useState('')

  // Portable Import/Export modal
  const [portableOpen, setPortableOpen] = useState(false)
  const [portablePayload, setPortablePayload] = useState('')

  const assignMutation = useAssignDelhiveryPackaging()
  const csvMutation = useImportDelhiveryPackagingCsv()
  const specsQuery = useDelhiveryPackagingSpecs()
  const createSpecMutation = useCreateDelhiverySpecification()
  const createRuleMutation = useCreateDelhiveryPackagingRule()
  const deleteRuleMutation = useDeleteDelhiveryPackagingRule()
  const impactMutation = usePreviewDelhiveryRuleImpact()
  const bulkSpecMutation = useBulkAssignDelhiverySpecification()
  const portableImportMutation = useImportDelhiveryPortablePackaging()

  const groupedQuery = useDelhiveryGroupedCoverage({
    product_type_id: groupProductTypeId === 'all' ? undefined : groupProductTypeId,
    status: groupStatus === 'all' ? undefined : groupStatus,
    search: groupSearch.trim() || undefined,
  })

  const variants = coverage?.variants ?? []
  const packageTypes = specsQuery.data?.package_types ?? coverage?.package_types ?? []
  const productTypes = specsQuery.data?.product_types ?? []
  const specifications = specsQuery.data?.specifications ?? []
  const rules = specsQuery.data?.rules ?? []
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

  async function handleCreateSpec() {
    setSpecMsg(null)
    const res = await createSpecMutation.mutateAsync({
      code: specCode.trim(),
      name: specName.trim(),
      packaging_type: specIpkgType,
      package_type_id: specPackageTypeId === 'none' ? null : Number(specPackageTypeId),
      packed_length_cm: specLength,
      packed_breadth_cm: specBreadth,
      packed_height_cm: specHeight,
      packed_weight_grams: specWeight,
      tare_weight_grams: specTare || '0',
      measurement_basis: 'packed_parcel',
    })
    setSpecMsg(`Created specification ${res.specification.code} (v${res.specification.version}).`)
    setSpecCode('')
    setSpecName('')
  }

  function buildRuleDraft(): Record<string, unknown> {
    const matchOptionValues: Record<string, string> = {}
    if (ruleOptMaterial.trim()) matchOptionValues.Material = ruleOptMaterial.trim()
    if (ruleOptSize.trim()) matchOptionValues.Size = ruleOptSize.trim()
    return {
      name: ruleName.trim() || 'Draft Rule',
      priority: Number(rulePriority) || 100,
      shipping_specification_id: Number(ruleSpecId),
      match_product_type_id: ruleProductTypeId === 'any' ? null : Number(ruleProductTypeId),
      match_option_values: matchOptionValues,
      match_sku_prefix: ruleSkuPrefix.trim() || null,
      exclude_digital: true,
      active: true,
    }
  }

  async function handlePreviewRuleImpact() {
    if (!ruleSpecId) return
    setRuleMsg(null)
    const res = await impactMutation.mutateAsync({ rule: buildRuleDraft() })
    setImpactPreview(res)
  }

  async function handleCreateRule() {
    if (!ruleSpecId || !ruleName.trim()) return
    setRuleMsg(null)
    const res = await createRuleMutation.mutateAsync(buildRuleDraft())
    setRuleMsg(`Created rule "${res.rule.name}" -> ${res.rule.specification_code ?? ''}.`)
    setRuleName('')
    setImpactPreview(null)
  }

  async function handleBulkAssignGroup(variantIds: number[]) {
    if (!groupAssignSpecId || variantIds.length === 0) return
    setBulkMsg(null)
    const res = await bulkSpecMutation.mutateAsync({
      shipping_specification_id: Number(groupAssignSpecId),
      variant_ids: variantIds,
      reason: 'grouped_coverage_bulk_assign',
    })
    setBulkMsg(`Assigned specification v${res.version} to ${res.assigned_count} variants.`)
  }

  async function handlePortableImport(dryRun: boolean) {
    if (!portablePayload.trim()) return
    const trimmed = portablePayload.trim()
    if (trimmed.startsWith('{')) {
      await portableImportMutation.mutateAsync({ dry_run: dryRun, payload: JSON.parse(trimmed) })
    } else {
      await portableImportMutation.mutateAsync({ dry_run: dryRun, csv: trimmed })
    }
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

      <Tabs value={subTab} onValueChange={(v) => setSubTab(v as typeof subTab)}>
        <div className="flex flex-wrap items-center justify-between gap-3">
          <TabsList>
            <TabsTrigger value="specs">Shipping Specifications</TabsTrigger>
            <TabsTrigger value="library">Packaging Library</TabsTrigger>
            <TabsTrigger value="rules">Automatic Assignment Rules</TabsTrigger>
            <TabsTrigger value="coverage">Coverage &amp; Exceptions</TabsTrigger>
          </TabsList>

          <div className="flex gap-2">
            <Button
              type="button"
              variant="outline"
              size="sm"
              onClick={() => window.open('/api/v3/admin/delhivery/packaging/export_portable?format_type=json', '_blank')}
            >
              Export JSON
            </Button>
            <Button
              type="button"
              variant="outline"
              size="sm"
              onClick={() => window.open('/api/v3/admin/delhivery/packaging/export_portable?format_type=csv', '_blank')}
            >
              Export CSV
            </Button>
            <Button type="button" variant="outline" size="sm" onClick={() => setPortableOpen(true)}>
              Import JSON / CSV
            </Button>
          </div>
        </div>

        {/* Sub-tab 1: Shipping Specifications */}
        <TabsContent value="specs" className="mt-4 flex flex-col gap-4">
          <Card>
            <CardHeader>
              <CardTitle className="text-base">Versioned Shipping Specifications</CardTitle>
              <CardDescription>
                Reusable packed parcel specifications with outer L×B×H, packed weight, Kinko wire packaging type, and automatic quote-invalidation versioning.
              </CardDescription>
            </CardHeader>
            <CardContent className="flex flex-col gap-4">
              {specMsg && (
                <Alert>
                  <AlertDescription>{specMsg}</AlertDescription>
                </Alert>
              )}

              <div className="grid gap-3 rounded-lg border p-3 md:grid-cols-4">
                <div className="flex flex-col gap-1">
                  <Label className="text-xs">Code</Label>
                  <Input value={specCode} onChange={(e) => setSpecCode(e.target.value)} placeholder="FRAME-18X12" />
                </div>
                <div className="flex flex-col gap-1">
                  <Label className="text-xs">Name</Label>
                  <Input value={specName} onChange={(e) => setSpecName(e.target.value)} placeholder="18x12 Framed Artwork Box" />
                </div>
                <div className="flex flex-col gap-1">
                  <Label className="text-xs">Kinko Type (ipkg_type)</Label>
                  <Select value={specIpkgType} onValueChange={setSpecIpkgType}>
                    <SelectTrigger>
                      <SelectValue />
                    </SelectTrigger>
                    <SelectContent>
                      <SelectItem value="box">box (Standard Box)</SelectItem>
                      <SelectItem value="flyer">flyer (Flyer / Pouch)</SelectItem>
                      <SelectItem value="bagl_box">bagl_box (Bagged Box)</SelectItem>
                      <SelectItem value="empty">empty (Empty)</SelectItem>
                    </SelectContent>
                  </Select>
                </div>
                <div className="flex flex-col gap-1">
                  <Label className="text-xs">Linked Spree PackageType</Label>
                  <Select value={specPackageTypeId} onValueChange={setSpecPackageTypeId}>
                    <SelectTrigger>
                      <SelectValue>
                        {specPackageTypeId === 'none'
                          ? 'None (Custom Outer Dims)'
                          : packageTypes.find((p) => String(p.id) === specPackageTypeId)?.name ?? 'PackageType'}
                      </SelectValue>
                    </SelectTrigger>
                    <SelectContent>
                      <SelectItem value="none">None (Custom Outer Dims)</SelectItem>
                      {packageTypes.map((pt) => (
                        <SelectItem key={pt.id} value={String(pt.id)}>
                          {pt.name}
                        </SelectItem>
                      ))}
                    </SelectContent>
                  </Select>
                </div>
                <div className="flex flex-col gap-1">
                  <Label className="text-xs">Packed Length (cm)</Label>
                  <Input value={specLength} onChange={(e) => setSpecLength(e.target.value)} placeholder="52" />
                </div>
                <div className="flex flex-col gap-1">
                  <Label className="text-xs">Packed Breadth (cm)</Label>
                  <Input value={specBreadth} onChange={(e) => setSpecBreadth(e.target.value)} placeholder="36" />
                </div>
                <div className="flex flex-col gap-1">
                  <Label className="text-xs">Packed Height (cm)</Label>
                  <Input value={specHeight} onChange={(e) => setSpecHeight(e.target.value)} placeholder="6" />
                </div>
                <div className="flex flex-col gap-1">
                  <Label className="text-xs">Packed Weight (g) / Tare (g)</Label>
                  <div className="flex gap-2">
                    <Input value={specWeight} onChange={(e) => setSpecWeight(e.target.value)} placeholder="2400" />
                    <Input value={specTare} onChange={(e) => setSpecTare(e.target.value)} placeholder="350" className="w-24" />
                  </div>
                </div>
                <div className="md:col-span-4 flex justify-end">
                  <Button
                    type="button"
                    size="sm"
                    onClick={handleCreateSpec}
                    disabled={!specCode.trim() || !specName.trim() || createSpecMutation.isPending}
                  >
                    {createSpecMutation.isPending ? 'Creating…' : 'Create Specification'}
                  </Button>
                </div>
              </div>

              <div className="overflow-x-auto rounded-md border">
                <table className="w-full text-left text-xs">
                  <thead className="border-b bg-muted/50">
                    <tr>
                      <th className="p-2.5">Code</th>
                      <th className="p-2.5">Name</th>
                      <th className="p-2.5">Version</th>
                      <th className="p-2.5">Kinko Type</th>
                      <th className="p-2.5">Outer L×B×H (cm)</th>
                      <th className="p-2.5">Packed / Vol / Chargeable</th>
                    </tr>
                  </thead>
                  <tbody className="divide-y">
                    {specifications.map((s) => (
                      <tr key={s.id}>
                        <td className="p-2.5 font-mono font-medium">{s.code}</td>
                        <td className="p-2.5">{s.name}</td>
                        <td className="p-2.5">
                          <Badge variant="secondary">v{s.version}</Badge>
                        </td>
                        <td className="p-2.5 font-mono">{s.packaging_type}</td>
                        <td className="p-2.5 font-mono">
                          {s.packed_length_cm} × {s.packed_breadth_cm} × {s.packed_height_cm}
                        </td>
                        <td className="p-2.5 font-mono">
                          {s.packed_weight_grams}g / {s.volumetric_weight_grams}g / <strong>{s.chargeable_weight_grams}g</strong>
                        </td>
                      </tr>
                    ))}
                    {specifications.length === 0 && (
                      <tr>
                        <td colSpan={6} className="p-4 text-center text-muted-foreground">
                          No shipping specifications yet. Create one above or import a portable JSON/CSV template.
                        </td>
                      </tr>
                    )}
                  </tbody>
                </table>
              </div>
            </CardContent>
          </Card>
        </TabsContent>

        {/* Sub-tab 2: Packaging Library */}
        <TabsContent value="library" className="mt-4">
          <Card>
            <CardHeader>
              <CardTitle className="text-base">Native Spree Carton Package Types</CardTitle>
              <CardDescription>
                Outer carton dimensions and tare weights configured in Spree Package Types are applied automatically without double-counting protective allowances.
              </CardDescription>
            </CardHeader>
            <CardContent>
              {packageTypes.length === 0 ? (
                <p className="text-sm text-muted-foreground">
                  No Spree Package Types configured yet. Create carton package types in Spree Settings → Shipping → Package Types.
                </p>
              ) : (
                <div className="grid gap-3 md:grid-cols-3">
                  {packageTypes.map((pt) => (
                    <div key={pt.id} className="rounded-lg border p-3 text-sm">
                      <div className="flex items-center justify-between font-medium">
                        <span>{pt.name}</span>
                        {pt.default && <Badge variant="secondary">Default</Badge>}
                      </div>
                      <p className="mt-1 font-mono text-xs text-muted-foreground">
                        Outer: {pt.length || '—'} × {pt.width || '—'} × {pt.height || '—'} {pt.dimensions_unit || 'cm'}
                      </p>
                      <p className="font-mono text-xs text-muted-foreground">
                        Tare: {pt.weight || '0'} {pt.weight_unit || 'g'} · Max: {pt.max_weight || '∞'} {pt.weight_unit || 'g'}
                      </p>
                    </div>
                  ))}
                </div>
              )}
            </CardContent>
          </Card>
        </TabsContent>

        {/* Sub-tab 3: Automatic Assignment Rules */}
        <TabsContent value="rules" className="mt-4 flex flex-col gap-4">
          <Card>
            <CardHeader>
              <CardTitle className="text-base">Automatic Assignment Rules</CardTitle>
              <CardDescription>
                Rules resolve deterministically by priority (lowest number wins) and specificity, excluding digital products automatically.
              </CardDescription>
            </CardHeader>
            <CardContent className="flex flex-col gap-4">
              {ruleMsg && (
                <Alert>
                  <AlertDescription>{ruleMsg}</AlertDescription>
                </Alert>
              )}

              <div className="grid gap-3 rounded-lg border p-3 md:grid-cols-3">
                <div className="flex flex-col gap-1">
                  <Label className="text-xs">Rule Name</Label>
                  <Input value={ruleName} onChange={(e) => setRuleName(e.target.value)} placeholder="Framed 18x12 Rule" />
                </div>
                <div className="flex flex-col gap-1">
                  <Label className="text-xs">Priority (lower wins)</Label>
                  <Input value={rulePriority} onChange={(e) => setRulePriority(e.target.value)} placeholder="100" />
                </div>
                <div className="flex flex-col gap-1">
                  <Label className="text-xs">Target Specification</Label>
                  <Select value={ruleSpecId} onValueChange={setRuleSpecId}>
                    <SelectTrigger>
                      <SelectValue placeholder="Select specification">
                        {specifications.find((s) => String(s.id) === ruleSpecId)?.code ?? 'Select specification'}
                      </SelectValue>
                    </SelectTrigger>
                    <SelectContent>
                      {specifications.map((s) => (
                        <SelectItem key={s.id} value={String(s.id)}>
                          {s.code} — {s.name}
                        </SelectItem>
                      ))}
                    </SelectContent>
                  </Select>
                </div>
                <div className="flex flex-col gap-1">
                  <Label className="text-xs">Product Type (optional)</Label>
                  <Select value={ruleProductTypeId} onValueChange={setRuleProductTypeId}>
                    <SelectTrigger>
                      <SelectValue>
                        {ruleProductTypeId === 'any'
                          ? 'Any Product Type'
                          : productTypes.find((pt) => String(pt.id) === ruleProductTypeId)?.name ?? 'Product Type'}
                      </SelectValue>
                    </SelectTrigger>
                    <SelectContent>
                      <SelectItem value="any">Any Product Type</SelectItem>
                      {productTypes.map((pt) => (
                        <SelectItem key={pt.id} value={String(pt.id)}>
                          {pt.name}
                        </SelectItem>
                      ))}
                    </SelectContent>
                  </Select>
                </div>
                <div className="flex flex-col gap-1">
                  <Label className="text-xs">Option: Material / Construction</Label>
                  <Input value={ruleOptMaterial} onChange={(e) => setRuleOptMaterial(e.target.value)} placeholder="Frame" />
                </div>
                <div className="flex flex-col gap-1">
                  <Label className="text-xs">Option: Size &amp; SKU Prefix</Label>
                  <div className="flex gap-2">
                    <Input value={ruleOptSize} onChange={(e) => setRuleOptSize(e.target.value)} placeholder="18 x 12" />
                    <Input value={ruleSkuPrefix} onChange={(e) => setRuleSkuPrefix(e.target.value)} placeholder="SKU-" className="w-28" />
                  </div>
                </div>
                <div className="md:col-span-3 flex justify-end gap-2">
                  <Button
                    type="button"
                    variant="outline"
                    size="sm"
                    onClick={handlePreviewRuleImpact}
                    disabled={!ruleSpecId || impactMutation.isPending}
                  >
                    {impactMutation.isPending ? 'Scanning…' : 'Preview Impact'}
                  </Button>
                  <Button
                    type="button"
                    size="sm"
                    onClick={handleCreateRule}
                    disabled={!ruleSpecId || !ruleName.trim() || createRuleMutation.isPending}
                  >
                    {createRuleMutation.isPending ? 'Saving…' : 'Save Rule'}
                  </Button>
                </div>
              </div>

              {impactPreview && (
                <Alert>
                  <AlertTitle>Impact Preview ({impactPreview.total_variants_scanned} variants scanned)</AlertTitle>
                  <AlertDescription className="text-xs">
                    Matched: <strong>{impactPreview.matched_count}</strong> · Newly Covered: <strong>{impactPreview.newly_covered_count}</strong> ·
                    Reassigned: <strong>{impactPreview.reassigned_count}</strong> · Locked Skipped: <strong>{impactPreview.locked_override_skipped_count}</strong> ·
                    Conflicts: <strong>{impactPreview.conflict_count}</strong>
                  </AlertDescription>
                </Alert>
              )}

              <div className="overflow-x-auto rounded-md border">
                <table className="w-full text-left text-xs">
                  <thead className="border-b bg-muted/50">
                    <tr>
                      <th className="p-2.5">Priority</th>
                      <th className="p-2.5">Rule Name</th>
                      <th className="p-2.5">Conditions</th>
                      <th className="p-2.5">Specification</th>
                      <th className="p-2.5">Actions</th>
                    </tr>
                  </thead>
                  <tbody className="divide-y">
                    {rules.map((r) => (
                      <tr key={r.id}>
                        <td className="p-2.5 font-mono">{r.priority}</td>
                        <td className="p-2.5 font-medium">{r.name}</td>
                        <td className="p-2.5 text-muted-foreground">
                          {[
                            r.match_product_type_name && `Type: ${r.match_product_type_name}`,
                            r.match_sku_prefix && `SKU^: ${r.match_sku_prefix}`,
                            r.match_option_values && Object.keys(r.match_option_values).length > 0 && JSON.stringify(r.match_option_values),
                          ]
                            .filter(Boolean)
                            .join(' · ') || 'Custom'}
                        </td>
                        <td className="p-2.5 font-mono">{r.specification_code}</td>
                        <td className="p-2.5">
                          <Button
                            type="button"
                            variant="ghost"
                            size="sm"
                            onClick={() => deleteRuleMutation.mutate(r.id)}
                          >
                            Delete
                          </Button>
                        </td>
                      </tr>
                    ))}
                    {rules.length === 0 && (
                      <tr>
                        <td colSpan={5} className="p-4 text-center text-muted-foreground">
                          No automatic rules configured yet.
                        </td>
                      </tr>
                    )}
                  </tbody>
                </table>
              </div>
            </CardContent>
          </Card>
        </TabsContent>

        {/* Sub-tab 4: Coverage & Exceptions */}
        <TabsContent value="coverage" className="mt-4 flex flex-col gap-4">
          {/* Grouped Coverage by Construction + Size */}
          <Card>
            <CardHeader>
              <CardTitle className="text-base">Grouped Coverage by Construction &amp; Size</CardTitle>
              <CardDescription>
                Filter across thousands of variants by Product Type, status, or SKU/product search and bulk-assign specifications by construction + size group.
              </CardDescription>
            </CardHeader>
            <CardContent className="flex flex-col gap-4">
              <div className="flex flex-wrap items-end gap-3">
                <div className="flex flex-col gap-1">
                  <Label className="text-xs">Product Type</Label>
                  <Select value={groupProductTypeId} onValueChange={setGroupProductTypeId}>
                    <SelectTrigger className="w-44">
                      <SelectValue>
                        {groupProductTypeId === 'all'
                          ? 'All Product Types'
                          : productTypes.find((pt) => String(pt.id) === groupProductTypeId)?.name ?? 'Product Type'}
                      </SelectValue>
                    </SelectTrigger>
                    <SelectContent>
                      <SelectItem value="all">All Product Types</SelectItem>
                      {productTypes.map((pt) => (
                        <SelectItem key={pt.id} value={String(pt.id)}>
                          {pt.name}
                        </SelectItem>
                      ))}
                    </SelectContent>
                  </Select>
                </div>
                <div className="flex flex-col gap-1">
                  <Label className="text-xs">Status</Label>
                  <Select value={groupStatus} onValueChange={setGroupStatus}>
                    <SelectTrigger className="w-40">
                      <SelectValue />
                    </SelectTrigger>
                    <SelectContent>
                      <SelectItem value="all">All Statuses</SelectItem>
                      <SelectItem value="ready">Rule Ready</SelectItem>
                      <SelectItem value="overridden">Overridden</SelectItem>
                      <SelectItem value="bare_only">Bare Measurements</SelectItem>
                      <SelectItem value="missing">Missing</SelectItem>
                    </SelectContent>
                  </Select>
                </div>
                <Input
                  placeholder="Filter SKU or product..."
                  value={groupSearch}
                  onChange={(e) => setGroupSearch(e.target.value)}
                  className="max-w-xs"
                />
                <div className="flex flex-col gap-1">
                  <Label className="text-xs">Bulk Assign Spec</Label>
                  <Select value={groupAssignSpecId} onValueChange={setGroupAssignSpecId}>
                    <SelectTrigger className="w-48">
                      <SelectValue placeholder="Choose Spec">
                        {specifications.find((s) => String(s.id) === groupAssignSpecId)?.code ?? 'Choose Spec'}
                      </SelectValue>
                    </SelectTrigger>
                    <SelectContent>
                      {specifications.map((s) => (
                        <SelectItem key={s.id} value={String(s.id)}>
                          {s.code} — {s.name}
                        </SelectItem>
                      ))}
                    </SelectContent>
                  </Select>
                </div>
              </div>

              <div className="overflow-x-auto rounded-md border">
                <table className="w-full text-left text-xs">
                  <thead className="border-b bg-muted/50">
                    <tr>
                      <th className="p-2.5">Construction</th>
                      <th className="p-2.5">Size</th>
                      <th className="p-2.5">Variants</th>
                      <th className="p-2.5">Ready / Bare / Missing</th>
                      <th className="p-2.5">Specs</th>
                      <th className="p-2.5">Action</th>
                    </tr>
                  </thead>
                  <tbody className="divide-y">
                    {(groupedQuery.data?.groups ?? []).map((g) => (
                      <tr key={g.group_key}>
                        <td className="p-2.5 font-medium">{g.construction}</td>
                        <td className="p-2.5">{g.size}</td>
                        <td className="p-2.5 font-mono">{g.variant_count}</td>
                        <td className="p-2.5 font-mono">
                          {g.ready_count + g.overridden_count} / {g.bare_only_count} / {g.missing_count}
                        </td>
                        <td className="p-2.5 font-mono">{g.specification_codes.join(', ') || '—'}</td>
                        <td className="p-2.5">
                          <Button
                            type="button"
                            size="sm"
                            variant="outline"
                            disabled={!groupAssignSpecId || bulkSpecMutation.isPending}
                            onClick={() => handleBulkAssignGroup(g.sample_variant_ids)}
                          >
                            Assign Group
                          </Button>
                        </td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              </div>
            </CardContent>
          </Card>

          {/* Existing Variant-Level Packaging & Measurement Coverage Table */}
          <Card>
            <CardHeader>
              <div className="flex flex-wrap items-center justify-between gap-4">
                <div>
                  <CardTitle className="text-base">Variant Packaging &amp; Measurement Coverage</CardTitle>
                  <CardDescription>
                    Inspect variant-level readiness, bare dimensions vs packed parcel basis, and bulk assign cartons.
                  </CardDescription>
                </div>
                <div className="flex gap-2">
                  <Button
                    type="button"
                    variant="outline"
                    size="sm"
                    onClick={() => window.open('/api/v3/admin/delhivery/export_packaging_csv', '_blank')}
                  >
                    Export Variant CSV
                  </Button>
                  <Button type="button" variant="outline" size="sm" onClick={() => setCsvOpen(true)}>
                    Import Variant CSV
                  </Button>
                </div>
              </div>
            </CardHeader>
            <CardContent className="flex flex-col gap-4">
              {bulkMsg && (
                <Alert>
                  <AlertDescription>{bulkMsg}</AlertDescription>
                </Alert>
              )}

              <div className="flex flex-wrap items-center gap-3">
                <Input
                  placeholder="Search SKU or product..."
                  value={searchQuery}
                  onChange={(e) => onSearchChange(e.target.value)}
                  className="max-w-xs"
                />
                <Select value={filter} onValueChange={onFilterChange}>
                  <SelectTrigger className="w-52">
                    <SelectValue />
                  </SelectTrigger>
                  <SelectContent>
                    <SelectItem value="all">All Readiness States</SelectItem>
                    <SelectItem value="unresolved">Unresolved Only</SelectItem>
                    <SelectItem value="bare_product">Bare Product Only</SelectItem>
                    <SelectItem value="verified_carton_profile">Verified Carton Profile</SelectItem>
                    <SelectItem value="fully_packed_parcel">Verified Packed Parcel</SelectItem>
                  </SelectContent>
                </Select>
              </div>

              {selectedIds.length > 0 && (
                <div className="flex flex-wrap items-end gap-3 rounded-lg border bg-muted/40 p-3">
                  <span className="text-sm font-medium">{selectedIds.length} selected</span>
                  <div className="flex flex-col gap-1">
                    <Label className="text-xs">Assign Carton Package Type</Label>
                    <Select value={bulkCartonId} onValueChange={setBulkCartonId}>
                      <SelectTrigger className="w-52">
                        <SelectValue />
                      </SelectTrigger>
                      <SelectContent>
                        <SelectItem value="none">Clear Carton</SelectItem>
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
                        <SelectItem value="keep">Keep Existing</SelectItem>
                        <SelectItem value="bare_product_measurements">Bare Product Measurements</SelectItem>
                        <SelectItem value="packed_parcel">Packed Parcel Measurements</SelectItem>
                      </SelectContent>
                    </Select>
                  </div>
                  <Button type="button" size="sm" onClick={handleBulkAssign} disabled={assignMutation.isPending}>
                    {assignMutation.isPending ? 'Applying...' : 'Apply to Selected'}
                  </Button>
                </div>
              )}

              <div className="overflow-x-auto rounded-md border">
                <table className="w-full text-left text-xs">
                  <thead className="border-b bg-muted/50">
                    <tr>
                      <th className="p-2.5">
                        <Checkbox checked={variants.length > 0 && selectedIds.length === variants.length} onCheckedChange={toggleAll} />
                      </th>
                      <th className="p-2.5">Product / SKU</th>
                      <th className="p-2.5">Options</th>
                      <th className="p-2.5">Weight</th>
                      <th className="p-2.5">Dimensions (L×W×H)</th>
                      <th className="p-2.5">Carton</th>
                      <th className="p-2.5">Status</th>
                    </tr>
                  </thead>
                  <tbody className="divide-y">
                    {variants.map((v) => {
                      const badge = READINESS_LABELS[v.readiness_status] ?? READINESS_LABELS.unresolved
                      return (
                        <tr key={v.id} className="hover:bg-muted/30">
                          <td className="p-2.5">
                            <Checkbox checked={selectedIds.includes(v.id)} onCheckedChange={() => toggleSelect(v.id)} />
                          </td>
                          <td className="p-2.5">
                            <div className="font-medium">{v.product_name}</div>
                            <div className="font-mono text-muted-foreground">{v.sku || `#${v.id}`}</div>
                          </td>
                          <td className="p-2.5 text-muted-foreground">{v.options_text || '—'}</td>
                          <td className="p-2.5 font-mono">
                            {v.weight ? `${v.weight} ${v.weight_unit}` : '—'}
                          </td>
                          <td className="p-2.5 font-mono">
                            {v.depth && v.width && v.height ? `${v.depth}×${v.width}×${v.height} ${v.dimensions_unit}` : '—'}
                          </td>
                          <td className="p-2.5">
                            {packageTypes.find((p) => p.id === v.carton_package_type_id)?.name || '—'}
                          </td>
                          <td className="p-2.5">
                            <Badge variant={badge.variant}>{badge.label}</Badge>
                          </td>
                        </tr>
                      )
                    })}
                    {variants.length === 0 && (
                      <tr>
                        <td colSpan={7} className="p-6 text-center text-muted-foreground">
                          No variants match this filter.
                        </td>
                      </tr>
                    )}
                  </tbody>
                </table>
              </div>
            </CardContent>
          </Card>
        </TabsContent>
      </Tabs>

      {/* Legacy Variant CSV Import Dialog */}
      <Dialog open={csvOpen} onOpenChange={setCsvOpen}>
        <DialogContent className="max-w-2xl">
          <DialogHeader>
            <DialogTitle>Import Variant Packaging CSV</DialogTitle>
            <DialogDescription>
              Paste CSV rows with columns: variant_id, sku, weight, weight_unit, length, width, height, dimensions_unit, carton_package_type_name, measurement_basis. Always dry-run first.
            </DialogDescription>
          </DialogHeader>
          <Textarea
            rows={8}
            value={csvContent}
            onChange={(e) => setCsvContent(e.target.value)}
            placeholder="variant_id,sku,weight,weight_unit,length,width,height,dimensions_unit,carton_package_type_name,measurement_basis"
            className="font-mono text-xs"
          />
          {csvMutation.data && (
            <Alert variant={csvMutation.data.valid ? 'default' : 'destructive'}>
              <AlertTitle>{csvMutation.data.dry_run ? 'Dry Run Result' : 'Import Complete'}</AlertTitle>
              <AlertDescription className="text-xs">
                Candidates: {csvMutation.data.candidate_count} · Updated: {csvMutation.data.updated_count}
                {csvMutation.data.errors.length > 0 && (
                  <ul className="mt-1 list-disc pl-4">
                    {csvMutation.data.errors.map((err, i) => (
                      <li key={i}>{err}</li>
                    ))}
                  </ul>
                )}
              </AlertDescription>
            </Alert>
          )}
          <DialogFooter>
            <Button type="button" variant="outline" onClick={() => handleCsvValidate(true)} disabled={csvMutation.isPending}>
              Dry Run Validate
            </Button>
            <Button
              type="button"
              onClick={() => handleCsvValidate(false)}
              disabled={csvMutation.isPending || !csvMutation.data?.valid}
            >
              Apply Import
            </Button>
          </DialogFooter>
        </DialogContent>
      </Dialog>

      {/* Portable JSON/CSV Import Dialog */}
      <Dialog open={portableOpen} onOpenChange={setPortableOpen}>
        <DialogContent className="max-w-2xl">
          <DialogHeader>
            <DialogTitle>Import Portable Shipping Specifications (JSON / CSV)</DialogTitle>
            <DialogDescription>
              Paste a portable JSON bundle (schema_version 1.0) or CSV specification sheet. Always run Dry Run first.
            </DialogDescription>
          </DialogHeader>
          <Textarea
            rows={8}
            value={portablePayload}
            onChange={(e) => setPortablePayload(e.target.value)}
            placeholder='{"schema_version":"1.0","specifications":[],"rules":[]}'
            className="font-mono text-xs"
          />
          {portableImportMutation.data && (
            <Alert variant={portableImportMutation.data.errors.length === 0 ? 'default' : 'destructive'}>
              <AlertTitle>{portableImportMutation.data.dry_run ? 'Dry Run Preview' : 'Import Applied'}</AlertTitle>
              <AlertDescription className="text-xs">
                Specs: +{portableImportMutation.data.specifications_created} / ~{portableImportMutation.data.specifications_updated} ·
                Rules: +{portableImportMutation.data.rules_created} / ~{portableImportMutation.data.rules_updated}
                {portableImportMutation.data.errors.length > 0 && (
                  <ul className="mt-1 list-disc pl-4">
                    {portableImportMutation.data.errors.map((err, i) => (
                      <li key={i}>{err}</li>
                    ))}
                  </ul>
                )}
              </AlertDescription>
            </Alert>
          )}
          <DialogFooter>
            <Button type="button" variant="outline" onClick={() => handlePortableImport(true)} disabled={portableImportMutation.isPending}>
              Dry Run Validate
            </Button>
            <Button
              type="button"
              onClick={() => handlePortableImport(false)}
              disabled={portableImportMutation.isPending || !portableImportMutation.data || portableImportMutation.data.errors.length > 0}
            >
              Apply Import
            </Button>
          </DialogFooter>
        </DialogContent>
      </Dialog>
    </div>
  )
}
