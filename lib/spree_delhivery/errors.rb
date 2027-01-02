# frozen_string_literal: true

module SpreeDelhivery
  class Error < StandardError; end

  class UnresolvedMeasurementError < Error; end

  class InvalidLocationError < Error; end

  class InvalidPackagingTypeError < Error; end

  class RateUnavailableError < Error; end

  class ServiceabilityError < Error; end

  class CircuitOpenError < Error; end
end
