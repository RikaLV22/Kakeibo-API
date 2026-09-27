require "json"
require "open3"

class SystemScanService
  TOOLS = {
    rubocop: [
      "bundle",
      "exec",
      "rubocop",
      "--format",
      "json",
      "--force-exclusion"
    ],
    brakeman: [
      "bundle",
      "exec",
      "brakeman",
      "--format",
      "json",
      "--no-pager"
    ],
    bundler_audit: [
      "bundle",
      "exec",
      "bundle-audit",
      "check",
      "--no-update",
      "--format",
      "json"
    ]
  }.freeze

  def initialize(scan_run)
    @scan_run = scan_run
  end

  def call
    results = {}

    TOOLS.each do |name, command|
      results[name.to_s] = run_tool(name, command)

      @scan_run.update!(
        results: results,
        summary: build_summary(results)
      )
    end

    {
      summary: build_summary(results),
      results: results
    }
  end

  private

  def run_tool(name, command)
    started_at = Process.clock_gettime(Process::CLOCK_MONOTONIC)

    stdout, stderr, process_status =
      Open3.capture3(
        *command,
        chdir: Rails.root.to_s
      )

    elapsed =
      Process.clock_gettime(Process::CLOCK_MONOTONIC) - started_at

    parsed = parse_json(stdout)

    unless parsed
      return {
        status: "error",
        exit_code: process_status.exitstatus,
        duration_ms: (elapsed * 1000).round,
        summary: {},
        findings: [],
        stderr: truncate(stderr)
      }
    end

    summary = build_tool_summary(name, parsed)

    {
      status: tool_status(summary),
      exit_code: process_status.exitstatus,
      duration_ms: (elapsed * 1000).round,
      summary: summary,
      findings: build_findings(name, parsed),
      stderr: truncate(stderr)
    }
  rescue Errno::ENOENT => e
    {
      status: "error",
      exit_code: nil,
      duration_ms: 0,
      summary: {},
      findings: [],
      stderr: e.message
    }
  end

  def parse_json(output)
    JSON.parse(output)
  rescue JSON::ParserError
    nil
  end

  def tool_status(summary)
    total =
      summary.values
             .select { |value| value.is_a?(Numeric) }
             .sum

    total.positive? ? "warning" : "pass"
  end

  def build_tool_summary(name, data)
    case name
    when :rubocop
      {
        offenses: data.dig("summary", "offense_count").to_i,
        files: data.dig("summary", "inspected_file_count").to_i
      }
    when :brakeman
      {
        warnings: Array(data["warnings"]).length,
        errors: Array(data["errors"]).length
      }
    when :bundler_audit
      findings = unique_bundler_findings(data)

      {
        vulnerabilities: findings.length,
        affected_gems: findings.map { |finding| finding[:gem] }.compact.uniq.length,
        high: findings.count { |finding| finding[:severity].to_s.downcase == "high" },
        medium: findings.count { |finding| finding[:severity].to_s.downcase == "medium" },
        low: findings.count { |finding| finding[:severity].to_s.downcase == "low" }
      }
    else
      {}
    end
  end

  def build_findings(name, data)
    case name
    when :rubocop
      Array(data["files"]).flat_map do |file|
        Array(file["offenses"]).map do |offense|
          location = offense["location"] || {}

          {
            file: file["path"],
            line: location["start_line"],
            column: location["start_column"],
            severity: offense["severity"],
            rule: offense["cop_name"],
            message: offense["message"]
          }
        end
      end.first(100)
    when :brakeman
      Array(data["warnings"]).map do |warning|
        {
          file: warning["file"],
          line: warning["line"],
          severity: warning["confidence"],
          rule: warning["warning_type"],
          message: warning["message"]
        }
      end.first(100)
    when :bundler_audit
      unique_bundler_findings(data).first(100)
    else
      []
    end
  end

  def unique_bundler_findings(data)
    seen = {}

    Array(data["results"]).each_with_object([]) do |result, findings|
      gem = result["gem"] || {}
      advisory = result["advisory"] || {}

      advisory_id =
        advisory["id"].presence ||
        advisory["path"].presence ||
        [
          result["type"],
          gem["name"],
          gem["version"],
          advisory["title"]
        ].join(":")

      next if seen[advisory_id]

      seen[advisory_id] = true

      findings << {
        type: result["type"],
        gem: gem["name"],
        version: gem["version"],
        advisory: advisory["id"],
        severity: advisory["criticality"],
        rule: advisory["title"],
        message: advisory["title"],
        url: advisory["url"],
        patched_versions: advisory["patched_versions"],
        cve: advisory["cve"],
        ghsa: advisory["ghsa"],
        cvss_v3: advisory["cvss_v3"]
      }
    end
  end

  def build_summary(results)
    rubocop = results.dig("rubocop", :summary) || {}
    brakeman = results.dig("brakeman", :summary) || {}
    bundler_audit = results.dig("bundler_audit", :summary) || {}

    {
      rubocop: rubocop,
      brakeman: brakeman,
      bundler_audit: bundler_audit,
      totals: {
        code_quality: rubocop[:offenses].to_i,
        security: brakeman[:warnings].to_i + brakeman[:errors].to_i,
        dependencies: bundler_audit[:vulnerabilities].to_i
      }
    }
  end

  def truncate(value)
    value.to_s.last(4000)
  end
end