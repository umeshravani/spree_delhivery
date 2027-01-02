import type { Integration } from '@spree/admin-sdk'
import { adminClient, useResourceKey, useResourceKeyBuilder } from '@spree/dashboard-core'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'

export interface DelhiveryProfileInfo {
  assigned: boolean
  profile_name: string
  methods: string[]
  is_default: boolean
  surface_configured?: boolean
  express_configured?: boolean
  cod_configured?: boolean
}

export interface DelhiveryMetadataResponse {
  connected: boolean
  error?: string
  clients: string[]
  pickup_locations: string[]
  has_delhivery_profile: boolean
  delhivery_info: DelhiveryProfileInfo
}

export interface DelhiveryPackageType {
  id: number
  prefixed_id: string
  name: string
  kind: string
  length: number | null
  width: number | null
  height: number | null
  dimensions_unit: string | null
  weight: number | null
  max_weight: number | null
  weight_unit: string | null
  default: boolean
}

export interface DelhiveryStockLocation {
  id: number
  name: string
  zipcode: string | null
  default: boolean
}

export interface DelhiveryPackagingVariant {
  id: number
  prefixed_id: string
  product_id: number
  product_name: string | null
  sku: string | null
  options_text: string
  weight: number | null
  weight_unit: string
  height: number | null
  width: number | null
  depth: number | null
  dimensions_unit: string
  carton_package_type_id: number | null
  shipping_measurement_basis: string
  readiness_status:
    | 'fully_packed_parcel'
    | 'verified_carton_profile'
    | 'estimated_packaging'
    | 'bare_product'
    | 'unresolved'
}

export interface DelhiveryMeasurementCoverageResponse {
  total_variants: number
  missing_weight_count: number
  missing_dimensions_count: number
  complete_count: number
  readiness_breakdown: Record<string, number>
  stock_locations_missing_pin: Array<{ id: number; name: string }>
  stock_locations: DelhiveryStockLocation[]
  package_types: DelhiveryPackageType[]
  variants: DelhiveryPackagingVariant[]
}

export interface DelhiveryDiagnosticsResponse {
  configured: boolean
  active: boolean
  test_mode: boolean
  rate_failure_policy: string
  missing_measurement_policy: string
  recent_quote_errors: Array<{
    code?: string
    message?: string
    at?: string
  }>
}

export interface DelhiveryRateQuoteSide {
  available?: boolean
  http_status?: number
  error_message?: string
  source?: string
  packaging_type?: string
  total_amount?: number
  gross_amount?: number
  base_freight?: number
  cod_fee?: number
  cod_amount_aware?: boolean
  fuel_surcharge?: number
  diesel_surcharge?: number
  last_mile_surcharge?: number
  peak_surcharge?: number
  cgst?: number
  sgst?: number
  igst?: number
  tax?: number
  estimated_transit_days?: number
  billing_zone?: string
}

export interface DelhiveryRatePreviewResponse {
  origin_pin: string
  destination_pin: string
  origin_serviceable: boolean
  destination_serviceable: boolean
  destination_cod_serviceable: boolean
  volumetric_divisor: number
  quote_ttl_seconds: number
  quote_timestamp: string
  quote_expires_at: string
  parcel: {
    total_actual_weight_grams: number
    total_volumetric_weight_grams: number
    total_chargeable_weight_grams: number
    packaging_type: string
    readiness_status: string
    parcels: Array<Record<string, unknown>>
  }
  surface?: DelhiveryRateQuoteSide | null
  express?: DelhiveryRateQuoteSide | null
  cod_pricing?: {
    mode?: string
    customer_cod_fee?: string
    estimated_carrier_cod_fee?: string
    collectible_amount?: string
    eligible?: boolean
    ineligible_reason?: string | null
  } | null
}

const MASKED_TOKEN_PATTERN = /^(?:[•*]+.*|\[FILTERED\])$/

