module RedmineProjectOverview
  # Counts tender items per tracker and status group for one project (and its sub-projects).
  class ProcurementStats
    STAGES = %w[prep offer tech decision paused].freeze

    Row = Struct.new(:tracker, :counts, keyword_init: true)

    attr_reader :rows, :totals, :unclassified

    # project: the overview project, sub: optional sub-project to narrow to
    def initialize(project, sub = nil)
      @project = project
      @scope_project = sub || project
      @groups = {
        'cancelled' => RedmineProjectOverview.ids('cancelled'),
        'supply'    => RedmineProjectOverview.ids('supply'),
        'partial'   => RedmineProjectOverview.ids('partial'),
        'full'      => RedmineProjectOverview.ids('full')
      }
      STAGES.each { |s| @groups["stage_#{s}"] = RedmineProjectOverview.ids("stage_#{s}") }
      compute
    end

    def status_ids(key)
      @groups[key] || []
    end

    def referred_ids
      status_ids('supply') + status_ids('partial') + status_ids('full')
    end

    def stage_ids
      STAGES.flat_map { |s| status_ids("stage_#{s}") }
    end

    private

    # Overridden by UnitStats: returns [row keys, { row key => display subject }, { [key, status_id] => count }].
    def load_counts
      tracker_ids = RedmineProjectOverview.ids('tracker_ids')
      project_ids = @scope_project.self_and_descendants.pluck(:id)
      raw = Issue.visible
                 .where(project_id: project_ids, tracker_id: tracker_ids)
                 .group(:tracker_id, :status_id).count
      [tracker_ids, Tracker.where(id: tracker_ids).index_by(&:id), raw]
    end

    def compute
      tracker_ids, trackers, raw = load_counts
      @rows = []
      @totals = blank_counts
      @unclassified = 0

      tracker_ids.each do |tid|
        tracker = trackers[tid]
        next unless tracker
        counts = blank_counts
        raw.each do |(t, s), n|
          next unless t == tid
          counts[:total] += n
          if @groups['cancelled'].include?(s)
            counts[:cancelled] += n
          else
            counts[:active] += n
            if @groups['supply'].include?(s)
              counts[:supply] += n
            elsif @groups['partial'].include?(s)
              counts[:partial] += n
            elsif @groups['full'].include?(s)
              counts[:full] += n
            else
              counts[:not_referred] += n
              stage = STAGES.find { |st| @groups["stage_#{st}"].include?(s) }
              counts[stage.to_sym] += n if stage
            end
          end
        end
        next if counts[:total].zero?
        counts[:referred] = counts[:supply] + counts[:partial] + counts[:full]
        @rows << Row.new(tracker: tracker, counts: counts)
        counts.each { |k, v| @totals[k] += v }
      end

      @totals[:referred] = @totals[:supply] + @totals[:partial] + @totals[:full]
      mapped = STAGES.sum { |s| @totals[s.to_sym] }
      @unclassified = @totals[:not_referred] - mapped
    end

    def blank_counts
      h = { total: 0, cancelled: 0, active: 0, not_referred: 0, referred: 0, supply: 0, partial: 0, full: 0 }
      STAGES.each { |s| h[s.to_sym] = 0 }
      h
    end
  end
end

module RedmineProjectOverview
  # Same counts, grouped by the requesting unit (project-level custom field on issues, default 733).
  class UnitStats < ProcurementStats
    Unit = Struct.new(:id, :name)

    private

    def load_counts
      tracker_ids = RedmineProjectOverview.ids('tracker_ids')
      project_ids = @scope_project.self_and_descendants.pluck(:id)
      field = RedmineProjectOverview.settings['unit_field'].to_i
      raw = Issue.visible.where(project_id: project_ids, tracker_id: tracker_ids)
                 .joins("LEFT JOIN custom_values po_unit ON po_unit.customized_type = 'Issue' " \
                        "AND po_unit.customized_id = issues.id AND po_unit.custom_field_id = #{field}")
                 .group('po_unit.value', 'issues.status_id').count
      raw = raw.each_with_object(Hash.new(0)) { |((v, st), n), h| h[[v.to_s.strip, st]] += n }
      keys = raw.keys.map(&:first).uniq.sort_by { |v| [v.empty? ? 1 : 0, v] }
      units = keys.to_h { |v| [v, Unit.new(v, v.empty? ? I18n.t(:po_unit_none) : v)] }
      [keys, units, raw]
    end
  end
end
