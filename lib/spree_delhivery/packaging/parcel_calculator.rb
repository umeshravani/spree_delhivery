# frozen_string_literal: true

require 'bigdecimal'
require 'bigdecimal/util'
require 'digest'

module SpreeDelhivery
  module Packaging
    # Authoritative parcel allocation and measurement resolver shared by
    # checkout rating (DeliveryRateProvider) and shipment manifestation (FulfillmentProvider).
    #
    # Precedence per line item / variant:
    # 1. Explicit parcel override (metadata['delhivery_parcel_override'])
    # 2. Variant packaging profile (metadata['delhivery_packaging_profile'] or carton_package_type)
    # 3. Product packaging profile (product.metadata['delhivery_packaging_profile'])
    # 4. Native variant weight/dimensions + protective tare/allowances (or native PackageType)
    # 5. Store/Integration default PackageType (only when missing_measurement_policy == 'default_package_profile')
    # 6. Otherwise raises SpreeDelhivery::UnresolvedMeasurementError (never invents 500g or 10x10x10cm)
    class ParcelCalculator
      DEFAULT_VOLUMETRIC_DIVISOR = BigDecimal('5000')
      MAX_PARCEL_WEIGHT_GRAMS = 50_000 # 50 kg standard B2C parcel cap unless overridden

      Parcel = Struct.new(
        :index, :items, :actual_weight_grams, :volumetric_weight_grams,
        :chargeable_weight_grams, :length_cm, :breadth_cm, :height_cm,
        :packaging_type, :tare_weight_grams, :measurement_source,
        :readiness_status, :shipping_specification_id, :shipping_specification_version,
        keyword_init: true
      ) do
        def to_h
          {
            index: index,
            items: items,
            actual_weight_grams: actual_weight_grams.to_s('F'),
            volumetric_weight_grams: volumetric_weight_grams.to_s('F'),
            chargeable_weight_grams: chargeable_weight_grams,
            length_cm: length_cm.to_s('F'),
            breadth_cm: breadth_cm.to_s('F'),
            height_cm: height_cm.to_s('F'),
            packaging_type: packaging_type,
            tare_weight_grams: tare_weight_grams.to_s('F'),
            measurement_source: measurement_source,
            readiness_status: readiness_status,
            shipping_specification_id: shipping_specification_id,
            shipping_specification_version: shipping_specification_version
          }.compact
        end
      end

      Result = Struct.new(
        :parcels, :total_actual_weight_grams, :total_volumetric_weight_grams,
        :total_chargeable_weight_grams, :packaging_type, :allocation_fingerprint,
        :readiness_status, :warnings,
        keyword_init: true
      ) do
        def primary_parcel
          parcels.first
        end

        def to_h
          {
            parcels: parcels.map(&:to_h),
            total_actual_weight_grams: total_actual_weight_grams.to_s('F'),
            total_volumetric_weight_grams: total_volumetric_weight_grams.to_s('F'),
            total_chargeable_weight_grams: total_chargeable_weight_grams,
            packaging_type: packaging_type,
            allocation_fingerprint: allocation_fingerprint,
            readiness_status: readiness_status,
            warnings: warnings
          }
        end
      end

      def initialize(config = {})
        @volumetric_divisor = positive_decimal(config[:volumetric_divisor]) || DEFAULT_VOLUMETRIC_DIVISOR
        @rounding = (config[:volumetric_rounding] || :ceil).to_sym
        @missing_policy = (config[:missing_measurement_policy] || 'strict').to_s
        @packing_strategy = (config[:multi_item_packing_strategy] || 'one_item_per_box').to_s
        @default_packaging_type = normalize_packaging_type(config[:default_packaging_type] || 'Box')
        @protective_tare_grams = non_negative_decimal(config[:protective_tare_weight_grams])
        @protective_l_cm = non_negative_decimal(config[:protective_length_cm])
        @protective_b_cm = non_negative_decimal(config[:protective_breadth_cm])
        @protective_h_cm = non_negative_decimal(config[:protective_height_cm])
        @default_package_profile = config[:default_package_profile]
        @require_packed_for_bare = !!config[:require_packed_for_bare_products]
        @consistent_integer_dims = config.key?(:consistent_integer_dimensions) ? !!config[:consistent_integer_dimensions] : true
      end

      # Calculates validated parcels for a package, fulfillment, or explicit item specs.
      def calculate(package_or_items)
        if package_or_items.is_a?(Hash) && package_or_items[:manual_parcel]
          return build_manual_result(package_or_items[:manual_parcel])
        end

        items = extract_items(package_or_items)
        raise UnresolvedMeasurementError, 'Package has no items to measure' if items.empty?

        parcels = []
        warnings = []
        parcel_idx = 0

        items.each do |item|
          qty = extract_quantity(item)
          spec = resolve_item_spec(item)

          if spec[:stackable] && qty > 1 && @packing_strategy == 'stackable_same_sku'
            packed = pack_stackable_units(spec, qty, start_index: parcel_idx + 1)
            parcels.concat(packed)
            parcel_idx += packed.size
          else
            # Default safe rule: one item per box for framed/fragile items unless explicit stackable/carton rule
            qty.times do
              parcel_idx += 1
              parcels << build_single_parcel(spec, index: parcel_idx, quantity_in_box: 1)
            end
          end
        end

        total_actual = parcels.sum(&:actual_weight_grams)
        total_vol = parcels.sum(&:volumetric_weight_grams)
        total_chg = parcels.sum(&:chargeable_weight_grams)
        fingerprint = Digest::SHA256.hexdigest(parcels.map(&:to_h).to_json)
        readiness = parcels.any? { |p| p.readiness_status == 'bare_product' } ? 'bare_product' : (parcels.first&.readiness_status || 'fully_packed_parcel')

        Result.new(
          parcels: parcels,
          total_actual_weight_grams: total_actual,
          total_volumetric_weight_grams: total_vol,
          total_chargeable_weight_grams: total_chg,
          packaging_type: parcels.first&.packaging_type || @default_packaging_type,
          allocation_fingerprint: fingerprint,
          readiness_status: readiness,
          warnings: warnings
        )
      end

      private

      def build_manual_result(manual)
        w_unit = manual[:weight_unit].presence || 'g'
        d_unit = manual[:dimensions_unit].presence || 'cm'
        actual_g = MeasurementConverter.to_grams!(manual[:weight], unit: w_unit)
        l_cm = MeasurementConverter.to_centimeters!(manual[:length], unit: d_unit)
        b_cm = MeasurementConverter.to_centimeters!(manual[:breadth] || manual[:width], unit: d_unit)
        h_cm = MeasurementConverter.to_centimeters!(manual[:height], unit: d_unit)
        pkg_type = normalize_packaging_type(manual[:packaging_type] || @default_packaging_type)

        vol_g = MeasurementConverter.volumetric_weight_grams(
          length_cm: l_cm, breadth_cm: b_cm, height_cm: h_cm, divisor: @volumetric_divisor
        )
        chg_g = MeasurementConverter.chargeable_weight_grams(
          actual_grams: actual_g, volumetric_grams: vol_g, rounding: @rounding, packaging_type: pkg_type
        )

        parcel = Parcel.new(
          index: 1,
          items: [{ sku: manual[:sku] || 'MANUAL', quantity: (manual[:quantity] || 1).to_i }],
          actual_weight_grams: actual_g,
          volumetric_weight_grams: vol_g,
          chargeable_weight_grams: chg_g,
          length_cm: l_cm,
          breadth_cm: b_cm,
          height_cm: h_cm,
          packaging_type: pkg_type,
          tare_weight_grams: BigDecimal('0'),
          measurement_source: 'manual_parcel'
        )

        Result.new(
          parcels: [parcel],
          total_actual_weight_grams: actual_g,
          total_volumetric_weight_grams: vol_g,
          total_chargeable_weight_grams: chg_g,
          packaging_type: pkg_type,
          allocation_fingerprint: Digest::SHA256.hexdigest([parcel.to_h].to_json),
          warnings: []
        )
      end

      def extract_items(package_or_items)
        return package_or_items if package_or_items.is_a?(Array)
        return package_or_items.contents if package_or_items.respond_to?(:contents) && package_or_items.contents.present?
        return package_or_items.line_items if package_or_items.respond_to?(:line_items) && package_or_items.line_items.present?
        return package_or_items.fulfillment_items if package_or_items.respond_to?(:fulfillment_items) && package_or_items.fulfillment_items.present?

        []
      end

      def extract_quantity(item)
        raw = if item.respond_to?(:quantity)
                item.quantity
              elsif item.is_a?(Hash)
                item[:quantity] || item['quantity']
              end
        qty = raw.to_i
        qty.positive? ? qty : 1
      end

      def resolve_item_spec(item)
        variant = item.respond_to?(:variant) ? item.variant : (item.is_a?(Hash) ? item[:variant] : nil)
        product = variant&.respond_to?(:product) ? variant.product : nil
        sku = variant&.respond_to?(:sku) ? variant.sku : (item.is_a?(Hash) ? item[:sku] : nil)

        v_meta = safe_metadata(variant)
        p_meta = safe_metadata(product)

        # 1. Explicit override on item/variant
        override = v_meta['delhivery_parcel_override']
        if override.is_a?(Hash) && override['weight'].present?
          return build_spec_from_profile(override, sku: sku, source: 'variant_parcel_override')
        end

        # 1b. P4.4B Versioned Shipping Specification / Packaging Rule / Override
        if variant.present? && defined?(SpreeDelhivery::Packaging::SpecificationResolver) &&
           defined?(ActiveRecord::Base) && ActiveRecord::Base.connected? &&
           ActiveRecord::Base.connection.table_exists?('spree_delhivery_shipping_specifications')
          spec_res = SpreeDelhivery::Packaging::SpecificationResolver.resolve(variant, store: product&.try(:store))
          if spec_res && %w[override rule].include?(spec_res.status) &&
             spec_res.packed_weight_grams.to_d.positive? &&
             spec_res.packed_length_cm.to_d.positive? &&
             spec_res.packed_breadth_cm.to_d.positive? &&
             spec_res.packed_height_cm.to_d.positive?
            return {
              sku: sku,
              unit_weight_grams: spec_res.packed_weight_grams.to_d - spec_res.tare_weight_grams.to_d,
              tare_weight_grams: spec_res.tare_weight_grams.to_d,
              length_cm: spec_res.packed_length_cm.to_d,
              breadth_cm: spec_res.packed_breadth_cm.to_d,
              height_cm: spec_res.packed_height_cm.to_d,
              packaging_type: normalize_packaging_type(spec_res.packaging_type || @default_packaging_type),
              stackable: (spec_res.units_per_parcel.to_i > 1),
              source: spec_res.source,
              readiness_status: 'fully_packed_parcel',
              shipping_specification_id: spec_res.specification&.id,
              shipping_specification_version: spec_res.specification&.version
            }
          end
        end

        # 2. Variant packaging profile
        v_profile = v_meta['delhivery_packaging_profile']
        if v_profile.is_a?(Hash) && v_profile['weight'].present?
          return build_spec_from_profile(v_profile, sku: sku, source: 'variant_packaging_profile')
        end

        # 3. Product packaging profile
        p_profile = p_meta['delhivery_packaging_profile']
        if p_profile.is_a?(Hash) && p_profile['weight'].present?
          return build_spec_from_profile(p_profile, sku: sku, source: 'product_packaging_profile')
        end

        # 4. Native variant measurements + optional tare/protective allowance
        w_val = variant&.respond_to?(:weight) ? variant.weight : (item.is_a?(Hash) ? item[:weight] : nil)
        h_val = variant&.respond_to?(:height) ? variant.height : (item.is_a?(Hash) ? item[:height] : nil)
        wi_val = variant&.respond_to?(:width) ? variant.width : (item.is_a?(Hash) ? item[:width] : nil)
        d_val = variant&.respond_to?(:depth) ? variant.depth : (item.is_a?(Hash) ? item[:depth] : nil)

        w_unit = (variant&.respond_to?(:weight_unit) ? variant.weight_unit : nil).presence ||
                 (item.is_a?(Hash) ? item[:weight_unit] : nil).presence || 'g'
        d_unit = (variant&.respond_to?(:dimensions_unit) ? variant.dimensions_unit : nil).presence ||
                 (item.is_a?(Hash) ? item[:dimensions_unit] : nil).presence || 'cm'

        if positive_decimal(w_val) && positive_decimal(h_val) && positive_decimal(wi_val) && positive_decimal(d_val)
          item_g = MeasurementConverter.to_grams!(w_val, unit: w_unit)
          is_packed_basis = v_meta['shipping_measurement_basis'] == 'packed_parcel'
          carton_pkg = variant&.respond_to?(:carton_package_type) ? variant.carton_package_type : nil

          if is_packed_basis
            l_cm = MeasurementConverter.to_centimeters!(d_val, unit: d_unit)
            b_cm = MeasurementConverter.to_centimeters!(wi_val, unit: d_unit)
            h_cm = MeasurementConverter.to_centimeters!(h_val, unit: d_unit)
            tare_g = 0.to_d
            readiness_status = 'fully_packed_parcel'
          elsif carton_pkg.present?
            c_l = carton_pkg.respond_to?(:length) ? carton_pkg.length : nil
            c_w = carton_pkg.respond_to?(:width) ? carton_pkg.width : nil
            c_h = carton_pkg.respond_to?(:height) ? carton_pkg.height : nil
            c_d_unit = (carton_pkg.respond_to?(:dimensions_unit) ? carton_pkg.dimensions_unit : nil).presence || 'cm'
            c_w_unit = (carton_pkg.respond_to?(:weight_unit) ? carton_pkg.weight_unit : nil).presence || 'g'
            tare_g = if carton_pkg.respond_to?(:weight) && carton_pkg.weight.present? && carton_pkg.weight.to_d.positive?
                       MeasurementConverter.to_grams!(carton_pkg.weight, unit: c_w_unit)
                     else
                       0.to_d
                     end

            if carton_pkg.respond_to?(:max_weight) && positive_decimal(carton_pkg.max_weight)
              max_g = MeasurementConverter.to_grams!(carton_pkg.max_weight, unit: c_w_unit)
              if (item_g + tare_g) > max_g
                raise UnresolvedMeasurementError,
                      "Packed weight #{(item_g + tare_g).to_f}g for SKU '#{sku || 'unknown'}' exceeds carton max_weight #{max_g.to_f}g."
              end
            end

            if positive_decimal(c_l) && positive_decimal(c_w) && positive_decimal(c_h)
              l_cm = MeasurementConverter.to_centimeters!(c_l, unit: c_d_unit)
              b_cm = MeasurementConverter.to_centimeters!(c_w, unit: c_d_unit)
              h_cm = MeasurementConverter.to_centimeters!(c_h, unit: c_d_unit)
              readiness_status = 'verified_carton_profile'
            else
              l_cm = MeasurementConverter.to_centimeters!(d_val, unit: d_unit) + @protective_l_cm
              b_cm = MeasurementConverter.to_centimeters!(wi_val, unit: d_unit) + @protective_b_cm
              h_cm = MeasurementConverter.to_centimeters!(h_val, unit: d_unit) + @protective_h_cm
              tare_g = @protective_tare_grams if tare_g.zero? && @protective_tare_grams.positive?
              readiness_status = 'estimated_packaging'
            end
          else
            l_cm = MeasurementConverter.to_centimeters!(d_val, unit: d_unit) + @protective_l_cm
            b_cm = MeasurementConverter.to_centimeters!(wi_val, unit: d_unit) + @protective_b_cm
            h_cm = MeasurementConverter.to_centimeters!(h_val, unit: d_unit) + @protective_h_cm
            tare_g = @protective_tare_grams
            if @protective_tare_grams.positive? || @protective_l_cm.positive? || @protective_b_cm.positive? || @protective_h_cm.positive?
              readiness_status = 'estimated_packaging'
            else
              if @require_packed_for_bare
                raise UnresolvedMeasurementError, "Variant '#{sku || 'unknown'}' only has bare_product measurements without carton profile or protective allowances."
              end
              readiness_status = 'bare_product'
            end
          end

          return {
            sku: sku,
            unit_weight_grams: item_g,
            tare_weight_grams: tare_g,
            length_cm: l_cm,
            breadth_cm: b_cm,
            height_cm: h_cm,
            packaging_type: normalize_packaging_type(carton_pkg&.kind || @default_packaging_type),
            stackable: [true, 'true', '1', 'yes'].include?(v_meta['stackable'].nil? ? p_meta['stackable'] : v_meta['stackable']),
            source: 'native_variant_measurements',
            readiness_status: readiness_status
          }
        end

        # 5. Approved default package profile (only if explicitly enabled by merchant)
        if @missing_policy == 'default_package_profile' && @default_package_profile.present?
          return build_spec_from_profile(@default_package_profile, sku: sku, source: 'default_package_profile')
        end

        raise UnresolvedMeasurementError,
              "Missing or invalid shipping measurements for SKU '#{sku || 'unknown'}'. " \
              'Provide positive weight, height, width, and depth or assign an approved packaging profile.'
      end

      def build_spec_from_profile(profile, sku:, source:)
        h = profile.transform_keys(&:to_s)
        w_unit = h['weight_unit'].presence || 'g'
        d_unit = h['dimensions_unit'].presence || 'cm'
        {
          sku: sku,
          unit_weight_grams: MeasurementConverter.to_grams!(h['weight'], unit: w_unit),
          tare_weight_grams: non_negative_decimal(h['tare_weight_grams']),
          length_cm: MeasurementConverter.to_centimeters!(h['length'] || h['depth'], unit: d_unit),
          breadth_cm: MeasurementConverter.to_centimeters!(h['breadth'] || h['width'], unit: d_unit),
          height_cm: MeasurementConverter.to_centimeters!(h['height'], unit: d_unit),
          packaging_type: normalize_packaging_type(h['packaging_type'] || @default_packaging_type),
          stackable: !!h['stackable'],
          source: source,
          readiness_status: source == 'variant_parcel_override' ? 'fully_packed_parcel' : 'verified_carton_profile'
        }
      end

      def build_single_parcel(spec, index:, quantity_in_box:)
        actual_g = (spec[:unit_weight_grams] * quantity_in_box) + spec[:tare_weight_grams]
        l_cm = spec[:length_cm]
        b_cm = spec[:breadth_cm]
        h_cm = spec[:height_cm] * quantity_in_box

        dim_l = @consistent_integer_dims ? BigDecimal(l_cm.ceil) : l_cm
        dim_b = @consistent_integer_dims ? BigDecimal(b_cm.ceil) : b_cm
        dim_h = @consistent_integer_dims ? BigDecimal(h_cm.ceil) : h_cm

        vol_g = MeasurementConverter.volumetric_weight_grams(
          length_cm: dim_l, breadth_cm: dim_b, height_cm: dim_h, divisor: @volumetric_divisor
        )
        chg_g = MeasurementConverter.chargeable_weight_grams(
          actual_grams: actual_g, volumetric_grams: vol_g, rounding: @rounding, packaging_type: spec[:packaging_type]
        )

        Parcel.new(
          index: index,
          items: [{ sku: spec[:sku], quantity: quantity_in_box }],
          actual_weight_grams: actual_g,
          volumetric_weight_grams: vol_g,
          chargeable_weight_grams: chg_g,
          length_cm: dim_l,
          breadth_cm: dim_b,
          height_cm: dim_h,
          packaging_type: spec[:packaging_type],
          tare_weight_grams: spec[:tare_weight_grams],
          measurement_source: spec[:source],
          readiness_status: spec[:readiness_status] || 'fully_packed_parcel',
          shipping_specification_id: spec[:shipping_specification_id],
          shipping_specification_version: spec[:shipping_specification_version]
        )
      end

      def pack_stackable_units(spec, total_qty, start_index:)
        max_per_box = [(MAX_PARCEL_WEIGHT_GRAMS - spec[:tare_weight_grams]) / spec[:unit_weight_grams], 1].max.floor
        parcels = []
        remaining = total_qty
        idx = start_index
        while remaining.positive?
          batch = [remaining, max_per_box].min
          parcels << build_single_parcel(spec, index: idx, quantity_in_box: batch)
          remaining -= batch
          idx += 1
        end
        parcels
      end

      def safe_metadata(record)
        return {} unless record.respond_to?(:metadata) && record.metadata.is_a?(Hash)

        record.metadata
      end

      def normalize_packaging_type(raw)
        raw.to_s.strip.casecmp('flyer').zero? ? 'Flyer' : 'Box'
      end

      def positive_decimal(val)
        return nil if val.nil? || val.to_s.strip.empty?

        bd = BigDecimal(val.to_s)
        bd.positive? ? bd : nil
      rescue ArgumentError
        nil
      end

      def non_negative_decimal(val)
        return BigDecimal('0') if val.nil? || val.to_s.strip.empty?

        bd = BigDecimal(val.to_s)
        bd >= 0 ? bd : BigDecimal('0')
      rescue ArgumentError
        BigDecimal('0')
      end
    end
  end
end