export function sanitizeDelhiveryPreferencesForSave(
  preferences: Record<string, unknown>,
  isExistingIntegration: boolean,
): Record<string, unknown> {
  const payload = { ...preferences }
  if (isExistingIntegration) {
    const rawToken = typeof payload.api_token === 'string' ? payload.api_token.trim() : ''
    if (!rawToken || MASKED_TOKEN_PATTERN.test(rawToken) || rawToken === '[FILTERED]') {
      delete payload.api_token
    }
  }
  return payload
}

export function useDelhiveryIntegration() {
  const queryKey = useResourceKey('integrations', 'delhivery-record')
  return useQuery({
    queryKey,
    queryFn: async (): Promise<Integration | null> => {
      const res = await adminClient.integrations.list({ limit: 100 })
      const found = (res.data ?? []).find(
        (item) => item.type === 'delhivery' || item.type === 'SpreeDelhivery::Integration',
      )
      return found ?? null
    },
  })
}

export function useDelhiveryMetadata(enabled = true) {
  return useQuery({
    queryKey: useResourceKey('delhivery', 'metadata'),
    queryFn: () => adminClient.request<DelhiveryMetadataResponse>('GET', '/delhivery/metadata'),
    enabled,
  })
}

export function useDelhiveryMeasurementCoverage(filter = 'all', query = '') {
  return useQuery({
    queryKey: useResourceKey('delhivery', 'measurement-coverage', filter, query),
    queryFn: () => {
      const params = new URLSearchParams()
      if (filter && filter !== 'all') params.set('filter', filter)
      if (query.trim()) params.set('q', query.trim())
      const qs = params.toString()
      return adminClient.request<DelhiveryMeasurementCoverageResponse>(
        'GET',
        `/delhivery/measurement_coverage${qs ? `?${qs}` : ''}`,
      )
    },
  })
}

export function useDelhiveryDiagnostics() {
  return useQuery({
    queryKey: useResourceKey('delhivery', 'diagnostics'),
    queryFn: () => adminClient.request<DelhiveryDiagnosticsResponse>('GET', '/delhivery/diagnostics'),
  })
}

export function useSaveDelhiveryIntegration() {
  const queryClient = useQueryClient()
  const buildKey = useResourceKeyBuilder()

  return useMutation({
    mutationFn: async ({
      integration,
      active,
      preferences,
    }: {
      integration: Integration | null
      active: boolean
      preferences: Record<string, unknown>
    }) => {
      const cleanPrefs = sanitizeDelhiveryPreferencesForSave(preferences, Boolean(integration))
      if (integration) {
        return adminClient.integrations.update(integration.id, { active, preferences: cleanPrefs })
      }
      return adminClient.integrations.create({
        type: 'delhivery',
        active,
        preferences: cleanPrefs,
      })
    },
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: buildKey('integrations') })
      queryClient.invalidateQueries({ queryKey: buildKey('delhivery') })
    },
  })
}

export function useTestDelhiveryConnection() {
  const queryClient = useQueryClient()
  const buildKey = useResourceKeyBuilder()
  return useMutation({
    mutationFn: (integrationId: string) => adminClient.integrations.test(integrationId),
    onSettled: () => {
      queryClient.invalidateQueries({ queryKey: buildKey('delhivery', 'metadata') })
      queryClient.invalidateQueries({ queryKey: buildKey('integrations') })
    },
  })
}

export function useEnsureDelhiveryProfiles() {
  const queryClient = useQueryClient()
  const buildKey = useResourceKeyBuilder()
  return useMutation({
    mutationFn: () =>
      adminClient.request<{ success: boolean; has_delhivery_profile: boolean; delhivery_info: DelhiveryProfileInfo }>(
        'POST',
        '/delhivery/ensure_profiles',
      ),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: buildKey('delhivery', 'metadata') })
      queryClient.invalidateQueries({ queryKey: buildKey('delivery-methods') })
    },
  })
}

export function useDelhiveryRatePreview() {
  return useMutation({
    mutationFn: (payload: Record<string, unknown>) =>
      adminClient.request<DelhiveryRatePreviewResponse>('POST', '/delhivery/rate_preview', {
        body: payload,
      }),
  })
}

