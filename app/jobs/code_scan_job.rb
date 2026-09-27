class CodeScanJob < ApplicationJob
  queue_as :default

  def perform(scan_id)
    scan = ScanRun.find(scan_id)
    started_at = Time.current

    scan.update!(
      status: "running",
      started_at: started_at
    )

    result = SystemScanService.new(scan).call
    finished_at = Time.current

    scan.update!(
      status: "completed",
      finished_at: finished_at,
      duration_ms: ((finished_at - started_at) * 1000).round,
      summary: result[:summary],
      results: result[:results]
    )
  rescue ActiveRecord::RecordNotFound
    raise
  rescue => e
    if scan
      finished_at = Time.current

      scan.update!(
        status: "failed",
        finished_at: finished_at,
        duration_ms: started_at ? ((finished_at - started_at) * 1000).round : nil,
        error_message: e.message
      )
    end

    raise
  end
end
