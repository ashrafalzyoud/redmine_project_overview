module RedmineProjectOverview
  # Issues of one tracker (companies / batches) counted per status, with a grand total.
  class StatusStats
    Row = Struct.new(:status, :count, keyword_init: true)

    attr_reader :rows, :total

    def initialize(project, sub, tracker_id)
      project_ids = (sub || project).self_and_descendants.pluck(:id)
      counts = Issue.visible.where(project_id: project_ids, tracker_id: tracker_id).group(:status_id).count
      # every status of the tracker's workflow (even with no issues yet) plus any status already in use
      tracker = Tracker.find_by(id: tracker_id)
      workflow = tracker ? tracker.issue_statuses.to_a : []
      statuses = (workflow + IssueStatus.where(id: counts.keys).to_a).uniq(&:id).sort_by { |s| [s.position.to_i, s.id] }
      @rows = statuses.map { |s| Row.new(status: s, count: counts.fetch(s.id, 0)) }
      @total = @rows.sum(&:count)
    end

    def empty?
      @rows.empty?
    end
  end
end
