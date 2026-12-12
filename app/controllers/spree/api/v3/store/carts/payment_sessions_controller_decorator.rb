# frozen_string_literal: true

module Spree
  module Api
    module V3
      module Store
        module Carts
          module PaymentSessionsControllerDecorator
            def create
              with_order_lock do
                checkout_payments = @cart.payments.where(status: 'checkout').reject(&:store_credit?)
                if checkout_payments.any?
                  checkout_payments.each(&:invalidate!)
                  @cart.recalculate_totals!
                end
              end

              super
            end
          end
        end
      end
    end
  end
end

Spree::Api::V3::Store::Carts::PaymentSessionsController.prepend(Spree::Api::V3::Store::Carts::PaymentSessionsControllerDecorator)
