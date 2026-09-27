class ScanRun < ApplicationRecord
  belongs_to :triggered_by,
             class_name: "User",
             optional: true

  enum :status, {
    queued: "queued",
    running: "running",
    completed: "completed",
    failed: "failed"
  }

  scope :recent, -> {
    order(created_at: :desc)
  }
end