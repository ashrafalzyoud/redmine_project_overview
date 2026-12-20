module RedmineProjectOverview
  # Payment items (بنود التسديد) of a department project, grouped by classification.
  # Amanat items named "(general-sub) ..." are grouped by the general number.
  class DeptStats
    SECTIONS = %w[capital current amanat grant fund].freeze
    NAME_NUMBER = /\A\s*\(\s*(\d+)\s*-\s*(\d+)\s*\)/

    Row = Struct.new(:tracker, :counts, :general, :sub, keyword_init: true)
    Group = Struct.new(:general, :counts, :rows, keyword_init: true)
    Section = Struct.new(:key, :counts, :rows, :groups, keyword_init: true)

    attr_reader :sections, :totals

    def self.section_ids
      SECTIONS.to_h { |k| [k, RedmineProjectOverview.ids("dept_#{k}_ids")] }
    end

    def self.item_tracker_ids
      section_ids.values.flatten.uniq
    end

    def self.classify(tracker_id, ids = section_ids)
      SECTIONS.find { |k| ids[k].include?(tracker_id) }
    end

    def self.number_of(name)
      m = NAME_NUMBER.match(name.to_s)
      m ? [m[1].to_i, m[2].to_i] : [nil, nil]
    end

    def self.blank_counts
      { total: 0, cancelled: 0, active: 0, in_progress: 0, partial: 0, full: 0, referred: 0, companies: 0, batches: 0 }
    end

    # raw: { [tracker_id, status_id] => n }; companies/batches: { tracker_id => n }
    def initialize(project, sub = nil, raw: nil, trackers: nil, companies: nil, batches: nil)
      @ids = self.class.section_ids
      @cancelled = RedmineProjectOverview.ids('dept_item_cancelled')
      @partial = RedmineProjectOverview.ids('dept_item_partial')
      @full = RedmineProjectOverview.ids('dept_item_full')
      @raw, @trackers, @companies, @batches = raw, trackers, companies, batches
      load(sub || project) unless raw
      compute
    end

    def empty?
      @sections.empty?
    end

    def status_ids(key)
      { 'cancelled' => @cancelled, 'partial' => @partial, 'full' => @full }[key.to_s] || []
    end

    private

    def load(scope_project)
      item_ids = self.class.item_tracker_ids
      project_ids = scope_project.self_and_descendants.pluck(:id)
      @raw = Issue.visible.where(project_id: project_ids, tracker_id: item_ids).group(:tracker_id, :status_id).count
      @trackers = Tracker.where(id: @raw.keys.map(&:first).uniq).index_by(&:id)
      @companies = {}
      @batches = {}
      company_t = RedmineProjectOverview.settings['dept_company_tracker'].to_i
      batch_t = RedmineProjectOverview.settings['dept_batch_tracker'].to_i
      companies = Issue.visible.where(project_id: project_ids, tracker_id: company_t).pluck(:id, :parent_id)
      parent_tracker = Issue.where(id: companies.map(&:last).compact).pluck(:id, :tracker_id).to_h
      companies.each { |_, par| t = parent_tracker[par]; @companies[t] = @companies.fetch(t, 0) + 1 if t }
      company_parent = companies.to_h
      batch_parents = Issue.visible.where(project_id: project_ids, tracker_id: batch_t).pluck(:parent_id).compact
      batch_parents.each do |cid|
        t = parent_tracker[company_parent[cid]]
        @batches[t] = @batches.fetch(t, 0) + 1 if t
      end
    end

    def counts_for(tid)
      c = self.class.blank_counts
      @raw.each do |(t, s), n|
        next unless t == tid
        c[:total] += n
        if @cancelled.include?(s)
          c[:cancelled] += n
        else
          c[:active] += n
          if @partial.include?(s) then c[:partial] += n
          elsif @full.include?(s) then c[:full] += n
          else c[:in_progress] += n
          end
        end
      end
      c[:referred] = c[:partial] + c[:full]
      c[:companies] = @companies.to_h.fetch(tid, 0)
      c[:batches] = @batches.to_h.fetch(tid, 0)
      c
    end

    def add(into, c)
      c.each { |k, v| into[k] += v }
    end

    def compute
      @sections = []
      @totals = self.class.blank_counts
      SECTIONS.each do |key|
        rows = @ids[key].map do |tid|
          tr = @trackers[tid]
          next unless tr
          c = counts_for(tid)
          next if c[:total].zero?
          g, s = self.class.number_of(tr.name)
          Row.new(tracker: tr, counts: c, general: g, sub: s)
        end.compact
        next if rows.empty?
        rows.sort_by! { |r| [r.general || 1 << 30, r.sub || 0, r.tracker.name.to_s] }
        sec = Section.new(key: key, counts: self.class.blank_counts, rows: rows, groups: [])
        rows.each { |r| add(sec.counts, r.counts) }
        if key == 'amanat'
          rows.group_by(&:general).each do |g, rs|
            grp = Group.new(general: g, counts: self.class.blank_counts, rows: rs)
            rs.each { |r| add(grp.counts, r.counts) }
            sec.groups << grp
          end
        end
        add(@totals, sec.counts)
        @sections << sec
      end
    end
  end
end
