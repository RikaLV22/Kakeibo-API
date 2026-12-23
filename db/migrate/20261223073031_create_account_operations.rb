class CreateAccountOperations < ActiveRecord::Migration[8.1]
  def change
    create_table :account_operations do |t|
      t.references :user, null: false, foreign_key: true

      # 残高調整対象
      t.references :account,
                   foreign_key: { to_table: :accounts }

      # 口座間振替
      t.references :from_account,
                   foreign_key: { to_table: :accounts }

      t.references :to_account,
                   foreign_key: { to_table: :accounts }

      t.string :operation_type, null: false
      t.decimal :amount, precision: 12, scale: 2, null: false

      # 残高調整前後
      t.decimal :balance_before, precision: 12, scale: 2
      t.decimal :balance_after, precision: 12, scale: 2

      # 振替元の残高前後
      t.decimal :from_balance_before, precision: 12, scale: 2
      t.decimal :from_balance_after, precision: 12, scale: 2

      # 振替先の残高前後
      t.decimal :to_balance_before, precision: 12, scale: 2
      t.decimal :to_balance_after, precision: 12, scale: 2

      t.timestamps
    end

    add_index :account_operations, [:user_id, :created_at]
    add_index :account_operations, [:account_id, :created_at]
    add_index :account_operations, [:from_account_id, :created_at]
    add_index :account_operations, [:to_account_id, :created_at]
  end
end