export function useAssignDelhiveryPackaging() {
  const queryClient = useQueryClient()
  const buildKey = useResourceKeyBuilder()
  return useMutation({
    mutationFn: (payload: {
      variant_ids: number[]
      carton_package_type_id: number | null
      shipping_measurement_basis?: string
      dry_run?: boolean
    }) =>
      adminClient.request<{ dry_run: boolean; updated_count: number }>('POST', '/delhivery/assign_packaging', {
        body: payload,
      }),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: buildKey('delhivery', 'measurement-coverage') })
    },
  })
}

export function useImportDelhiveryPackagingCsv() {
  const queryClient = useQueryClient()
  const buildKey = useResourceKeyBuilder()
  return useMutation({
    mutationFn: (payload: { csv_content: string; dry_run: boolean }) =>
      adminClient.request<{
        dry_run: boolean
        valid: boolean
        candidate_count: number
        updated_count: number
        errors: string[]
      }>('POST', '/delhivery/import_packaging_csv', {
        body: payload,
      }),
    onSuccess: (_data, vars) => {
      if (!vars.dry_run) {
        queryClient.invalidateQueries({ queryKey: buildKey('delhivery', 'measurement-coverage') })
      }
    },
  })
}

export interface DelhiveryShippingSpecification {
  id: number
  code: string
  name: string
  active: boolean
  version: number
  packaging_type: string
  package_type_id?: number | null
  package_type_name?: string | null
  packed_length_cm?: string | null
  packed_breadth_cm?: string | null
  packed_height_cm?: string | null
  packed_weight_grams?: string | null
  tare_weight_grams?: string | null
  protective_length_cm?: string | null
  protective_breadth_cm?: string | null
  protective_height_cm?: string | null
  units_per_parcel: number
  measurement_basis: string
  volumetric_weight_grams: string
  chargeable_weight_grams: number
  revisions_count: number
  notes?: string | null
  updated_at?: string | null
}

export interface DelhiveryPackagingRule {
  id: number
  name: string
  active: boolean
  priority: number
  shipping_specification_id: number
  specification_code?: string | null
  specification_name?: string | null
  match_product_type_id?: number | null
  match_product_type_name?: string | null
  match_product_id?: number | null
  match_product_name?: string | null
  match_option_values?: Record<string, string | string[]>
  match_sku_prefix?: string | null
  match_sku_regex?: string | null
  match_tag?: string | null
  exclude_digital: boolean
  specificity_score: number
}

export interface DelhiveryPackagingSpecsResponse {
  specifications: DelhiveryShippingSpecification[]
  rules: DelhiveryPackagingRule[]
  package_types: Array<{
    id: number
    name: string
    kind?: string | null
    length?: string | null
    width?: string | null
    height?: string | null
    dimensions_unit?: string | null
    weight?: string | null
    max_weight?: string | null
    weight_unit?: string | null
    default?: boolean
  }>
  product_types: Array<{ id: number; name: string }>
}

export interface DelhiveryRuleImpactPreview {
  total_variants_scanned: number
  matched_count: number
  newly_covered_count: number
  reassigned_count: number
  locked_override_skipped_count: number
  conflict_count: number
  sample_matches: Array<{
    variant_id: number
    sku: string
    product_name?: string | null
    previous_spec_code?: string | null
    new_spec_code?: string | null
    conflict: boolean
  }>
}

export interface DelhiveryGroupedCoverageResponse {
  totals: {
    total: number
    ready: number
    bare_only: number
    missing: number
    overridden: number
    conflict: number
    digital_excluded: number
  }
  groups: Array<{
    group_key: string
    construction: string
    size: string
    variant_count: number
    ready_count: number
    bare_only_count: number
    missing_count: number
    overridden_count: number
    conflict_count: number
    specification_codes: string[]
    sample_variant_ids: number[]
    sample_skus: string[]
  }>
}

export function useDelhiveryPackagingSpecs() {
  const buildKey = useResourceKeyBuilder()
  return useQuery({
    queryKey: buildKey('delhivery', 'packaging-specs'),
    queryFn: () => adminClient.request<DelhiveryPackagingSpecsResponse>('GET', '/delhivery/packaging/specifications'),
  })
}

