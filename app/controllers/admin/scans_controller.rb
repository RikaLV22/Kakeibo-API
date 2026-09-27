class Admin::ScansController < ApplicationController
  before_action :admin_user

  def index
    scans =
      ScanRun
        .order(created_at: :desc)
        .limit(20)

    render plain: scans.map { |scan|
      scan_json(scan, include_results: false)
    }.to_json, content_type: "application/json"
  end

  def show
    scan = ScanRun.find(params[:id])

    render plain: scan_json(scan, include_results: true).to_json,
           content_type: "application/json"
  end

  def create
    if ScanRun.where(status: %w[queued running]).exists?
      return render plain: {
        message: "スキャンはすでに実行中です"
      }.to_json, status: :conflict, content_type: "application/json"
    end

    scan =
      ScanRun.create!(
        triggered_by: current_user,
        status: "queued"
      )

    CodeScanJob.perform_later(scan.id)

    AdminLog.create!(
      admin: current_user,
      action: "RUN_CODE_SCAN",
      target_type: "ScanRun",
      target_id: scan.id,
      message: "コードスキャンを開始しました",
      status: "SUCCESS"
    )

    render plain: scan_json(scan, include_results: true).to_json,
           status: :accepted,
           content_type: "application/json"
  rescue ActiveJob::EnqueueError, SolidQueue::Job::EnqueueError => e
    scan&.update!(
      status: "failed",
      error_message: e.message,
      finished_at: Time.current
    )

    AdminLog.create!(
      admin: current_user,
      action: "RUN_CODE_SCAN",
      target_type: "ScanRun",
      target_id: scan&.id,
      message: "コードスキャンのジョブ登録に失敗しました: #{e.message}",
      status: "FAILED"
    )

    render plain: {
      message: "スキャンジョブの登録に失敗しました"
    }.to_json, status: :service_unavailable, content_type: "application/json"
  rescue ActiveRecord::RecordInvalid => e
    render plain: {
      message: e.message
    }.to_json, status: :unprocessable_entity, content_type: "application/json"
  end

  private

  def scan_json(scan, include_results:)
    data = {
      id: scan.id,
      status: scan.status,
      started_at: scan.started_at,
      finished_at: scan.finished_at,
      duration_ms: scan.duration_ms,
      summary: scan.summary,
      error_message: scan.error_message,
      triggered_by: scan.triggered_by&.id,
      created_at: scan.created_at
    }

    data[:results] = scan.results if include_results

    data
  end
end
