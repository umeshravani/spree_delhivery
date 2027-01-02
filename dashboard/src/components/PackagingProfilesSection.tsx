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
import { useMemo, useState } from 'react'
import {
  type DelhiveryMeasurementCoverageResponse,
  type DelhiveryRuleImpactPreview,
  type DelhiveryShippingSpecification,
  useBulkActionDelhiveryPackaging,
  useCreateDelhiveryPackagingRule,
  useCreateDelhiverySpecification,
  useDeleteDelhiveryPackagingRule,
  useDeleteDelhiverySpecification,
  useDelhiveryBuilderContext,
  useDelhiveryGroupedCoverage,
  useDelhiveryPackagingSpecs,
  useDelhiverySpecDetail,
  useDelhiveryVariantsCoverage,
  useDuplicateDelhiverySpecification,
  useImportDelhiveryPortablePackaging,
  usePreviewDelhiveryRuleImpact,
  useUpdateDelhiverySpecification,
} from '../hooks/use-delhivery'

interface PackagingProfilesSectionProps {
  coverage?: DelhiveryMeasurementCoverageResponse
  filter: string
  searchQuery: string
  activeSubTab?: 'specs' | 'library' | 'rules' | 'coverage'
  onSubTabChange?: (next: 'specs' | 'library' | 'rules' | 'coverage') => void
  onFilterChange: (next: string) => void
  onSearchChange: (next: string) => void
}

interface OptionConditionRow {
  option_type: string
  option_value: string
}

const KINKO_TYPE_LABELS: Record<string, string> = {
  box: 'Standard Box (box)',
  flyer: 'Flyer / Polybag (flyer)',
  bagl_box: 'Bagged Box (bagl_box)',
  empty: 'Empty Container (empty)',
}

const DIM_TO_CM: Record<string, number> = {
  cm: 1,
  mm: 0.1,
  m: 100,
  in: 2.54,
  ft: 30.48,
}

const WEIGHT_TO_G: Record<string, number> = {
  g: 1,
  kg: 1000,
  lb: 453.59237,
  oz: 28.349523125,
}

