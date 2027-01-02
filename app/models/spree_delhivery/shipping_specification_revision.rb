# frozen_string_literal: true

module SpreeDelhivery
  class ShippingSpecificationRevision < ActiveRecord::Base
    self.table_name = 'spree_delhivery_shipping_specification_revisions'

    belongs_to :shipping_specification,
               class_name: 'SpreeDelhivery::ShippingSpecification',
               foreign_key: :shipping_specification_id
    belongs_to :store, class_name: 'Spree::Store'

    validates :version, presence: true, uniqueness: { scope: :shipping_specification_id }
  end
end
