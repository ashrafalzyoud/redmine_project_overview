module RedmineProjectOverview
  # Payment items (بنود التسديد) of a department project, grouped by classification.
  # Amanat items are grouped by general item number; trackers listed in dept_numbered_ids are
  # split per issue by the general / sub item number custom fields.
  class DeptStats
    SECTIONS = %w[capital current amanat grant fund].freeze
    NAME_NUMBER = /\A\s*\(\s*(\d+)\s*-\s*(\d+)\s*\)/

    Ref = Struct.new(:id, :name)
    Row = Struct.new(:tracker, :counts, :general, :sub, :filters, keyword_init: true)
    Group = Struct.new(:general, :counts, :rows, keyword_init: true)
    Section = Struct.new(:key, :counts, :rows, :groups, keyword_init: true)

    attr_reader :sections, :totals

    def self.section_ids
      SECTIONS.to_h { |k| [k, RedmineProjectOverview.ids("dept_#{k}_ids")] }
    end

    def self.item_tracker_ids
      section_ids.values.flatten.uniq
    end

    def self.number_of(name)
      m = NAME_NUMBER.match(name.to_s)
      m ? [m[1].to_i, m[2].to_i] : [nil, nil]
    end

    def self.int_or_nil(v)
      v.to_s.strip =~ /\A\d+\z/ ? v.to_s.strip.to_i : nil
    end

    def self.blank_counts
      { total: 0, cancelled: 0, active: 0, in_progress: 0, partial: 0, full: 0, referred: 0, companies: 0, batches: 0 }
    end

    # raw: { [key, status_id] => n } where key is a tracker id or [tracker_id, general, sub];
    # companies / batches: { key => n }
    def initialize(project, sub = nil, raw: nil, trackers: nil, companies: nil, batches: nil)
      @ids = self.class.section_ids
      @cancelled = RedmineProjectOverview.ids('dept_item_cancelled')
      @partial = RedmineProjectOverview.ids('dept_item_partial')
      @full = RedmineProjectOverview.ids('dept_item_full')
      @raw, @trackers, @companies, @batches = raw, trackers, companies, batches
      @labels = {}
      load(sub || project) unless raw
      compute
    end

    def empty?
      @sections.empty?
    end

    def status_ids(key)
      { 'cancelled' => @cancelled, 'partial' => @partial, 'full' => @full }[key.to_s] || []
    end

    # Companies of department items whose last delivery date has passed while still unpaid and open.
    # Returns the issue ids.
    def self.late_companies(scope_project)
      st = RedmineProjectOverview.settings
      field = st.fetch('ins_delivery', '398').to_i
      company_t = st['dept_company_tracker'].to_i
      done = RedmineProjectOverview.ids('done_statuses')
      skip_parent = RedmineProjectOverview.ids('dept_item_cancelled') + RedmineProjectOverview.ids('dept_item_full')
      project_ids = scope_project.self_and_descendants.pluck(:id)
      scope = Issue.visible.joins(:status).where(project_id: project_ids, tracker_id: company_t)
                   .where(issue_statuses: { is_closed: false })
                   .joins("INNER JOIN custom_values po_d ON po_d.customized_type = 'Issue' AND po_d.customized_id = issues.id " \
                          "AND po_d.custom_field_id = #{field} AND po_d.value <> '' AND po_d.value < '#{Date.current.iso8601}'")
      scope = scope.where.not(status_id: done) if done.any?
      companies = scope.pluck(:id, :parent_id, :status_id)
      parents = Issue.where(id: companies.map { |_, par, _| par }.compact).pluck(:id, :status_id).to_h
      candidates = companies.reject { |_, par, _| skip_parent.include?(parents[par]) }
      ids = []
      candidates.map(&:first).each_slice(400) do |slice|
        batch = Issue.where(id: slice).to_a
        payments = ReportFields.new(nil, batch, [292])
        batch.each { |c| ids << c.id if payments.unpaid_company?(c) }
      end
      ids
    end

    private

    def load(scope_project)
      st = RedmineProjectOverview.settings
      item_ids = self.class.item_tracker_ids
      numbered = RedmineProjectOverview.ids('dept_numbered_ids')
      gf = st['dept_general_field'].to_i
      sf = st['dept_sub_field'].to_i
      project_ids = scope_project.self_and_descendants.pluck(:id)
      join = ->(alias_name, field) {
        "LEFT JOIN custom_values #{alias_name} ON #{alias_name}.customized_type = 'Issue' " \
        "AND #{alias_name}.customized_id = issues.id AND #{alias_name}.custom_field_id = #{field.to_i}"
      }
      rows = Issue.visible.where(project_id: project_ids, tracker_id: item_ids)
                  .joins(join.call('po_g', gf)).joins(join.call('po_s', sf))
                  .pluck('issues.id', 'issues.tracker_id', 'issues.status_id', 'po_g.value', 'po_s.value')
      key_of = {}
      @raw = Hash.new(0)
      rows.each do |id, tid, status, g, s|
        key = numbered.include?(tid) ? [tid, g.to_s.strip, s.to_s.strip] : tid
        key_of[id] = key
        @raw[[key, status]] += 1
      end
      @trackers = Tracker.where(id: item_ids).index_by(&:id)
      # general / sub item numbers are key/value list fields: show the enumeration names, not their ids
      @labels = CustomFieldEnumeration.where(custom_field_id: [gf, sf].uniq).pluck(:custom_field_id, :id, :name)
                                      .to_h { |fid, id, name| [[fid, id.to_s], name] }
      @companies = Hash.new(0)
      @batches = Hash.new(0)
      company_t = st['dept_company_tracker'].to_i
      batch_t = st['dept_batch_tracker'].to_i
      company_parent = Issue.visible.where(project_id: project_ids, tracker_id: company_t).pluck(:id, :parent_id).to_h
      company_parent.each_value { |par| k = key_of[par]; @companies[k] += 1 if k }
      Issue.visible.where(project_id: project_ids, tracker_id: batch_t).pluck(:parent_id).compact.each do |cid|
        k = key_of[company_parent[cid]]
        @batches[k] += 1 if k
      end
    end

    def tracker_id_of(key)
      key.is_a?(Array) ? key.first : key
    end

    def counts_for(key)
      c = self.class.blank_counts
      @raw.each do |(k, s), n|
        next unless k == key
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
      c[:companies] = @companies.to_h.fetch(key, 0)
      c[:batches] = @batches.to_h.fetch(key, 0)
      c
    end

    def add(into, c)
      c.each { |k, v| into[k] += v }
    end

    def build_row(key)
      tr = @trackers[tracker_id_of(key)]
      return nil unless tr
      c = counts_for(key)
      return nil if c[:total].zero?
      if key.is_a?(Array)
        _, g, s = key
        st = RedmineProjectOverview.settings
        gl = @labels.fetch([st['dept_general_field'].to_i, g], g)
        sl = @labels.fetch([st['dept_sub_field'].to_i, s], s)
        name = "#{tr.name} ( #{gl.empty? ? I18n.t(:po_undefined) : gl} / #{sl.empty? ? I18n.t(:po_undefined) : sl} )"
        Row.new(tracker: Ref.new(tr.id, name), counts: c, general: self.class.int_or_nil(gl),
                sub: self.class.int_or_nil(sl), filters: { general: g, sub: s })
      else
        g, s = self.class.number_of(tr.name)
        Row.new(tracker: tr, counts: c, general: g, sub: s, filters: nil)
      end
    end

    def compute
      @sections = []
      @totals = self.class.blank_counts
      keys = @raw.keys.map(&:first).uniq
      SECTIONS.each do |sec_key|
        rows = keys.select { |k| @ids[sec_key].include?(tracker_id_of(k)) }.map { |k| build_row(k) }.compact
        next if rows.empty?
        rows.sort_by! do |r|
          # name-numbered items first, then the numbered amanat trackers one tracker after another
          [r.filters ? 1 : 0, r.filters ? r.tracker.id : 0, r.general || 1 << 30, r.sub || 0, r.tracker.name.to_s]
        end
        sec = Section.new(key: sec_key, counts: self.class.blank_counts, rows: rows, groups: [])
        rows.each { |r| add(sec.counts, r.counts) }
        add(@totals, sec.counts)
        @sections << sec
      end
    end
  end
end
