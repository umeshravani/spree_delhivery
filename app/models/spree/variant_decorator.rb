# frozen_string_literal: true

module Spree
  module VariantDecorator
    def self.prepended(base)
      base.after_commit :sync_delhivery_packaging_specification!, on: %i[create update]
    end

    private

    def sync_delhivery_packaging_specification!
      return if ENV['SECRET_KEY_BASE_DUMMY'].present?
      return unless defined?(SpreeDelhivery::Packaging::SpecificationResolver)

      SpreeDelhivery::Packaging::SpecificationResolver.sync_variant_metadata!(self)
    end
  end
end

Spree::Variant.prepend(Spree::VariantDecorator) if defined?(Spree::Variant) && !Spree::Variant.ancestors.include?(Spree::VariantDecorator)