export function useCreateDelhiverySpecification() {
  const queryClient = useQueryClient()
  const buildKey = useResourceKeyBuilder()
  return useMutation({
    mutationFn: (specification: Record<string, unknown>) =>
      adminClient.request<{ specification: DelhiveryShippingSpecification }>('POST', '/delhivery/packaging/specifications', {
        body: { specification },
      }),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: buildKey('delhivery', 'packaging-specs') })
      queryClient.invalidateQueries({ queryKey: buildKey('delhivery', 'grouped-coverage') })
    },
  })
}

export function useCreateDelhiveryPackagingRule() {
  const queryClient = useQueryClient()
  const buildKey = useResourceKeyBuilder()
  return useMutation({
    mutationFn: (rule: Record<string, unknown>) =>
      adminClient.request<{ rule: DelhiveryPackagingRule }>('POST', '/delhivery/packaging/rules', {
        body: { rule },
      }),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: buildKey('delhivery', 'packaging-specs') })
      queryClient.invalidateQueries({ queryKey: buildKey('delhivery', 'grouped-coverage') })
    },
  })
}

export function useDeleteDelhiveryPackagingRule() {
  const queryClient = useQueryClient()
  const buildKey = useResourceKeyBuilder()
  return useMutation({
    mutationFn: (id: number) => adminClient.request<{ deleted: boolean }>('DELETE', `/delhivery/packaging/rules/${id}`),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: buildKey('delhivery', 'packaging-specs') })
      queryClient.invalidateQueries({ queryKey: buildKey('delhivery', 'grouped-coverage') })
    },
  })
}

export function usePreviewDelhiveryRuleImpact() {
  return useMutation({
    mutationFn: (payload: { rule: Record<string, unknown>; rule_id?: number }) =>
      adminClient.request<DelhiveryRuleImpactPreview>('POST', '/delhivery/packaging/impact_preview', {
        body: payload,
      }),
  })
}

export function useDelhiveryGroupedCoverage(params: {
  product_type_id?: string
  construction?: string
  size?: string
  status?: string
  search?: string
}) {
  const buildKey = useResourceKeyBuilder()
  return useQuery({
    queryKey: [...buildKey('delhivery', 'grouped-coverage'), params],
    queryFn: () =>
      adminClient.request<DelhiveryGroupedCoverageResponse>('GET', '/delhivery/packaging/coverage_grouped', {
        params,
      }),
  })
}

export function useBulkAssignDelhiverySpecification() {
  const queryClient = useQueryClient()
  const buildKey = useResourceKeyBuilder()
  return useMutation({
    mutationFn: (payload: { shipping_specification_id: number; variant_ids: number[]; locked?: boolean; reason?: string }) =>
      adminClient.request<{ assigned_count: number; shipping_specification_id: number; version: number }>(
        'POST',
        '/delhivery/packaging/bulk_assign',
        { body: payload },
      ),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: buildKey('delhivery', 'grouped-coverage') })
      queryClient.invalidateQueries({ queryKey: buildKey('delhivery', 'measurement-coverage') })
    },
  })
}

export function useImportDelhiveryPortablePackaging() {
  const queryClient = useQueryClient()
  const buildKey = useResourceKeyBuilder()
  return useMutation({
    mutationFn: (payload: { dry_run: boolean; payload?: unknown; csv?: string }) =>
      adminClient.request<{
        dry_run: boolean
        schema_version: string
        specifications_created: number
        specifications_updated: number
        rules_created: number
        rules_updated: number
        errors: string[]
      }>('POST', '/delhivery/packaging/import_portable', {
        body: payload,
      }),
    onSuccess: (_data, vars) => {
      if (!vars.dry_run) {
        queryClient.invalidateQueries({ queryKey: buildKey('delhivery', 'packaging-specs') })
        queryClient.invalidateQueries({ queryKey: buildKey('delhivery', 'grouped-coverage') })
      }
    },
  })
}