export function PackagingProfilesSection({
  coverage,
  filter,
  searchQuery,
  activeSubTab = 'specs',
  onSubTabChange,
  onFilterChange,
  onSearchChange,
}: PackagingProfilesSectionProps) {
  const [localSubTab, setLocalSubTab] = useState<'specs' | 'library' | 'rules' | 'coverage'>(activeSubTab)
  const subTab = onSubTabChange ? activeSubTab : localSubTab
  const setSubTab = onSubTabChange ?? setLocalSubTab

  // Spec list filters & pagination
  const [specSearch, setSpecSearch] = useState('')
  const [specTypeFilter, setSpecTypeFilter] = useState('all')
  const [specActiveFilter, setSpecActiveFilter] = useState('all')
  const [specSortBy, setSpecSortBy] = useState('code')
  const [specSortDir, setSpecSortDir] = useState('asc')
  const [specPage, setSpecPage] = useState(1)

  // Spec create/edit dialog
  const [specModalOpen, setSpecModalOpen] = useState(false)
  const [editingSpecId, setEditingSpecId] = useState<number | null>(null)
  const [specCode, setSpecCode] = useState('')
  const [specName, setSpecName] = useState('')
  const [specBasis, setSpecBasis] = useState<'packed_parcel' | 'bare_plus_carton'>('packed_parcel')
  const [specIpkgType, setSpecIpkgType] = useState('box')
  const [specPackageTypeId, setSpecPackageTypeId] = useState('none')
  const [specLength, setSpecLength] = useState('')
  const [specWidth, setSpecWidth] = useState('')
  const [specHeight, setSpecHeight] = useState('')
  const [specDimUnit, setSpecDimUnit] = useState('cm')
  const [specWeight, setSpecWeight] = useState('')
  const [specWeightUnit, setSpecWeightUnit] = useState('g')
  const [specTare, setSpecTare] = useState('')
  const [specUnitsPerParcel, setSpecUnitsPerParcel] = useState('1')
  const [specNotes, setSpecNotes] = useState('')
  const [specFeedback, setSpecFeedback] = useState<string | null>(null)
  const [specError, setSpecError] = useState<string | null>(null)

  // Spec detail / revisions dialog
  const [detailSpecId, setDetailSpecId] = useState<number | null>(null)

  // Safe delete / reassign dialog
  const [deleteTarget, setDeleteTarget] = useState<DelhiveryShippingSpecification | null>(null)
  const [reassignSpecId, setReassignSpecId] = useState<string>('')
  const [deleteError, setDeleteError] = useState<string | null>(null)

  // Visual Rule Builder state
  const [ruleModalOpen, setRuleModalOpen] = useState(false)
  const [ruleName, setRuleName] = useState('')
  const [rulePriority, setRulePriority] = useState('100')
  const [ruleSpecId, setRuleSpecId] = useState('')
  const [ruleProductTypeId, setRuleProductTypeId] = useState('any')
  const [ruleProductId, setRuleProductId] = useState('any')
  const [ruleOptionRows, setRuleOptionRows] = useState<OptionConditionRow[]>([])
  const [ruleSkuPrefix, setRuleSkuPrefix] = useState('')
  const [ruleSkuRegex, setRuleSkuRegex] = useState('')
  const [ruleTag, setRuleTag] = useState('')
  const [ruleExcludeDigital, setRuleExcludeDigital] = useState(true)
  const [impactPreview, setImpactPreview] = useState<DelhiveryRuleImpactPreview | null>(null)
  const [ruleMsg, setRuleMsg] = useState<string | null>(null)
  const [ruleError, setRuleError] = useState<string | null>(null)

  // Coverage & Exceptions state
  const [coverageMode, setCoverageMode] = useState<'grouped' | 'variants'>('grouped')
  const [covPage, setCovPage] = useState(1)
  const [covProductTypeId, setCovProductTypeId] = useState('all')
  const [covProductId, setCovProductId] = useState('all')
  const [covSpecId, setCovSpecId] = useState('all')
  const [covSource, setCovSource] = useState('all')
  const [covConflictOnly, setCovConflictOnly] = useState(false)
  const [covLockedOnly, setCovLockedOnly] = useState(false)
  const [covAnomalyOnly, setCovAnomalyOnly] = useState(false)
  const [covGroupOptPrimary, setCovGroupOptPrimary] = useState('auto')
  const [covGroupOptSecondary, setCovGroupOptSecondary] = useState('auto')
  const [selectedVariantIds, setSelectedVariantIds] = useState<number[]>([])
  const [batchSpecId, setBatchSpecId] = useState('')
  const [batchLock, setBatchLock] = useState(false)
  const [batchFeedback, setBatchFeedback] = useState<string | null>(null)

  // Portable Import/Export modal
  const [portableOpen, setPortableOpen] = useState(false)
  const [portablePayload, setPortablePayload] = useState('')
  const [conflictPolicy, setConflictPolicy] = useState<'overwrite' | 'skip' | 'fail'>('overwrite')

  // Queries & Mutations
  const specsQuery = useDelhiveryPackagingSpecs({
    q: specSearch.trim() || undefined,
    packaging_type: specTypeFilter === 'all' ? undefined : specTypeFilter,
    active: specActiveFilter === 'all' ? undefined : specActiveFilter,
    sort_by: specSortBy,
    sort_dir: specSortDir,
    page: specPage,
    per_page: 20,
  })
  const detailQuery = useDelhiverySpecDetail(detailSpecId)
  const builderQuery = useDelhiveryBuilderContext()

  const coverageParams = {
    product_type_id: covProductTypeId === 'all' ? undefined : covProductTypeId,
    product_id: covProductId === 'all' ? undefined : covProductId,
    specification_id: covSpecId === 'all' ? undefined : covSpecId,
    assignment_source: covSource === 'all' ? undefined : covSource,
    conflict_only: covConflictOnly || undefined,
    locked_only: covLockedOnly || undefined,
    anomaly_only: covAnomalyOnly || undefined,
    group_by_option_type: covGroupOptPrimary === 'auto' ? undefined : covGroupOptPrimary,
    secondary_option_type: covGroupOptSecondary === 'auto' ? undefined : covGroupOptSecondary,
    status: filter === 'all' ? undefined : filter,
    search: searchQuery.trim() || undefined,
    page: covPage,
    per_page: 25,
  }

  const groupedQuery = useDelhiveryGroupedCoverage(coverageParams)
  const variantsQuery = useDelhiveryVariantsCoverage(coverageParams)

  const createSpecMutation = useCreateDelhiverySpecification()
  const updateSpecMutation = useUpdateDelhiverySpecification()
  const duplicateSpecMutation = useDuplicateDelhiverySpecification()
  const deleteSpecMutation = useDeleteDelhiverySpecification()
  const createRuleMutation = useCreateDelhiveryPackagingRule()
  const deleteRuleMutation = useDeleteDelhiveryPackagingRule()
  const impactMutation = usePreviewDelhiveryRuleImpact()
  const bulkActionMutation = useBulkActionDelhiveryPackaging()
  const portableImportMutation = useImportDelhiveryPortablePackaging()

  const specifications = specsQuery.data?.specifications ?? []
  const specMeta = specsQuery.data?.meta
  const rules = specsQuery.data?.rules ?? []
  const packageTypes = builderQuery.data?.package_types ?? specsQuery.data?.package_types ?? coverage?.package_types ?? []
  const productTypes = builderQuery.data?.product_types ?? specsQuery.data?.product_types ?? []
  const storeProducts = builderQuery.data?.products ?? []
  const storeOptionTypes = builderQuery.data?.option_types ?? []
  const activeSpecs = builderQuery.data?.specifications ?? specifications

  // Derived actual / volumetric / chargeable weight preview (only when inputs are valid)
  const derivedPreview = useMemo(() => {
    const l = Number(specLength)
    const w = Number(specWidth)
    const h = Number(specHeight)
    const wt = Number(specWeight)
    const dimFactor = DIM_TO_CM[specDimUnit] ?? 1
    const wtFactor = WEIGHT_TO_G[specWeightUnit] ?? 1
    if (!(l > 0 && w > 0 && h > 0 && wt > 0)) return null

    const lCm = l * dimFactor
    const wCm = w * dimFactor
    const hCm = h * dimFactor
    const actualG = wt * wtFactor
    const volG = ((lCm * wCm * hCm) / 5000) * 1000
    const chgG = Math.ceil(Math.max(actualG, volG))
    return {
      lCm: lCm.toFixed(1),
      wCm: wCm.toFixed(1),
      hCm: hCm.toFixed(1),
      actualG: actualG.toFixed(0),
      volG: volG.toFixed(1),
      chgG,
    }
  }, [specLength, specWidth, specHeight, specWeight, specDimUnit, specWeightUnit])

  function openNewSpecModal() {
    setEditingSpecId(null)
    setSpecCode('')
    setSpecName('')
    setSpecBasis('packed_parcel')
    setSpecIpkgType('box')
    setSpecPackageTypeId('none')
    setSpecLength('')
    setSpecWidth('')
    setSpecHeight('')
    setSpecDimUnit('cm')
    setSpecWeight('')
    setSpecWeightUnit('g')
    setSpecTare('')
    setSpecUnitsPerParcel('1')
    setSpecNotes('')
    setSpecError(null)
    setSpecModalOpen(true)
  }

  function openEditSpecModal(s: DelhiveryShippingSpecification) {
    setEditingSpecId(s.id)
    setSpecCode(s.code)
    setSpecName(s.name)
    setSpecBasis((s.measurement_basis as 'packed_parcel' | 'bare_plus_carton') || 'packed_parcel')
    setSpecIpkgType(s.packaging_type || 'box')
    setSpecPackageTypeId(s.package_type_id ? String(s.package_type_id) : 'none')
    setSpecLength(s.packed_length_cm ?? '')
    setSpecWidth(s.packed_breadth_cm ?? '')
    setSpecHeight(s.packed_height_cm ?? '')
    setSpecDimUnit('cm')
    setSpecWeight(s.packed_weight_grams ?? '')
    setSpecWeightUnit('g')
    setSpecTare(s.tare_weight_grams ?? '')
    setSpecUnitsPerParcel(String(s.units_per_parcel || 1))
    setSpecNotes(s.notes ?? '')
    setSpecError(null)
    setSpecModalOpen(true)
  }

  function handleSelectPackageTypeInForm(ptId: string) {
    setSpecPackageTypeId(ptId)
    if (ptId === 'none') return
    const pt = packageTypes.find((p) => String(p.id) === ptId)
    if (!pt) return
    if (pt.length && pt.width && pt.height) {
      setSpecLength(String(pt.length))
      setSpecWidth(String(pt.width))
      setSpecHeight(String(pt.height))
      setSpecDimUnit(pt.dimensions_unit || 'cm')
    }
    if (pt.weight) {
      setSpecTare(String(pt.weight))
    }
  }

  async function handleSaveSpecification() {
    setSpecError(null)
    setSpecFeedback(null)
    const payload = {
      code: specCode.trim(),
      name: specName.trim(),
      measurement_basis: specBasis,
      packaging_type: specIpkgType,
      package_type_id: specPackageTypeId === 'none' ? null : Number(specPackageTypeId),
      length: specLength,
      width: specWidth,
      height: specHeight,
      dimensions_unit: specDimUnit,
      packed_weight: specWeight,
      weight_unit: specWeightUnit,
      empty_packaging_weight: specTare || '0',
      units_per_parcel: Number(specUnitsPerParcel) || 1,
      notes: specNotes.trim() || null,
    }
    try {
      if (editingSpecId) {
        const res = await updateSpecMutation.mutateAsync({ id: editingSpecId, specification: payload })
        setSpecFeedback(`Updated ${res.specification.code} to v${res.specification.version}.`)
      } else {
        const res = await createSpecMutation.mutateAsync(payload)
        setSpecFeedback(`Created specification ${res.specification.code} (v${res.specification.version}).`)
      }
      setSpecModalOpen(false)
    } catch (err) {
      setSpecError(err instanceof Error ? err.message : 'Unable to save specification.')
    }
  }

  async function handleToggleActiveSpec(s: DelhiveryShippingSpecification) {
    setSpecFeedback(null)
    await updateSpecMutation.mutateAsync({ id: s.id, specification: { active: !s.active } })
    setSpecFeedback(`${s.code} is now ${!s.active ? 'active' : 'inactive'}.`)
  }

  async function handleConfirmDeleteSpec() {
    if (!deleteTarget) return
    setDeleteError(null)
    try {
      await deleteSpecMutation.mutateAsync({
        id: deleteTarget.id,
        reassign_to_specification_id: reassignSpecId ? Number(reassignSpecId) : undefined,
      })
      setSpecFeedback(`Deleted specification ${deleteTarget.code}.`)
      setDeleteTarget(null)
      setReassignSpecId('')
    } catch (err) {
      setDeleteError(err instanceof Error ? err.message : 'Cannot delete specification while in use.')
    }
  }

  function buildRuleDraft(): Record<string, unknown> {
    const matchOptionValues: Record<string, string | string[]> = {}
    for (const row of ruleOptionRows) {
      const ot = row.option_type.trim()
      const val = row.option_value.trim()
      if (!ot || !val) continue
      const parts = val.split(',').map((s) => s.trim()).filter(Boolean)
      matchOptionValues[ot] = parts.length > 1 ? parts : parts[0]
    }
    return {
      name: ruleName.trim(),
      priority: Number(rulePriority) || 100,
      shipping_specification_id: Number(ruleSpecId),
      match_product_type_id: ruleProductTypeId === 'any' ? null : Number(ruleProductTypeId),
      match_product_id: ruleProductId === 'any' ? null : Number(ruleProductId),
      match_option_values: matchOptionValues,
      match_sku_prefix: ruleSkuPrefix.trim() || null,
      match_sku_regex: ruleSkuRegex.trim() || null,
      match_tag: ruleTag.trim() || null,
      exclude_digital: ruleExcludeDigital,
      active: true,
    }
  }

  async function handlePreviewImpact() {
    setRuleError(null)
    setImpactPreview(null)
    try {
      const res = await impactMutation.mutateAsync({ rule: buildRuleDraft() })
      setImpactPreview(res)
    } catch (err) {
      setRuleError(err instanceof Error ? err.message : 'Impact preview failed.')
    }
  }

  async function handlePublishRule() {
    setRuleError(null)
    setRuleMsg(null)
    try {
      const res = await createRuleMutation.mutateAsync(buildRuleDraft())
      setRuleMsg(`Published rule "${res.rule.name}" → ${res.rule.specification_code ?? ''}.`)
      setRuleModalOpen(false)
      setRuleName('')
      setRuleOptionRows([])
      setImpactPreview(null)
    } catch (err) {
      setRuleError(err instanceof Error ? err.message : 'Failed to create rule.')
    }
  }

  async function handleBatchAction(actionType: 'assign_spec' | 'remove_override' | 'lock' | 'unlock', ids?: number[]) {
    const targetIds = ids ?? selectedVariantIds
    if (targetIds.length === 0) return
    setBatchFeedback(null)
    const res = await bulkActionMutation.mutateAsync({
      action_type: actionType,
      variant_ids: targetIds,
      shipping_specification_id: actionType === 'assign_spec' ? Number(batchSpecId) : undefined,
      locked: actionType === 'assign_spec' ? batchLock : undefined,
    })
    setBatchFeedback(`Action '${res.action_type}' applied to ${res.affected_count} variant(s).`)
    setSelectedVariantIds([])
  }

  async function handlePortableImport(dryRun: boolean) {
    if (!portablePayload.trim()) return
    const trimmed = portablePayload.trim()
    if (trimmed.startsWith('{')) {
      await portableImportMutation.mutateAsync({
        dry_run: dryRun,
        conflict_policy: conflictPolicy,
        payload: JSON.parse(trimmed),
      })
    } else {
      await portableImportMutation.mutateAsync({
        dry_run: dryRun,
        conflict_policy: conflictPolicy,
        csv: trimmed,
      })
    }
  }

  function handleFileUpload(file: File | null) {
    if (!file) return
    const reader = new FileReader()
    reader.onload = () => {
      setPortablePayload(String(reader.result ?? ''))
    }
    reader.readAsText(file)
  }

  return (
    <div className="flex flex-col gap-6">
      <Tabs value={subTab} onValueChange={(v) => setSubTab(v as typeof subTab)}>
        <div className="flex flex-wrap items-center justify-between gap-3">
          <TabsList>
            <TabsTrigger value="specs">Shipping Specifications</TabsTrigger>
            <TabsTrigger value="library">Packaging Library</TabsTrigger>
            <TabsTrigger value="rules">Assignment Rules</TabsTrigger>
            <TabsTrigger value="coverage">Coverage &amp; Exceptions</TabsTrigger>
          </TabsList>

          <div className="flex flex-wrap gap-2">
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
              Import
            </Button>
          </div>
        </div>

        {/* Sub-tab 1: Shipping Specifications */}
        <TabsContent value="specs" className="mt-4 flex flex-col gap-4">
          {specFeedback && (
            <Alert>
              <AlertDescription>{specFeedback}</AlertDescription>
            </Alert>
          )}

          <Card>
            <CardHeader>
              <div className="flex flex-wrap items-center justify-between gap-3">
                <div>
                  <CardTitle className="text-base">Shipping Specifications</CardTitle>
                  <CardDescription>
                    Versioned parcel specifications with normalized dimensions, weights, revision history, and quote invalidation.
                  </CardDescription>
                </div>
                <Button type="button" size="sm" onClick={openNewSpecModal}>
                  New Specification
                </Button>
              </div>
            </CardHeader>
            <CardContent className="flex flex-col gap-4">
              <div className="flex flex-wrap items-center gap-3">
                <Input
                  placeholder="Search by code or name..."
                  value={specSearch}
                  onChange={(e) => {
                    setSpecSearch(e.target.value)
                    setSpecPage(1)
                  }}
                  className="max-w-xs"
                />
                <Select value={specTypeFilter} onValueChange={(v) => { setSpecTypeFilter(v); setSpecPage(1) }}>
                  <SelectTrigger className="w-44">
                    <SelectValue>
                      {specTypeFilter === 'all' ? 'All Packaging Types' : (KINKO_TYPE_LABELS[specTypeFilter] ?? specTypeFilter)}
                    </SelectValue>
                  </SelectTrigger>
                  <SelectContent>
                    <SelectItem value="all">All Packaging Types</SelectItem>
                    <SelectItem value="box">Standard Box</SelectItem>
                    <SelectItem value="flyer">Flyer / Polybag</SelectItem>
                    <SelectItem value="bagl_box">Bagged Box</SelectItem>
                    <SelectItem value="empty">Empty Container</SelectItem>
                  </SelectContent>
                </Select>
                <Select value={specActiveFilter} onValueChange={(v) => { setSpecActiveFilter(v); setSpecPage(1) }}>
                  <SelectTrigger className="w-36">
                    <SelectValue>
                      {specActiveFilter === 'all' ? 'All Statuses' : specActiveFilter === 'true' ? 'Active Only' : 'Inactive Only'}
                    </SelectValue>
                  </SelectTrigger>
                  <SelectContent>
                    <SelectItem value="all">All Statuses</SelectItem>
                    <SelectItem value="true">Active Only</SelectItem>
                    <SelectItem value="false">Inactive Only</SelectItem>
                  </SelectContent>
                </Select>
                <Select value={`${specSortBy}:${specSortDir}`} onValueChange={(v) => {
                  const [col, dir] = v.split(':')
                  setSpecSortBy(col)
                  setSpecSortDir(dir)
                }}>
                  <SelectTrigger className="w-48">
                    <SelectValue>
                      {specSortBy === 'code'
                        ? 'Sort: Code (A–Z)'
                        : specSortBy === 'name'
                          ? 'Sort: Name (A–Z)'
                          : specSortBy === 'updated_at'
                            ? 'Sort: Recently Updated'
                            : 'Sort: Heaviest First'}
                    </SelectValue>
                  </SelectTrigger>
                  <SelectContent>
                    <SelectItem value="code:asc">Sort: Code (A–Z)</SelectItem>
                    <SelectItem value="name:asc">Sort: Name (A–Z)</SelectItem>
                    <SelectItem value="updated_at:desc">Sort: Recently Updated</SelectItem>
                    <SelectItem value="packed_weight_grams:desc">Sort: Heaviest First</SelectItem>
                  </SelectContent>
                </Select>
              </div>

              <div className="overflow-x-auto rounded-md border">
                <table className="w-full text-left text-xs">
                  <thead className="border-b bg-muted/50">
                    <tr>
                      <th className="p-2.5">Code &amp; Name</th>
                      <th className="p-2.5">Type</th>
                      <th className="p-2.5">Outer Dimensions</th>
                      <th className="p-2.5">Actual / Vol / Chargeable</th>
                      <th className="p-2.5">Assignments</th>
                      <th className="p-2.5">Revision</th>
                      <th className="p-2.5">Actions</th>
                    </tr>
                  </thead>
                  <tbody className="divide-y">
                    {specifications.map((s) => (
                      <tr key={s.id} className={!s.active ? 'opacity-60' : undefined}>
                        <td className="p-2.5">
                          <div className="font-mono font-medium">{s.code}</div>
                          <div className="text-muted-foreground">{s.name}</div>
                        </td>
                        <td className="p-2.5 font-mono">{s.packaging_type}</td>
                        <td className="p-2.5 font-mono">
                          {s.packed_length_cm} × {s.packed_breadth_cm} × {s.packed_height_cm} cm
                        </td>
                        <td className="p-2.5 font-mono">
                          {s.packed_weight_grams} g / {s.volumetric_weight_grams} g / <strong>{s.chargeable_weight_grams} g</strong>
                        </td>
                        <td className="p-2.5 font-mono">
                          {(s as DelhiveryShippingSpecification & { rules_count?: number }).rules_count ?? 0} rules ·{' '}
                          {(s as DelhiveryShippingSpecification & { overrides_count?: number }).overrides_count ?? 0} overrides
                        </td>
                        <td className="p-2.5">
                          <Badge variant={s.active ? 'secondary' : 'outline'}>v{s.version}</Badge>
                        </td>
                        <td className="p-2.5">
                          <div className="flex flex-wrap gap-1">
                            <Button type="button" variant="ghost" size="sm" onClick={() => setDetailSpecId(s.id)}>
                              Revisions
                            </Button>
                            <Button type="button" variant="ghost" size="sm" onClick={() => openEditSpecModal(s)}>
                              Edit
                            </Button>
                            <Button type="button" variant="ghost" size="sm" onClick={() => duplicateSpecMutation.mutate(s.id)}>
                              Duplicate
                            </Button>
                            <Button type="button" variant="ghost" size="sm" onClick={() => handleToggleActiveSpec(s)}>
                              {s.active ? 'Deactivate' : 'Activate'}
                            </Button>
                            <Button
                              type="button"
                              variant="ghost"
                              size="sm"
                              onClick={() => {
                                setDeleteError(null)
                                setDeleteTarget(s)
                              }}
                            >
                              Delete
                            </Button>
                          </div>
                        </td>
                      </tr>
                    ))}
                    {specifications.length === 0 && (
                      <tr>
                        <td colSpan={7} className="p-6 text-center text-muted-foreground">
                          No shipping specifications configured yet. Click <strong>New Specification</strong> or import a portable template.
                        </td>
                      </tr>
                    )}
                  </tbody>
                </table>
              </div>

              {specMeta && specMeta.total_pages > 1 && (
                <div className="flex items-center justify-between text-xs text-muted-foreground">
                  <span>
                    Page {specMeta.page} of {specMeta.total_pages} ({specMeta.total_count} specifications)
                  </span>
                  <div className="flex gap-2">
                    <Button type="button" variant="outline" size="sm" disabled={specPage <= 1} onClick={() => setSpecPage((p) => p - 1)}>
                      Previous
                    </Button>
                    <Button
                      type="button"
                      variant="outline"
                      size="sm"
                      disabled={specPage >= specMeta.total_pages}
                      onClick={() => setSpecPage((p) => p + 1)}
                    >
                      Next
                    </Button>
                  </div>
                </div>
              )}
            </CardContent>
          </Card>
        </TabsContent>

        {/* Sub-tab 2: Packaging Library */}
        <TabsContent value="library" className="mt-4">
          <Card>
            <CardHeader>
              <div className="flex flex-wrap items-center justify-between gap-3">
                <div>
                  <CardTitle className="text-base">Native Spree Package Types</CardTitle>
                  <CardDescription>
                    Physical boxes and envelopes managed in Spree Settings. Linked specifications inherit outer dimensions and tare without double-counting.
                  </CardDescription>
                </div>
                <Button type="button" variant="outline" size="sm" onClick={() => window.open('../shipping/package_types', '_self')}>
                  Manage Package Types
                </Button>
              </div>
            </CardHeader>
            <CardContent>
              {packageTypes.length === 0 ? (
                <p className="text-sm text-muted-foreground">
                  No native Spree Package Types exist yet. Create boxes or mailers in Spree Shipping Settings.
                </p>
              ) : (
                <div className="grid gap-3 md:grid-cols-3">
                  {packageTypes.map((pt) => (
                    <div key={pt.id} className="rounded-md border p-3 text-sm">
                      <div className="flex items-center justify-between font-medium">
                        <span>{pt.name}</span>
                        <Badge variant="outline">{pt.kind || 'box'}</Badge>
                      </div>
                      <p className="mt-1 font-mono text-xs text-muted-foreground">
                        Outer: {pt.length || '—'} × {pt.width || '—'} × {pt.height || '—'} {pt.dimensions_unit || 'cm'}
                      </p>
                      <p className="font-mono text-xs text-muted-foreground">
                        Empty weight: {pt.weight || '0'} {pt.weight_unit || 'g'} · Max: {pt.max_weight || '∞'} {pt.weight_unit || 'g'}
                      </p>
                    </div>
                  ))}
                </div>
              )}
            </CardContent>
          </Card>
        </TabsContent>

        {/* Sub-tab 3: Visual Automatic Assignment Rules */}
        <TabsContent value="rules" className="mt-4 flex flex-col gap-4">
          {ruleMsg && (
            <Alert>
              <AlertDescription>{ruleMsg}</AlertDescription>
            </Alert>
          )}

          <Card>
            <CardHeader>
              <div className="flex flex-wrap items-center justify-between gap-3">
                <div>
                  <CardTitle className="text-base">Automatic Assignment Rules</CardTitle>
                  <CardDescription>
                    Deterministic priority + specificity rules populated from your store&apos;s actual product types, products, and option types. Digital products are excluded by default.
                  </CardDescription>
                </div>
                <Button
                  type="button"
                  size="sm"
                  onClick={() => {
                    setRuleError(null)
                    setImpactPreview(null)
                    setRuleModalOpen(true)
                  }}
                >
                  New Assignment Rule
                </Button>
              </div>
            </CardHeader>
            <CardContent>
              <div className="overflow-x-auto rounded-md border">
                <table className="w-full text-left text-xs">
                  <thead className="border-b bg-muted/50">
                    <tr>
                      <th className="p-2.5">Priority</th>
                      <th className="p-2.5">Rule Name</th>
                      <th className="p-2.5">Conditions</th>
                      <th className="p-2.5">Target Specification</th>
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
                            r.match_product_type_name && `Product Type: ${r.match_product_type_name}`,
                            r.match_product_name && `Product: ${r.match_product_name}`,
                            r.match_sku_prefix && `SKU Prefix: ${r.match_sku_prefix}`,
                            r.match_sku_regex && `SKU Regex: ${r.match_sku_regex}`,
                            r.match_tag && `Tag: ${r.match_tag}`,
                            r.match_option_values &&
                              Object.keys(r.match_option_values).length > 0 &&
                              Object.entries(r.match_option_values)
                                .map(([k, v]) => `${k}=${Array.isArray(v) ? v.join('|') : v}`)
                                .join(' AND '),
                          ]
                            .filter(Boolean)
                            .join(' · ') || 'Custom'}
                        </td>
                        <td className="p-2.5 font-mono">{r.specification_code}</td>
                        <td className="p-2.5">
                          <Button type="button" variant="ghost" size="sm" onClick={() => deleteRuleMutation.mutate(r.id)}>
                            Delete
                          </Button>
                        </td>
                      </tr>
                    ))}
                    {rules.length === 0 && (
                      <tr>
                        <td colSpan={5} className="p-6 text-center text-muted-foreground">
                          No assignment rules configured yet.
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
          {batchFeedback && (
            <Alert>
              <AlertDescription>{batchFeedback}</AlertDescription>
            </Alert>
          )}

          <Card>
            <CardHeader>
              <div className="flex flex-wrap items-center justify-between gap-3">
                <div>
                  <CardTitle className="text-base">Coverage &amp; Exceptions</CardTitle>
                  <CardDescription>
                    Server-side grouped and variant-level coverage with dynamic option grouping, anomaly review flags, and batch specification controls.
                  </CardDescription>
                </div>
                <div className="flex gap-2">
                  <Button
                    type="button"
                    size="sm"
                    variant={coverageMode === 'grouped' ? 'default' : 'outline'}
                    onClick={() => { setCoverageMode('grouped'); setCovPage(1) }}
                  >
                    Grouped View
                  </Button>
                  <Button
                    type="button"
                    size="sm"
                    variant={coverageMode === 'variants' ? 'default' : 'outline'}
                    onClick={() => { setCoverageMode('variants'); setCovPage(1) }}
                  >
                    Variant View
                  </Button>
                </div>
              </div>
            </CardHeader>
            <CardContent className="flex flex-col gap-4">
              <div className="grid gap-3 md:grid-cols-4">
                <Input
                  placeholder="Search SKU or product..."
                  value={searchQuery}
                  onChange={(e) => { onSearchChange(e.target.value); setCovPage(1) }}
                />
                <Select value={covProductTypeId} onValueChange={(v) => { setCovProductTypeId(v); setCovPage(1) }}>
                  <SelectTrigger>
                    <SelectValue>
                      {covProductTypeId === 'all'
                        ? 'All Product Types'
                        : productTypes.find((pt) => String(pt.id) === covProductTypeId)?.name ?? 'Product Type'}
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
                <Select value={covProductId} onValueChange={(v) => { setCovProductId(v); setCovPage(1) }}>
                  <SelectTrigger>
                    <SelectValue>
                      {covProductId === 'all'
                        ? 'All Products'
                        : storeProducts.find((p) => String(p.id) === covProductId)?.name ?? 'Product'}
                    </SelectValue>
                  </SelectTrigger>
                  <SelectContent>
                    <SelectItem value="all">All Products</SelectItem>
                    {storeProducts.map((p) => (
                      <SelectItem key={p.id} value={String(p.id)}>
                        {p.name}
                      </SelectItem>
                    ))}
                  </SelectContent>
                </Select>
                <Select value={filter} onValueChange={(v) => { onFilterChange(v); setCovPage(1) }}>
                  <SelectTrigger>
                    <SelectValue>
                      {filter === 'all'
                        ? 'All Readiness States'
                        : filter === 'ready'
                          ? 'Rule Ready'
                          : filter === 'overridden'
                            ? 'Overridden'
                            : filter === 'bare_only'
                              ? 'Bare Measurements Only'
                              : 'Missing Measurements'}
                    </SelectValue>
                  </SelectTrigger>
                  <SelectContent>
                    <SelectItem value="all">All Readiness States</SelectItem>
                    <SelectItem value="ready">Rule Ready</SelectItem>
                    <SelectItem value="overridden">Overridden</SelectItem>
                    <SelectItem value="bare_only">Bare Measurements Only</SelectItem>
                    <SelectItem value="missing">Missing Measurements</SelectItem>
                  </SelectContent>
                </Select>
              </div>

              <div className="flex flex-wrap items-center gap-4 text-xs">
                <Select value={covSpecId} onValueChange={(v) => { setCovSpecId(v); setCovPage(1) }}>
                  <SelectTrigger className="w-44">
                    <SelectValue>
                      {covSpecId === 'all'
                        ? 'All Specifications'
                        : activeSpecs.find((s) => String(s.id) === covSpecId)?.code ?? 'Specification'}
                    </SelectValue>
                  </SelectTrigger>
                  <SelectContent>
                    <SelectItem value="all">All Specifications</SelectItem>
                    {activeSpecs.map((s) => (
                      <SelectItem key={s.id} value={String(s.id)}>
                        {s.code}
                      </SelectItem>
                    ))}
                  </SelectContent>
                </Select>

                <Select value={covSource} onValueChange={(v) => { setCovSource(v); setCovPage(1) }}>
                  <SelectTrigger className="w-44">
                    <SelectValue>
                      {covSource === 'all'
                        ? 'All Sources'
                        : covSource === 'packaging_rule'
                          ? 'Assignment Rule'
                          : covSource === 'variant_override_spec'
                            ? 'Variant Override'
                            : 'Unassigned'}
                    </SelectValue>
                  </SelectTrigger>
                  <SelectContent>
                    <SelectItem value="all">All Sources</SelectItem>
                    <SelectItem value="packaging_rule">Assignment Rule</SelectItem>
                    <SelectItem value="variant_override_spec">Variant Override</SelectItem>
                    <SelectItem value="none">Unassigned</SelectItem>
                  </SelectContent>
                </Select>

                {coverageMode === 'grouped' && storeOptionTypes.length > 0 && (
                  <>
                    <Select value={covGroupOptPrimary} onValueChange={setCovGroupOptPrimary}>
                      <SelectTrigger className="w-48">
                        <SelectValue>
                          {covGroupOptPrimary === 'auto' ? 'Group 1: Automatic' : `Group 1: ${covGroupOptPrimary}`}
                        </SelectValue>
                      </SelectTrigger>
                      <SelectContent>
                        <SelectItem value="auto">Group 1: Automatic</SelectItem>
                        {storeOptionTypes.map((ot) => (
                          <SelectItem key={ot.id} value={ot.presentation}>
                            Group 1: {ot.presentation}
                          </SelectItem>
                        ))}
                      </SelectContent>
                    </Select>
                    <Select value={covGroupOptSecondary} onValueChange={setCovGroupOptSecondary}>
                      <SelectTrigger className="w-48">
                        <SelectValue>
                          {covGroupOptSecondary === 'auto' ? 'Group 2: Automatic' : `Group 2: ${covGroupOptSecondary}`}
                        </SelectValue>
                      </SelectTrigger>
                      <SelectContent>
                        <SelectItem value="auto">Group 2: Automatic</SelectItem>
                        {storeOptionTypes.map((ot) => (
                          <SelectItem key={ot.id} value={ot.presentation}>
                            Group 2: {ot.presentation}
                          </SelectItem>
                        ))}
                      </SelectContent>
                    </Select>
                  </>
                )}

                <label className="flex items-center gap-1.5">
                  <Checkbox checked={covConflictOnly} onCheckedChange={(v) => setCovConflictOnly(Boolean(v))} />
                  Conflicts only
                </label>
                <label className="flex items-center gap-1.5">
                  <Checkbox checked={covLockedOnly} onCheckedChange={(v) => setCovLockedOnly(Boolean(v))} />
                  Locked only
                </label>
                <label className="flex items-center gap-1.5">
                  <Checkbox checked={covAnomalyOnly} onCheckedChange={(v) => setCovAnomalyOnly(Boolean(v))} />
                  Anomalies only
                </label>
              </div>

              {coverageMode === 'grouped' ? (
                <div className="overflow-x-auto rounded-md border">
                  <table className="w-full text-left text-xs">
                    <thead className="border-b bg-muted/50">
                      <tr>
                        <th className="p-2.5">Primary Option</th>
                        <th className="p-2.5">Secondary Option</th>
                        <th className="p-2.5">Variants</th>
                        <th className="p-2.5">Verified / Bare / Missing</th>
                        <th className="p-2.5">Specs</th>
                        <th className="p-2.5">Action</th>
                      </tr>
                    </thead>
                    <tbody className="divide-y">
                      {(groupedQuery.data?.groups ?? []).map((g) => (
                        <tr key={g.group_key}>
                          <td className="p-2.5">
                            <div className="font-medium">{g.primary_label}</div>
                            {g.primary_option_name && (
                              <div className="text-[11px] text-muted-foreground">{g.primary_option_name}</div>
                            )}
                          </td>
                          <td className="p-2.5">
                            <div>{g.secondary_label}</div>
                            {g.mixed_group && (
                              <Badge variant="destructive" className="mt-1">
                                Mixed Options ({g.distinct_signatures_count} distinct)
                              </Badge>
                            )}
                          </td>
                          <td className="p-2.5 font-mono">{g.variant_count}</td>
                          <td className="p-2.5 font-mono">
                            {g.ready_count + g.overridden_count} / {g.bare_only_count} / {g.missing_count}
                          </td>
                          <td className="p-2.5 font-mono">{g.specification_codes.join(', ') || '—'}</td>
                          <td className="p-2.5">
                            <Button
                              type="button"
                              size="sm"
                              variant={g.mixed_group ? 'destructive' : 'outline'}
                              disabled={!batchSpecId || bulkActionMutation.isPending}
                              onClick={() => {
                                if (g.mixed_group && !window.confirm(`This group spans ${g.distinct_signatures_count} distinct option combinations (${g.variant_count} variants). Confirm assigning specification to all ${g.sample_variant_ids.length} listed variants?`)) {
                                  return
                                }
                                handleBatchAction('assign_spec', g.sample_variant_ids)
                              }}
                            >
                              {g.mixed_group ? 'Confirm & Assign' : 'Assign Selected Spec'}
                            </Button>
                          </td>
                        </tr>
                      ))}
                      {(groupedQuery.data?.groups?.length ?? 0) === 0 && (
                        <tr>
                          <td colSpan={6} className="p-6 text-center text-muted-foreground">
                            No variants match the selected filters.
                          </td>
                        </tr>
                      )}
                    </tbody>
                  </table>
                </div>
              ) : (
                <div className="flex flex-col gap-3">
                  {selectedVariantIds.length > 0 && (
                    <div className="flex flex-wrap items-center gap-2 rounded-md border bg-muted/40 p-3 text-xs">
                      <span className="font-medium">{selectedVariantIds.length} selected</span>
                      <Select value={batchSpecId} onValueChange={setBatchSpecId}>
                        <SelectTrigger className="w-48">
                          <SelectValue placeholder="Choose specification">
                            {activeSpecs.find((s) => String(s.id) === batchSpecId)?.code ?? 'Choose specification'}
                          </SelectValue>
                        </SelectTrigger>
                        <SelectContent>
                          {activeSpecs.map((s) => (
                            <SelectItem key={s.id} value={String(s.id)}>
                              {s.code} — {s.name}
                            </SelectItem>
                          ))}
                        </SelectContent>
                      </Select>
                      <label className="flex items-center gap-1">
                        <Checkbox checked={batchLock} onCheckedChange={(v) => setBatchLock(Boolean(v))} />
                        Lock
                      </label>
                      <Button type="button" size="sm" disabled={!batchSpecId} onClick={() => handleBatchAction('assign_spec')}>
                        Assign
                      </Button>
                      <Button type="button" size="sm" variant="outline" onClick={() => handleBatchAction('lock')}>
                        Lock
                      </Button>
                      <Button type="button" size="sm" variant="outline" onClick={() => handleBatchAction('unlock')}>
                        Unlock
                      </Button>
                      <Button type="button" size="sm" variant="outline" onClick={() => handleBatchAction('remove_override')}>
                        Remove Override
                      </Button>
                    </div>
                  )}

                  <div className="overflow-x-auto rounded-md border">
                    <table className="w-full text-left text-xs">
                      <thead className="border-b bg-muted/50">
                        <tr>
                          <th className="p-2.5">
                            <Checkbox
                              checked={
                                (variantsQuery.data?.variants?.length ?? 0) > 0 &&
                                selectedVariantIds.length === (variantsQuery.data?.variants?.length ?? 0)
                              }
                              onCheckedChange={(checked) => {
                                if (checked) {
                                  setSelectedVariantIds((variantsQuery.data?.variants ?? []).map((v) => v.id))
                                } else {
                                  setSelectedVariantIds([])
                                }
                              }}
                            />
                          </th>
                          <th className="p-2.5">Product / SKU</th>
                          <th className="p-2.5">Measurements</th>
                          <th className="p-2.5">Resolved Spec &amp; Source</th>
                          <th className="p-2.5">Flags</th>
                        </tr>
                      </thead>
                      <tbody className="divide-y">
                        {(variantsQuery.data?.variants ?? []).map((v) => (
                          <tr key={v.id}>
                            <td className="p-2.5">
                              <Checkbox
                                checked={selectedVariantIds.includes(v.id)}
                                onCheckedChange={() =>
                                  setSelectedVariantIds((prev) =>
                                    prev.includes(v.id) ? prev.filter((x) => x !== v.id) : [...prev, v.id],
                                  )
                                }
                              />
                            </td>
                            <td className="p-2.5">
                              <div className="font-medium">{v.product_name}</div>
                              <div className="font-mono text-muted-foreground">{v.sku || `#${v.id}`}</div>
                              {v.options_text && <div className="text-muted-foreground">{v.options_text}</div>}
                            </td>
                            <td className="p-2.5 font-mono">
                              {v.weight ? `${v.weight} ${v.weight_unit}` : '—'} ·{' '}
                              {v.depth && v.width && v.height ? `${v.depth}×${v.width}×${v.height} ${v.dimensions_unit}` : '—'}
                            </td>
                            <td className="p-2.5">
                              <div className="font-mono">{v.specification_code ? `${v.specification_code} (v${v.specification_version})` : '—'}</div>
                              <div className="text-muted-foreground">{v.assignment_source}</div>
                            </td>
                            <td className="p-2.5">
                              <div className="flex flex-wrap gap-1">
                                <Badge variant={v.readiness_bucket === 'missing' ? 'destructive' : 'secondary'}>
                                  {v.readiness_bucket}
                                </Badge>
                                {v.locked && <Badge variant="outline">Locked</Badge>}
                                {v.conflict && <Badge variant="destructive">Conflict</Badge>}
                                {v.anomalies.map((a) => (
                                  <Badge key={a} variant="outline">{a}</Badge>
                                ))}
                              </div>
                            </td>
                          </tr>
                        ))}
                      </tbody>
                    </table>
                  </div>
                </div>
              )}

              {/* Batch spec selector for grouped mode */}
              {coverageMode === 'grouped' && (
                <div className="flex flex-wrap items-center justify-between gap-3 text-xs">
                  <div className="flex items-center gap-2">
                    <span>Target Spec for Group Assignment:</span>
                    <Select value={batchSpecId} onValueChange={setBatchSpecId}>
                      <SelectTrigger className="w-56">
                        <SelectValue placeholder="Choose specification">
                          {activeSpecs.find((s) => String(s.id) === batchSpecId)?.code ?? 'Choose specification'}
                        </SelectValue>
                      </SelectTrigger>
                      <SelectContent>
                        {activeSpecs.map((s) => (
                          <SelectItem key={s.id} value={String(s.id)}>
                            {s.code} — {s.name}
                          </SelectItem>
                        ))}
                      </SelectContent>
                    </Select>
                  </div>
                </div>
              )}
            </CardContent>
          </Card>
        </TabsContent>
      </Tabs>

      {/* Create / Edit Specification Dialog */}
      <Dialog open={specModalOpen} onOpenChange={setSpecModalOpen}>
        <DialogContent className="max-w-2xl">
          <DialogHeader>
            <DialogTitle>{editingSpecId ? 'Edit Shipping Specification' : 'New Shipping Specification'}</DialogTitle>
            <DialogDescription>
              Define outer parcel dimensions, packed weight, and carrier packaging type. Enter physical measurements for this specification.
            </DialogDescription>
          </DialogHeader>
          {specError && (
            <Alert variant="destructive">
              <AlertDescription>{specError}</AlertDescription>
            </Alert>
          )}
          <div className="grid gap-3 md:grid-cols-2">
            <div className="flex flex-col gap-1">
              <Label className="text-xs">Specification code</Label>
              <Input value={specCode} onChange={(e) => setSpecCode(e.target.value)} placeholder="e.g. BOX-MED-01" />
            </div>
            <div className="flex flex-col gap-1">
              <Label className="text-xs">Specification name</Label>
              <Input value={specName} onChange={(e) => setSpecName(e.target.value)} placeholder="e.g. Medium Protective Box" />
            </div>
            <div className="flex flex-col gap-1">
              <Label className="text-xs">Measurement basis</Label>
              <Select value={specBasis} onValueChange={(v) => setSpecBasis(v as typeof specBasis)}>
                <SelectTrigger>
                  <SelectValue />
                </SelectTrigger>
                <SelectContent>
                  <SelectItem value="packed_parcel">Packed parcel (includes outer box &amp; tare)</SelectItem>
                  <SelectItem value="bare_plus_carton">Bare product + outer carton tare</SelectItem>
                </SelectContent>
              </Select>
            </div>
            <div className="flex flex-col gap-1">
              <Label className="text-xs">Packaging type</Label>
              <Select value={specIpkgType} onValueChange={setSpecIpkgType}>
                <SelectTrigger>
                  <SelectValue>{KINKO_TYPE_LABELS[specIpkgType] ?? specIpkgType}</SelectValue>
                </SelectTrigger>
                <SelectContent>
                  {Object.entries(KINKO_TYPE_LABELS).map(([val, label]) => (
                    <SelectItem key={val} value={val}>
                      {label}
                    </SelectItem>
                  ))}
                </SelectContent>
              </Select>
            </div>
            <div className="flex flex-col gap-1 md:col-span-2">
              <Label className="text-xs">Linked package type (optional)</Label>
              <Select value={specPackageTypeId} onValueChange={handleSelectPackageTypeInForm}>
                <SelectTrigger>
                  <SelectValue>
                    {specPackageTypeId === 'none'
                      ? 'None (custom outer dimensions)'
                      : packageTypes.find((pt) => String(pt.id) === specPackageTypeId)?.name ?? 'Package Type'}
                  </SelectValue>
                </SelectTrigger>
                <SelectContent>
                  <SelectItem value="none">None (custom outer dimensions)</SelectItem>
                  {packageTypes.map((pt) => (
                    <SelectItem key={pt.id} value={String(pt.id)}>
                      {pt.name} ({pt.kind || 'box'} · {pt.length}×{pt.width}×{pt.height} {pt.dimensions_unit || 'cm'})
                    </SelectItem>
                  ))}
                </SelectContent>
              </Select>
            </div>
            <div className="grid grid-cols-4 gap-2 md:col-span-2">
              <div className="flex flex-col gap-1">
                <Label className="text-xs">Outer length</Label>
                <Input type="number" step="0.01" value={specLength} onChange={(e) => setSpecLength(e.target.value)} />
              </div>
              <div className="flex flex-col gap-1">
                <Label className="text-xs">Outer width</Label>
                <Input type="number" step="0.01" value={specWidth} onChange={(e) => setSpecWidth(e.target.value)} />
              </div>
              <div className="flex flex-col gap-1">
                <Label className="text-xs">Outer height</Label>
                <Input type="number" step="0.01" value={specHeight} onChange={(e) => setSpecHeight(e.target.value)} />
              </div>
              <div className="flex flex-col gap-1">
                <Label className="text-xs">Dimensions unit</Label>
                <Select value={specDimUnit} onValueChange={setSpecDimUnit}>
                  <SelectTrigger>
                    <SelectValue />
                  </SelectTrigger>
                  <SelectContent>
                    <SelectItem value="cm">cm</SelectItem>
                    <SelectItem value="mm">mm</SelectItem>
                    <SelectItem value="m">m</SelectItem>
                    <SelectItem value="in">in</SelectItem>
                    <SelectItem value="ft">ft</SelectItem>
                  </SelectContent>
                </Select>
              </div>
            </div>
            <div className="grid grid-cols-4 gap-2 md:col-span-2">
              <div className="flex flex-col gap-1">
                <Label className="text-xs">Packed weight</Label>
                <Input type="number" step="0.01" value={specWeight} onChange={(e) => setSpecWeight(e.target.value)} />
              </div>
              <div className="flex flex-col gap-1">
                <Label className="text-xs">Weight unit</Label>
                <Select value={specWeightUnit} onValueChange={setSpecWeightUnit}>
                  <SelectTrigger>
                    <SelectValue />
                  </SelectTrigger>
                  <SelectContent>
                    <SelectItem value="g">g</SelectItem>
                    <SelectItem value="kg">kg</SelectItem>
                    <SelectItem value="lb">lb</SelectItem>
                    <SelectItem value="oz">oz</SelectItem>
                  </SelectContent>
                </Select>
              </div>
              <div className="flex flex-col gap-1">
                <Label className="text-xs">Empty packaging weight</Label>
                <Input type="number" step="0.01" value={specTare} onChange={(e) => setSpecTare(e.target.value)} placeholder="0" />
              </div>
              <div className="flex flex-col gap-1">
                <Label className="text-xs">Units per parcel</Label>
                <Input type="number" min="1" value={specUnitsPerParcel} onChange={(e) => setSpecUnitsPerParcel(e.target.value)} />
              </div>
            </div>
            <div className="flex flex-col gap-1 md:col-span-2">
              <Label className="text-xs">Notes (optional)</Label>
              <Input value={specNotes} onChange={(e) => setSpecNotes(e.target.value)} />
            </div>
          </div>
          {derivedPreview && (
            <Alert>
              <AlertTitle>Normalized Preview</AlertTitle>
              <AlertDescription className="font-mono text-xs">
                Outer: {derivedPreview.lCm} × {derivedPreview.wCm} × {derivedPreview.hCm} cm · Actual: {derivedPreview.actualG} g · Volumetric:{' '}
                {derivedPreview.volG} g · Chargeable: <strong>{derivedPreview.chgG} g</strong>
              </AlertDescription>
            </Alert>
          )}
          <DialogFooter>
            <Button type="button" variant="outline" onClick={() => setSpecModalOpen(false)}>
              Cancel
            </Button>
            <Button
              type="button"
              onClick={handleSaveSpecification}
              disabled={!specCode.trim() || !specName.trim() || createSpecMutation.isPending || updateSpecMutation.isPending}
            >
              {editingSpecId ? 'Save Changes' : 'Create Specification'}
            </Button>
          </DialogFooter>
        </DialogContent>
      </Dialog>

      {/* Revisions Detail Dialog */}
      <Dialog open={Boolean(detailSpecId)} onOpenChange={(open) => !open && setDetailSpecId(null)}>
        <DialogContent className="max-w-2xl">
          <DialogHeader>
            <DialogTitle>Specification Revisions ({detailQuery.data?.specification.code})</DialogTitle>
            <DialogDescription>
              Immutable version snapshots recorded on creation and physical attribute updates.
            </DialogDescription>
          </DialogHeader>
          <div className="max-h-80 overflow-y-auto rounded-md border">
            <table className="w-full text-left text-xs">
              <thead className="border-b bg-muted/50">
                <tr>
                  <th className="p-2">Version</th>
                  <th className="p-2">Dimensions / Weight</th>
                  <th className="p-2">Reason</th>
                  <th className="p-2">Recorded At</th>
                </tr>
              </thead>
              <tbody className="divide-y">
                {(detailQuery.data?.revisions ?? []).map((rev) => (
                  <tr key={rev.id}>
                    <td className="p-2 font-mono">v{rev.version}</td>
                    <td className="p-2 font-mono">
                      {String(rev.snapshot.packed_length_cm ?? '—')}×{String(rev.snapshot.packed_breadth_cm ?? '—')}×
                      {String(rev.snapshot.packed_height_cm ?? '—')} cm · {String(rev.snapshot.packed_weight_grams ?? '—')} g
                    </td>
                    <td className="p-2">{rev.change_reason || '—'}</td>
                    <td className="p-2">{rev.created_at ? new Date(rev.created_at).toLocaleString() : '—'}</td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        </DialogContent>
      </Dialog>

      {/* Safe Delete / Reassign Dialog */}
      <Dialog open={Boolean(deleteTarget)} onOpenChange={(open) => !open && setDeleteTarget(null)}>
        <DialogContent>
          <DialogHeader>
            <DialogTitle>Delete Specification {deleteTarget?.code}</DialogTitle>
            <DialogDescription>
              If this specification is referenced by active rules or overrides, select a replacement specification to reassign them safely.
            </DialogDescription>
          </DialogHeader>
          {deleteError && (
            <Alert variant="destructive">
              <AlertDescription>{deleteError}</AlertDescription>
            </Alert>
          )}
          <div className="flex flex-col gap-2">
            <Label className="text-xs">Replacement specification (required if in use)</Label>
            <Select value={reassignSpecId} onValueChange={setReassignSpecId}>
              <SelectTrigger>
                <SelectValue placeholder="None (delete only if unused)">
                  {activeSpecs.find((s) => String(s.id) === reassignSpecId)?.code ?? 'None (delete only if unused)'}
                </SelectValue>
              </SelectTrigger>
              <SelectContent>
                {activeSpecs
                  .filter((s) => s.id !== deleteTarget?.id)
                  .map((s) => (
                    <SelectItem key={s.id} value={String(s.id)}>
                      {s.code} — {s.name}
                    </SelectItem>
                  ))}
              </SelectContent>
            </Select>
          </div>
          <DialogFooter>
            <Button type="button" variant="outline" onClick={() => setDeleteTarget(null)}>
              Cancel
            </Button>
            <Button type="button" variant="destructive" onClick={handleConfirmDeleteSpec}>
              Confirm Delete
            </Button>
          </DialogFooter>
        </DialogContent>
      </Dialog>

      {/* Visual Assignment Rule Builder Dialog */}
      <Dialog open={ruleModalOpen} onOpenChange={setRuleModalOpen}>
        <DialogContent className="max-w-3xl">
          <DialogHeader>
            <DialogTitle>Visual Assignment Rule Builder</DialogTitle>
            <DialogDescription>
              Build rules using your store&apos;s product types, products, and option types. Multiple option rows combine with AND; comma-separated values within a row match with OR.
            </DialogDescription>
          </DialogHeader>
          {ruleError && (
            <Alert variant="destructive">
              <AlertDescription>{ruleError}</AlertDescription>
            </Alert>
          )}
          <div className="grid gap-3 md:grid-cols-3">
            <div className="flex flex-col gap-1">
              <Label className="text-xs">Rule Name</Label>
              <Input value={ruleName} onChange={(e) => setRuleName(e.target.value)} placeholder="e.g. Standard Box Rule" />
            </div>
            <div className="flex flex-col gap-1">
              <Label className="text-xs">Priority (lower wins)</Label>
              <Input type="number" value={rulePriority} onChange={(e) => setRulePriority(e.target.value)} />
            </div>
            <div className="flex flex-col gap-1">
              <Label className="text-xs">Target Specification</Label>
              <Select value={ruleSpecId} onValueChange={setRuleSpecId}>
                <SelectTrigger>
                  <SelectValue placeholder="Select specification">
                    {activeSpecs.find((s) => String(s.id) === ruleSpecId)?.code ?? 'Select specification'}
                  </SelectValue>
                </SelectTrigger>
                <SelectContent>
                  {activeSpecs.map((s) => (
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
            <div className="flex flex-col gap-1 md:col-span-2">
              <Label className="text-xs">Specific Product (optional)</Label>
              <Select value={ruleProductId} onValueChange={setRuleProductId}>
                <SelectTrigger>
                  <SelectValue>
                    {ruleProductId === 'any'
                      ? 'Any Product'
                      : storeProducts.find((p) => String(p.id) === ruleProductId)?.name ?? 'Product'}
                  </SelectValue>
                </SelectTrigger>
                <SelectContent>
                  <SelectItem value="any">Any Product</SelectItem>
                  {storeProducts.map((p) => (
                    <SelectItem key={p.id} value={String(p.id)}>
                      {p.name}
                    </SelectItem>
                  ))}
                </SelectContent>
              </Select>
            </div>
            <div className="flex flex-col gap-1">
              <Label className="text-xs">SKU Prefix (optional)</Label>
              <Input value={ruleSkuPrefix} onChange={(e) => setRuleSkuPrefix(e.target.value)} />
            </div>
            <div className="flex flex-col gap-1">
              <Label className="text-xs">Advanced SKU Regex (optional)</Label>
              <Input value={ruleSkuRegex} onChange={(e) => setRuleSkuRegex(e.target.value)} />
            </div>
            <div className="flex flex-col gap-1">
              <Label className="text-xs">Tag (optional)</Label>
              <Input value={ruleTag} onChange={(e) => setRuleTag(e.target.value)} />
            </div>
          </div>

          <div className="flex flex-col gap-2 rounded-md border p-3">
            <div className="flex items-center justify-between">
              <Label className="text-xs font-medium">Option Conditions (AND across rows, comma = OR)</Label>
              <Button
                type="button"
                size="sm"
                variant="outline"
                onClick={() =>
                  setRuleOptionRows((prev) => [
                    ...prev,
                    { option_type: storeOptionTypes[0]?.presentation ?? '', option_value: '' },
                  ])
                }
              >
                Add Option Condition
              </Button>
            </div>
            {ruleOptionRows.map((row, idx) => (
              <div key={idx} className="grid grid-cols-5 gap-2">
                <div className="col-span-2">
                  <Select
                    value={row.option_type}
                    onValueChange={(v) =>
                      setRuleOptionRows((prev) => prev.map((r, i) => (i === idx ? { ...r, option_type: v } : r)))
                    }
                  >
                    <SelectTrigger>
                      <SelectValue placeholder="Option type" />
                    </SelectTrigger>
                    <SelectContent>
                      {storeOptionTypes.map((ot) => (
                        <SelectItem key={ot.id} value={ot.presentation}>
                          {ot.presentation}
                        </SelectItem>
                      ))}
                    </SelectContent>
                  </Select>
                </div>
                <Input
                  className="col-span-2"
                  placeholder="Value(s), e.g. Small, Medium"
                  value={row.option_value}
                  onChange={(e) =>
                    setRuleOptionRows((prev) =>
                      prev.map((r, i) => (i === idx ? { ...r, option_value: e.target.value } : r)),
                    )
                  }
                />
                <Button
                  type="button"
                  variant="ghost"
                  size="sm"
                  onClick={() => setRuleOptionRows((prev) => prev.filter((_, i) => i !== idx))}
                >
                  Remove
                </Button>
              </div>
            ))}
          </div>

          <label className="flex items-center gap-2 text-xs">
            <Checkbox checked={ruleExcludeDigital} onCheckedChange={(v) => setRuleExcludeDigital(Boolean(v))} />
            Exclude digital products automatically
          </label>

          {impactPreview && (
            <Alert>
              <AlertTitle>Impact Preview ({impactPreview.total_variants_scanned} variants scanned)</AlertTitle>
              <AlertDescription className="text-xs">
                Matched Products: <strong>{impactPreview.matched_products_count}</strong> · Matched Variants:{' '}
                <strong>{impactPreview.matched_variants_count}</strong> · Newly Covered:{' '}
                <strong>{impactPreview.newly_covered_count}</strong> · Reassigned:{' '}
                <strong>{impactPreview.reassigned_count}</strong> · Unaffected:{' '}
                <strong>{impactPreview.unaffected_count}</strong> · Excluded Digital:{' '}
                <strong>{impactPreview.excluded_digital_count}</strong> · Locked Skipped:{' '}
                <strong>{impactPreview.locked_override_skipped_count}</strong> · Conflicts:{' '}
                <strong>{impactPreview.conflict_count}</strong> · Missing Measurements:{' '}
                <strong>{impactPreview.missing_measurements_count}</strong>
              </AlertDescription>
            </Alert>
          )}

          <DialogFooter>
            <Button
              type="button"
              variant="outline"
              onClick={handlePreviewImpact}
              disabled={!ruleSpecId || impactMutation.isPending}
            >
              {impactMutation.isPending ? 'Scanning...' : 'Preview Impact'}
            </Button>
            <Button
              type="button"
              onClick={handlePublishRule}
              disabled={!ruleSpecId || !ruleName.trim() || !impactPreview || createRuleMutation.isPending}
            >
              Confirm &amp; Publish Rule
            </Button>
          </DialogFooter>
        </DialogContent>
      </Dialog>

      {/* Portable JSON/CSV Import Dialog */}
      <Dialog open={portableOpen} onOpenChange={setPortableOpen}>
        <DialogContent className="max-w-2xl">
          <DialogHeader>
            <DialogTitle>Portable Packaging Import (JSON / CSV)</DialogTitle>
            <DialogDescription>
              Download a blank template, select or paste a JSON (schema_version 1.0) or CSV file, run a Dry Run preview, and confirm before applying.
            </DialogDescription>
          </DialogHeader>
          <div className="flex flex-wrap items-center justify-between gap-2">
            <div className="flex gap-2">
              <Button
                type="button"
                variant="outline"
                size="sm"
                onClick={() => window.open('/api/v3/admin/delhivery/packaging/export_template?format_type=json', '_blank')}
              >
                Blank JSON Template
              </Button>
              <Button
                type="button"
                variant="outline"
                size="sm"
                onClick={() => window.open('/api/v3/admin/delhivery/packaging/export_template?format_type=csv', '_blank')}
              >
                Blank CSV Template
              </Button>
            </div>
            <Select value={conflictPolicy} onValueChange={(v) => setConflictPolicy(v as typeof conflictPolicy)}>
              <SelectTrigger className="w-48">
                <SelectValue />
              </SelectTrigger>
              <SelectContent>
                <SelectItem value="overwrite">Conflict: Overwrite Existing</SelectItem>
                <SelectItem value="skip">Conflict: Skip Existing</SelectItem>
                <SelectItem value="fail">Conflict: Fail on Duplicate</SelectItem>
              </SelectContent>
            </Select>
          </div>

          <Input type="file" accept=".json,.csv,application/json,text/csv" onChange={(e) => handleFileUpload(e.target.files?.[0] ?? null)} />

          <Textarea
            rows={8}
            value={portablePayload}
            onChange={(e) => setPortablePayload(e.target.value)}
            placeholder='{"schema_version":"1.0","specifications":[],"rules":[],"overrides":[]}'
            className="font-mono text-xs"
          />

          {portableImportMutation.data && (
            <Alert variant={portableImportMutation.data.errors.length === 0 ? 'default' : 'destructive'}>
              <AlertTitle>{portableImportMutation.data.dry_run ? 'Dry Run Preview' : 'Import Applied'}</AlertTitle>
              <AlertDescription className="text-xs">
                Specs: +{portableImportMutation.data.specifications_created} / ~{portableImportMutation.data.specifications_updated} ·
                Rules: +{portableImportMutation.data.rules_created} / ~{portableImportMutation.data.rules_updated} ·
                Overrides: +{portableImportMutation.data.overrides_created ?? 0} / ~{portableImportMutation.data.overrides_updated ?? 0}
                {portableImportMutation.data.errors.length > 0 && (
                  <ul className="mt-1 list-disc pl-4">
                    {portableImportMutation.data.errors.map((err, i) => (
                      <li key={i}>
                        {typeof err === 'string' ? err : `${err.entity ?? ''} #${err.index ?? ''} (${err.field ?? ''}): ${err.message ?? ''}`}
                      </li>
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
              disabled={
                portableImportMutation.isPending ||
                !portableImportMutation.data ||
                !portableImportMutation.data.dry_run ||
                portableImportMutation.data.errors.length > 0
              }
            >
              Confirm &amp; Apply Import
            </Button>
          </DialogFooter>
        </DialogContent>
      </Dialog>
    </div>
  )
}
