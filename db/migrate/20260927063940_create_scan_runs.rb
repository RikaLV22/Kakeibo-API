class CreateScanRuns < ActiveRecord::Migration[8.1]
  def change
    create_table :scan_runs do |t|
      t.references :triggered_by,
                   foreign_key: { to_table: :users },
                   null: true

      t.string :status, null: false, default: "queued"

      t.datetime :started_at
      t.datetime :finished_at
      t.integer :duration_ms

      t.json :summary
      t.json :results

      t.text :error_message

      t.timestamps
    end

    add_index :scan_runs, [:status, :created_at]
  end
end