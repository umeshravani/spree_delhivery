# frozen_string_literal: true

class CreateSpreeDelhiveryShippingSpecifications < ActiveRecord::Migration[7.2]
  def change
    create_table :spree_delhivery_shipping_specifications do |t|
      t.bigint :store_id, null: false
      t.string :code, null: false
      t.string :name, null: false
      t.boolean :active, default: true, null: false
      t.integer :version, default: 1, null: false
      t.string :packaging_type, default: 'box', null: false
      t.bigint :package_type_id
      t.decimal :packed_length_cm, precision: 10, scale: 3
      t.decimal :packed_breadth_cm, precision: 10, scale: 3
      t.decimal :packed_height_cm, precision: 10, scale: 3
      t.decimal :packed_weight_grams, precision: 10, scale: 3
      t.decimal :tare_weight_grams, precision: 10, scale: 3, default: 0
      t.decimal :protective_length_cm, precision: 10, scale: 3, default: 0
      t.decimal :protective_breadth_cm, precision: 10, scale: 3, default: 0
      t.decimal :protective_height_cm, precision: 10, scale: 3, default: 0
      t.integer :units_per_parcel, default: 1, null: false
      t.string :measurement_basis, default: 'packed_parcel', null: false
      t.text :notes
      t.jsonb :metadata, default: {}, null: false
      t.timestamps
    end

    add_index :spree_delhivery_shipping_specifications, :store_id
    add_index :spree_delhivery_shipping_specifications, :package_type_id
    add_index :spree_delhivery_shipping_specifications, %i[store_id code], unique: true, name: 'idx_delhivery_ship_specs_store_code'

    create_table :spree_delhivery_shipping_specification_revisions do |t|
      t.bigint :shipping_specification_id, null: false
      t.bigint :store_id, null: false
      t.integer :version, null: false
      t.jsonb :snapshot, default: {}, null: false
      t.string :changed_by
      t.string :change_reason
      t.datetime :created_at, null: false
    end

    add_index :spree_delhivery_shipping_specification_revisions, :shipping_specification_id, name: 'idx_delhivery_ship_spec_revs_spec_id'
    add_index :spree_delhivery_shipping_specification_revisions, :store_id
    add_index :spree_delhivery_shipping_specification_revisions, %i[shipping_specification_id version], unique: true, name: 'idx_delhivery_ship_spec_revs_unique'

    create_table :spree_delhivery_packaging_rules do |t|
      t.bigint :store_id, null: false
      t.bigint :shipping_specification_id, null: false
      t.string :name, null: false
      t.boolean :active, default: true, null: false
      t.integer :priority, default: 100, null: false
      t.bigint :match_product_type_id
      t.bigint :match_product_id
      t.jsonb :match_option_values, default: {}, null: false
      t.string :match_sku_prefix
      t.string :match_sku_regex
      t.string :match_tag
      t.boolean :exclude_digital, default: true, null: false
      t.jsonb :metadata, default: {}, null: false
      t.timestamps
    end

    add_index :spree_delhivery_packaging_rules, :store_id
    add_index :spree_delhivery_packaging_rules, :shipping_specification_id, name: 'idx_delhivery_pkg_rules_spec_id'
    add_index :spree_delhivery_packaging_rules, :match_product_type_id, name: 'idx_delhivery_pkg_rules_prod_type'
    add_index :spree_delhivery_packaging_rules, :match_product_id, name: 'idx_delhivery_pkg_rules_prod_id'
    add_index :spree_delhivery_packaging_rules, %i[store_id active priority], name: 'idx_delhivery_pkg_rules_store_priority'

    create_table :spree_delhivery_variant_packaging_overrides do |t|
      t.bigint :store_id, null: false
      t.bigint :variant_id, null: false
      t.bigint :shipping_specification_id
      t.string :resolution_mode, default: 'specification', null: false
      t.decimal :custom_packed_length_cm, precision: 10, scale: 3
      t.decimal :custom_packed_breadth_cm, precision: 10, scale: 3
      t.decimal :custom_packed_height_cm, precision: 10, scale: 3
      t.decimal :custom_packed_weight_grams, precision: 10, scale: 3
      t.string :custom_packaging_type
      t.boolean :locked, default: false, null: false
      t.string :reason
      t.jsonb :metadata, default: {}, null: false
      t.timestamps
    end

    add_index :spree_delhivery_variant_packaging_overrides, :store_id
    add_index :spree_delhivery_variant_packaging_overrides, :shipping_specification_id, name: 'idx_delhivery_var_overrides_spec_id'
    add_index :spree_delhivery_variant_packaging_overrides, %i[store_id variant_id], unique: true, name: 'idx_delhivery_var_overrides_unique'
  end
end
