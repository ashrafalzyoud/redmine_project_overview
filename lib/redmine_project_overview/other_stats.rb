module RedmineProjectOverview
  # Open / closed / total counts for trackers that are not tender trackers.
  class OtherStats
    Row = Struct.new(:tracker, :open, :closed, :total, keyword_init: true)

    attr_reader :rows, :totals

    def initialize(project, sub = nil)
      scope_project = sub || project
      project_ids = scope_project.self_and_descendants.pluck(:id)
      tender_ids = RedmineProjectOverview.ids('tracker_ids')
      if Thread.current[:po_layout] == :departments
        st = RedmineProjectOverview.settings
        tender_ids += DeptStats.item_tracker_ids + [st['dept_company_tracker'].to_i, st['dept_batch_tracker'].to_i]
      end

      raw = Issue.visible
                 .joins(:status)
                 .where(project_id: project_ids)
                 .where.not(tracker_id: tender_ids)
                 .group(:tracker_id, 'issue_statuses.is_closed').count

      trackers = Tracker.where(id: raw.keys.map(&:first).uniq).sorted.to_a
      @rows = trackers.map do |t|
        open = raw.select { |(tid, closed), _| tid == t.id && !closed }.values.sum
        closed = raw.select { |(tid, closed), _| tid == t.id && closed }.values.sum
        Row.new(tracker: t, open: open, closed: closed, total: open + closed)
      end
      @totals = { open: @rows.sum(&:open), closed: @rows.sum(&:closed), total: @rows.sum(&:total) }
    end
  end
end
