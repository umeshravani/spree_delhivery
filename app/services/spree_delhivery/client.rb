# frozen_string_literal: true

require 'digest'
require 'faraday'
require 'json'
require 'monitor'
require 'uri'

module SpreeDelhivery
  class Client
    LIVE_URL    = 'https://track.delhivery.com'
    STAGING_URL = 'https://staging-express.delhivery.com'
    DEFAULT_CACHE_TTL = 120
    MAX_CACHE_ENTRIES = 1000
    CIRCUIT_FAILURE_THRESHOLD = 5
    CIRCUIT_COOLDOWN_SECONDS = 30

    @cache_lock = Monitor.new
    @quote_cache = {}
    @inflight = {}
    @circuit_state = {}

    class << self
      attr_reader :cache_lock, :quote_cache, :inflight, :circuit_state

      def reset_runtime_state!
        cache_lock.synchronize do
          quote_cache.clear
          inflight.clear
          circuit_state.clear
        end
      end
    end

    attr_reader :api_token, :client_name, :base_url, :test_mode, :store_key, :cache_ttl

    def initialize(api_token:, client_name: nil, test_mode: false, store_key: nil, cache_ttl: DEFAULT_CACHE_TTL, adapter: nil)
      @api_token   = api_token.to_s.strip
      @client_name = client_name.to_s.strip
      @test_mode   = !!test_mode
      @base_url    = @test_mode ? STAGING_URL : LIVE_URL
      @store_key   = store_key.to_s
      @cache_ttl   = cache_ttl.to_i
      @adapter     = adapter
    end

    def test_mode?
      !!@test_mode
    end

    # --- 1. PIN Code Serviceability ---
    def serviceability_details(pin:)
      clean_pin = pin.to_s.strip
      return { serviceable: false, cod_serviceable: false, prepaid_serviceable: false, pickup_available: false } if clean_pin.empty?

      response = execute_with_resilience(:serviceability) do
        connection.get('/c/api/pin-codes/json/') { |req| req.params['filter_codes'] = clean_pin }
      end

      return { serviceable: false, cod_serviceable: false, prepaid_serviceable: false, pickup_available: false } unless response&.success?

      data = parse_json(response.body)
      codes = data['delivery_codes'] || []
      match = codes.find { |c| c.dig('postal_code', 'pin').to_s == clean_pin }
      return { serviceable: false, cod_serviceable: false, prepaid_serviceable: false, pickup_available: false } if match.nil?

      postal = match['postal_code'] || {}
      {
        serviceable: true,
        cod_serviceable: postal['cod'] == 'Y' || postal['cash'] == 'Y',
        prepaid_serviceable: postal['pre_paid'].nil? || postal['pre_paid'] == 'Y',
        pickup_available: postal['pickup'].nil? || postal['pickup'] == 'Y',
        city: postal['city'],
        state_code: postal['state_code']
      }
    rescue StandardError => e
      log_warn("Serviceability check error: #{e.class} #{e.message}")
      { serviceable: false, cod_serviceable: false, prepaid_serviceable: false, pickup_available: false, error: e.message }
    end

    def serviceability(pin:)
      !!serviceability_details(pin: pin)[:serviceable]
    end

    def check_pincode(pincode)
      serviceability(pin: pincode)
    end

    def cod_serviceable?(pin:)
      !!serviceability_details(pin: pin)[:cod_serviceable]
    end

    # --- 1b. Expected TAT (Turnaround Time) API ---
    def expected_tat(origin_pin:, destination_pin:, mode: 'S', product_type: 'B2C')
      response = execute_with_resilience(:tat) do
        connection.get('/api/dc/expected_tat') do |req|
          req.params['origin_pin']      = origin_pin.to_s.strip
          req.params['destination_pin'] = destination_pin.to_s.strip
          req.params['mot']             = mode
          req.params['pdt']             = product_type
        end
      end

      return nil unless response&.success?

      data = parse_json(response.body)
      tat = data.dig('data', 'tat') || (data['data'].is_a?(Array) && data['data'].first&.dig('tat')) || data['tat']
      tat.present? && tat.to_i.positive? ? tat.to_i : nil
    rescue StandardError => e
      log_warn("Expected TAT API error: #{e.class} #{e.message}")
      nil
    end

    # --- 2. Live Dynamic Rate Calculation (Official Kinko B2C Charges API) ---
    # Returns a structured SpreeDelhivery::RateQuote (never invents missing components).
    def calculate_rate_quote(
      origin_pin:,
      destination_pin:,
      weight_in_grams:,
      mode: 'E',
      payment_type: 'Pre-paid',
      length_cm: nil,
      breadth_cm: nil,
      height_cm: nil,
      packaging_type: 'Box',
      actual_weight_grams: nil,
      volumetric_weight_grams: nil,
      pricing_policy_version: 'v1'
    )
      o_pin = origin_pin.to_s.strip
      d_pin = destination_pin.to_s.strip
      cgm = weight_in_grams.to_i
      raise UnresolvedMeasurementError, 'Chargeable weight must be positive' unless cgm.positive?
      raise InvalidLocationError, 'Origin PIN and destination PIN are required' if o_pin.empty? || d_pin.empty?

      norm_mode = mode.to_s.upcase == 'S' ? 'S' : 'E'
      norm_pt = payment_type.to_s.casecmp('cod').zero? ? 'COD' : 'Pre-paid'
      ipkg = self.class.normalize_ipkg_type!(packaging_type)

      params = {
        'md' => norm_mode,
        'ss' => 'Delivered',
        'd_pin' => d_pin,
        'o_pin' => o_pin,
        'cgm' => cgm,
        'pt' => norm_pt,
        'ipkg_type' => ipkg
      }
      params['l'] = length_cm.to_s if length_cm.present?
      params['b'] = breadth_cm.to_s if breadth_cm.present?
      params['h'] = height_cm.to_s if height_cm.present?

      fingerprint = Digest::SHA256.hexdigest(
        {
          env: @base_url,
          store: @store_key,
          client: @client_name,
          policy: pricing_policy_version,
          params: params
        }.to_json
      )

      cached = read_cached_quote(fingerprint)
      return cached if cached

      quote = deduplicate_request(fingerprint) do
        response = execute_with_resilience(:kinko_rate) do
          connection.get('/api/kinko/v1/invoice/charges/.json') do |req|
            params.each { |k, v| req.params[k] = v }
          end
        end

        build_rate_quote_from_response(
          response,
          params: params,
          fingerprint: fingerprint,
          actual_weight_grams: actual_weight_grams || cgm,
          volumetric_weight_grams: volumetric_weight_grams
        )
      end

      write_cached_quote(fingerprint, quote) if quote&.available?
      quote
    rescue CircuitOpenError => e
      RateQuote.new(
        mode: mode,
        payment_type: payment_type,
        origin_pin: o_pin,
        destination_pin: d_pin,
        chargeable_weight_grams: cgm,
        available: false,
        error_message: e.message
      )
    rescue StandardError => e
      log_warn("Rate calculation error: #{e.class} #{e.message}")
      RateQuote.new(
        mode: mode,
        payment_type: payment_type,
        origin_pin: o_pin,
        destination_pin: d_pin,
        chargeable_weight_grams: cgm,
        available: false,
        error_message: e.message
      )
    end

    # Backwards-compatible scalar helper built on top of calculate_rate_quote.
    def calculate_rate(origin_pin:, destination_pin:, weight_in_grams:, mode: 'E', payment_type: 'Pre-paid', **opts)
      quote = calculate_rate_quote(
        origin_pin: origin_pin,
        destination_pin: destination_pin,
        weight_in_grams: weight_in_grams,
        mode: mode,
        payment_type: payment_type,
        **opts
      )
      quote.available? && quote.total_amount&.positive? ? quote.total_amount.to_f : nil
    end

    # --- 3. Shipment Booking (CMU Create API) ---
    def create_shipment(payload:)
      conn = Faraday.new(url: @base_url) do |f|
        f.options.timeout      = 25
        f.options.open_timeout = 10
        f.request :url_encoded
        f.adapter(*Array(@adapter || Faraday.default_adapter))
      end

      response = conn.post('/api/cmu/create.json') do |req|
        req.headers['Authorization'] = "Token #{@api_token}"
        req.headers['Accept']        = 'application/json'
        req.body = { format: 'json', data: payload.to_json }
      end

      data = parse_json(response.body)

      unless response.success?
        error_msg = data['error'] || data['rmk'] || response.body
        raise Spree::Core::LabelPurchaseRefused, "Delhivery API Error: #{error_msg}"
      end

      pkg = data['packages']&.first
      if pkg.nil? || pkg['status'] != 'Success' || pkg['waybill'].blank?
        remarks = Array(pkg&.dig('remarks')).join(', ').presence || data['rmk'] || data['cash_status'] || 'Shipment creation failed'
        raise Spree::Core::LabelPurchaseRefused, "Delhivery rejected shipment: #{remarks}"
      end

      {
        waybill: pkg['waybill'],
        upload_wbn: data['upload_wbn'],
        sort_code: pkg['sort_code']
      }
    end

    # --- 4. Fetch Official Delhivery PDF Label URL ---
    def fetch_packing_slip_url(waybill:)
      wbns = waybill.to_s.strip
      return nil if wbns.blank?

      attempts = 0
      loop do
        attempts += 1
        response = connection.get('/api/p/packing_slip') do |req|
          req.params['wbns']     = wbns
          req.params['pdf']      = 'true'
          req.params['pdf_size'] = '4R'
        end

        if response.success?
          data = parse_json(response.body)
          link = data['packages']&.first&.dig('pdf_download_link')
          return link if link.present?
        end

        return nil if attempts >= 2

        sleep(0.35)
      end
    rescue StandardError => e
      log_error("Packing slip fetch error: #{e.message}")
      nil
    end

    # --- 5. Shipment Cancellation ---
    def cancel_shipment(waybill:)
      response = connection.post('/api/p/edit') do |req|
        req.headers['Authorization'] = "Token #{@api_token}"
        req.headers['Content-Type']  = 'application/json'
        req.body = { waybill: waybill.to_s.strip, cancellation: 'true' }.to_json
      end

      response.success?
    rescue StandardError => e
      log_error("Cancel error: #{e.message}")
      false
    end

    # --- 6. Client Warehouse Registration ---
    def register_warehouse(name:, address:, city:, pin:, phone:, registered_name: nil, return_address: nil, return_city: nil, return_pin: nil)
      clean_phone = phone.to_s.gsub(/\D/, '').last(10).presence || '9999999999'
      clean_pin   = pin.to_s.gsub(/\D/, '').strip
      full_addr   = address.to_s.gsub(/[\r\n\t]+/, ' ').strip.presence || name.to_s
      full_addr   = full_addr[0, 200]
      clean_city  = city.to_s.strip

      warehouse_payload = {
        name: name.to_s[0, 50],
        registered_name: (registered_name.presence || name).to_s[0, 50],
        phone: clean_phone,
        address: full_addr,
        city: clean_city[0, 50],
        pin: clean_pin,
        country: 'India',
        return_address: (return_address.presence || full_addr).to_s[0, 200],
        return_city: (return_city.presence || clean_city).to_s[0, 50],
        return_pin: (return_pin.presence || clean_pin),
        return_country: 'India'
      }

      conn = Faraday.new(url: @base_url) do |f|
        f.request :url_encoded
        f.adapter(*Array(@adapter || Faraday.default_adapter))
        f.headers['Authorization'] = "Token #{@api_token}"
        f.headers['Content-Type']  = 'application/json'
        f.headers['Accept']        = 'application/json'
      end

      response = conn.post('/api/backend/clientwarehouse/create/') do |req|
        req.body = warehouse_payload.to_json
      end

      response.status == 201 || response.body.to_s.include?('already exists')
    rescue StandardError => e
      log_warn("Warehouse registration warning: #{e.message}")
      false
    end

    # --- 7. Package / Shipment Lookup by Order Reference ---
    def find_shipment_by_ref(ref_id:)
      return nil if ref_id.blank?

      response = connection.get('/api/v1/packages/json/') do |req|
        req.params['ref_ids'] = ref_id.to_s.strip
      end

      return nil unless response.success?

      data = parse_json(response.body)
      shipment_data = data['ShipmentData']
      return nil if shipment_data.blank? || !shipment_data.is_a?(Array)

      active_pkg = shipment_data.map { |d| d['Shipment'] }.compact.find do |pkg|
        pkg_status = pkg.dig('Status', 'Status').to_s.downcase
        pkg['AWB'].present? && pkg_status != 'cancelled' && pkg_status != 'canceled'
      end

      return nil if active_pkg.nil?

      {
        waybill: active_pkg['AWB'],
        ref_id: active_pkg['RefNo'] || ref_id,
        status: active_pkg.dig('Status', 'Status'),
        raw: active_pkg
      }
    rescue StandardError => e
      log_warn("Shipment lookup error: #{e.message}")
      nil
    end

    # --- 8. Fetch Client Warehouses / Pickup Locations ---
    def fetch_warehouses
      response = execute_with_resilience(:warehouses) do
        connection.get('/api/backend/clientwarehouse/json/')
      end

      return [] unless response&.success?

      data = parse_json(response.body)
      if data.is_a?(Array)
        data
      elsif data['data'].is_a?(Array)
        data['data']
      elsif data['warehouses'].is_a?(Array)
        data['warehouses']
      else
        []
      end
    rescue StandardError => e
      log_warn("Fetch warehouses error: #{e.message}")
      []
    end

    def fetch_pickup_locations
      fetch_warehouses.filter_map { |w| w['name'] || w['warehouse_name'] }.uniq.sort
    end

    def fetch_clients
      fetch_warehouses.filter_map { |w| w['registered_name'] || w['client_name'] || w['client'] }.uniq.sort
    end

    private

    def connection(url = @base_url)
      Faraday.new(url: url) do |f|
        f.options.timeout      = 10
        f.options.open_timeout = 5
        f.request :url_encoded
        f.adapter(*Array(@adapter || Faraday.default_adapter))
        f.headers['Authorization'] = "Token #{@api_token}"
        f.headers['Accept']        = 'application/json'
      end
    end

    def execute_with_resilience(endpoint_key)
      check_circuit!(endpoint_key)
      attempts = 0
      max_attempts = 3

      loop do
        attempts += 1
        begin
          response = yield
          if response.status == 429 || response.status >= 500
            if attempts < max_attempts
              backoff_sleep(attempts)
              next
            end
            record_circuit_failure(endpoint_key)
            return response
          end

          reset_circuit(endpoint_key)
          return response
        rescue Faraday::TimeoutError, Faraday::ConnectionFailed => e
          if attempts < max_attempts
            backoff_sleep(attempts)
            next
          end
          record_circuit_failure(endpoint_key)
          raise e
        end
      end
    end

    def backoff_sleep(attempt)
      base = 0.15 * (2**(attempt - 1))
      jitter = rand * 0.08
      sleep(base + jitter)
    end

    def check_circuit!(endpoint_key)
      key = "#{@store_key}:#{@base_url}:#{endpoint_key}"
      self.class.cache_lock.synchronize do
        state = self.class.circuit_state[key]
        return unless state && state[:open_until] && Time.now < state[:open_until]

        raise CircuitOpenError, "Delhivery #{endpoint_key} circuit open until #{state[:open_until].iso8601}"
      end
    end

    def record_circuit_failure(endpoint_key)
      key = "#{@store_key}:#{@base_url}:#{endpoint_key}"
      self.class.cache_lock.synchronize do
        state = self.class.circuit_state[key] ||= { failures: 0, open_until: nil }
        state[:failures] += 1
        if state[:failures] >= CIRCUIT_FAILURE_THRESHOLD
          state[:open_until] = Time.now + CIRCUIT_COOLDOWN_SECONDS
        end
      end
    end

    def reset_circuit(endpoint_key)
      key = "#{@store_key}:#{@base_url}:#{endpoint_key}"
      self.class.cache_lock.synchronize do
        self.class.circuit_state.delete(key)
      end
    end

    def read_cached_quote(fingerprint)
      return nil unless @cache_ttl.positive?

      self.class.cache_lock.synchronize do
        entry = self.class.quote_cache[fingerprint]
        return nil unless entry
        if Time.now < entry[:expires_at]
          return entry[:quote]
        end

        self.class.quote_cache.delete(fingerprint)
        nil
      end
    end

    def write_cached_quote(fingerprint, quote)
      return unless @cache_ttl.positive?

      self.class.cache_lock.synchronize do
        if self.class.quote_cache.size >= MAX_CACHE_ENTRIES && !self.class.quote_cache.key?(fingerprint)
          oldest_key = self.class.quote_cache.keys.first
          self.class.quote_cache.delete(oldest_key) if oldest_key
        end
        self.class.quote_cache[fingerprint] = {
          quote: quote,
          expires_at: Time.now + @cache_ttl
        }
      end
    end

    def deduplicate_request(fingerprint)
      waiter = nil
      is_owner = false
      self.class.cache_lock.synchronize do
        if (existing = self.class.inflight[fingerprint])
          waiter = existing
        else
          waiter = { done: false, result: nil, error: nil, cond: self.class.cache_lock.new_cond }
          self.class.inflight[fingerprint] = waiter
          is_owner = true
        end
      end

      if is_owner
        begin
          result = yield
          self.class.cache_lock.synchronize do
            waiter[:result] = result
            waiter[:done] = true
            waiter[:cond].broadcast
            self.class.inflight.delete(fingerprint)
          end
          return result
        rescue StandardError => e
          self.class.cache_lock.synchronize do
            waiter[:error] = e
            waiter[:done] = true
            waiter[:cond].broadcast
            self.class.inflight.delete(fingerprint)
          end
          raise e
        end
      else
        self.class.cache_lock.synchronize do
          waiter[:cond].wait_until { waiter[:done] }
          raise waiter[:error] if waiter[:error]

          return waiter[:result]
        end
      end
    end

    SUPPORTED_IPKG_TYPES = %w[box empty bagl_box flyer].freeze
    KNOWN_CHARGE_KEYS = %w[
      charge_DL charge_COD charge_FS charge_DPH charge_DIESEL
      charge_LM charge_DC charge_PEAK charge_ROV
    ].freeze

    def self.normalize_ipkg_type!(packaging_type)
      raw = packaging_type.to_s.strip
      raise InvalidPackagingTypeError, 'Packaging type is required (allowed: box, empty, bagl_box, flyer)' if raw.empty?

      normalized = raw.downcase.tr(' -', '_')
      unless SUPPORTED_IPKG_TYPES.include?(normalized)
        raise InvalidPackagingTypeError,
              "Unsupported Delhivery ipkg_type '#{packaging_type}'. Allowed values: #{SUPPORTED_IPKG_TYPES.join(', ')}."
      end
      normalized
    end

    def build_rate_quote_from_response(response, params:, fingerprint:, actual_weight_grams:, volumetric_weight_grams:)
      unless response&.success?
        err_msg = extract_sanitized_kinko_error(response)
        return RateQuote.new(
          mode: params['md'],
          payment_type: params['pt'],
          origin_pin: params['o_pin'],
          destination_pin: params['d_pin'],
          actual_weight_grams: actual_weight_grams,
          volumetric_weight_grams: volumetric_weight_grams,
          chargeable_weight_grams: params['cgm'],
          dimensions_cm: { length: params['l'], breadth: params['b'], height: params['h'] }.compact,
          packaging_type: params['ipkg_type'],
          request_fingerprint: fingerprint,
          available: false,
          http_status: response&.status,
          cod_amount_aware: false,
          error_message: err_msg
        )
      end

      data = parse_json(response.body)
      first_quote = data.is_a?(Array) ? data.first : data
      first_quote = {} unless first_quote.is_a?(Hash)

      tax_obj = first_quote['tax_data'].is_a?(Hash) ? first_quote['tax_data'] : {}
      cgst = tax_obj['CGST']
      sgst = tax_obj['SGST']
      igst = tax_obj['IGST']
      tax_sum = if tax_obj.any?
                  %w[CGST SGST IGST service_tax].sum { |k| tax_obj[k].to_d }
                else
                  first_quote['tax']&.to_d
                end

      gross = first_quote['gross_amount']&.to_d
      total = first_quote['total_amount']
      available = total.present? && total.to_d.positive?

      other_charges = first_quote.each_with_object({}) do |(k, v), h|
        next unless k.to_s.start_with?('charge_')
        next if KNOWN_CHARGE_KEYS.include?(k.to_s)
        next if v.nil? || v.to_s.strip.empty?

        h[k.to_s] = v.to_d.to_s('F')
      end

      reconciled_diff = if gross && total.present?
                          ((gross + (tax_sum || BigDecimal('0'))) - total.to_d).round(2)
                        end

      RateQuote.new(
        mode: params['md'],
        payment_type: params['pt'],
        origin_pin: params['o_pin'],
        destination_pin: params['d_pin'],
        actual_weight_grams: actual_weight_grams,
        volumetric_weight_grams: volumetric_weight_grams,
        chargeable_weight_grams: first_quote['charged_weight'].present? ? first_quote['charged_weight'].to_i : params['cgm'],
        dimensions_cm: { length: params['l'], breadth: params['b'], height: params['h'] }.compact,
        packaging_type: params['ipkg_type'],
        base_freight: first_quote['charge_DL'],
        cod_fee: first_quote['charge_COD'],
        fuel_surcharge: first_quote['charge_FS'],
        diesel_surcharge: first_quote['charge_DPH'].presence || first_quote['charge_DIESEL'],
        last_mile_surcharge: first_quote['charge_LM'],
        destination_city_surcharge: first_quote['charge_DC'],
        peak_surcharge: first_quote['charge_PEAK'],
        oversized_handling: first_quote['charge_ROV'],
        other_charges: other_charges,
        gross_amount: gross,
        cgst: cgst,
        sgst: sgst,
        igst: igst,
        tax: tax_sum,
        total_amount: total,
        reconciled_difference: reconciled_diff,
        billing_zone: first_quote['zone'],
        request_fingerprint: fingerprint,
        available: available,
        source: test_mode? ? 'delhivery_kinko_staging' : 'delhivery_kinko_api',
        http_status: response.status,
        cod_amount_aware: false,
        error_message: available ? nil : 'Zero or missing total_amount from Delhivery API'
      )
    end

    def extract_sanitized_kinko_error(response)
      status = response&.status || 'unknown'
      body = parse_json(response&.body)
      msg = if body.is_a?(Hash)
              body['error'] || body['rmk'] || body['message'] || body.dig('data', 'error')
            elsif body.is_a?(Array) && body.first.is_a?(Hash)
              body.first['error'] || body.first['rmk']
            end
      msg = msg.to_s.gsub(/token\s*[=:]\s*\S+/i, '[REDACTED]').strip
      msg = msg.length > 200 ? "#{msg[0, 197]}..." : msg
      msg.empty? ? "HTTP #{status}" : "HTTP #{status}: #{msg}"
    end

    def parse_json(str)
      JSON.parse(str.to_s)
    rescue JSON::ParserError
      {}
    end

    def log_warn(msg)
      Rails.logger.warn("[Delhivery] #{msg}") if defined?(Rails) && Rails.respond_to?(:logger) && Rails.logger
    end

    def log_error(msg)
      Rails.logger.error("[Delhivery] #{msg}") if defined?(Rails) && Rails.respond_to?(:logger) && Rails.logger
    end
  end
end
