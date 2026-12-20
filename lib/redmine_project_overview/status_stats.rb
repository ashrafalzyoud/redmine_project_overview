module RedmineProjectOverview
  # Issues of one tracker (companies / batches) counted per status and per status group
  # (cancelled, administration, procurement, finance, paid), with a grand total.
  class StatusStats
    GROUPS = %w[cancelled admin procurement finance paid].freeze
    Row = Struct.new(:status, :count, keyword_init: true)
    Group = Struct.new(:key, :ids, :rows, :count, keyword_init: true)

    attr_reader :rows, :groups, :total

    # kind: 'company' or 'batch' (selects the sg_* settings)
    def initialize(project, sub, tracker_id, kind = 'batch')
      project_ids = (sub || project).self_and_descendants.pluck(:id)
      counts = Issue.visible.where(project_id: project_ids, tracker_id: tracker_id).group(:status_id).count
      tracker = Tracker.find_by(id: tracker_id)
      workflow = tracker ? tracker.issue_statuses.to_a : []
      statuses = (workflow + IssueStatus.where(id: counts.keys).to_a).uniq(&:id).sort_by { |s| [s.position.to_i, s.id] }
      @rows = statuses.map { |s| Row.new(status: s, count: counts.fetch(s.id, 0)) }
      @total = @rows.sum(&:count)
      configured = GROUPS.to_h { |g| [g, RedmineProjectOverview.ids("sg_#{kind}_#{g}")] }
      @groups = GROUPS.map do |g|
        rs = @rows.select { |r| configured[g].include?(r.status.id) }
        Group.new(key: g, ids: rs.map { |r| r.status.id }, rows: rs, count: rs.sum(&:count))
      end.reject { |g| g.rows.empty? }
      rest = @rows.reject { |r| configured.values.flatten.include?(r.status.id) }
      @groups << Group.new(key: 'other', ids: rest.map { |r| r.status.id }, rows: rest, count: rest.sum(&:count)) if rest.any? { |r| r.count.positive? }
    end

    def empty?
      @rows.empty?
    end
  end
end
