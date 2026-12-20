module RedmineProjectOverview
  # Issues of one tracker (companies / batches) counted per status, with a grand total.
  class StatusStats
    Row = Struct.new(:status, :count, keyword_init: true)

    attr_reader :rows, :total

    def initialize(project, sub, tracker_id)
      project_ids = (sub || project).self_and_descendants.pluck(:id)
      counts = Issue.visible.where(project_id: project_ids, tracker_id: tracker_id).group(:status_id).count
      statuses = IssueStatus.where(id: counts.keys).sorted.index_by(&:id)
      @rows = statuses.values.map { |s| Row.new(status: s, count: counts[s.id]) }
      @total = @rows.sum(&:count)
    end

    def empty?
      @rows.empty?
    end
  end
end
